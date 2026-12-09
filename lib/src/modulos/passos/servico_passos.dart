import 'dart:async';

import 'package:app/src/essencial/utils/dia_operacional.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:sqflite/sqflite.dart';

enum EstadoPassos {
  verificando,
  pronto,
  autorizar,
  negado,
  semSuporte,
  atualizacaoApp,
  servicosGoogle,
  indisponivel,
}

class ServicoPassos extends ChangeNotifier with WidgetsBindingObserver {
  ServicoPassos({DatabaseFactory? fabrica, DateTime Function()? relogio})
      : _fabrica = fabrica,
        _relogio = relogio ?? DateTime.now;

  static const canal = MethodChannel('bigchef/passos');
  final DatabaseFactory? _fabrica;
  final DateTime Function() _relogio;
  Future<Database>? _banco;
  Future<void>? _operacao;
  Timer? _timer;
  bool _observando = false;
  bool _descartado = false;
  bool _fonteAtiva = false;
  DateTime? _diaConsultado;
  int? _atendimento;

  EstadoPassos estado = EstadoPassos.verificando;
  bool get ocupado => _operacao != null;
  bool get emAtendimento => _atendimento != null;
  DateTime get hoje => inicioDiaOperacional(_relogio());
  Map<DateTime, int> totais = const {};

  void iniciar() {
    _observando = true;
    WidgetsBinding.instance.addObserver(this);
    unawaited(atualizar());
    _agendar();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _timer?.cancel();
    if (state == AppLifecycleState.resumed) {
      unawaited(atualizar());
      _agendar();
    }
  }

  void _agendar() {
    final ateVirada = deslocarDiaOperacional(hoje, 1).difference(_relogio());
    const intervalo = Duration(minutes: 1);
    _timer = Timer(ateVirada < intervalo ? ateVirada : intervalo, () {
      if (emAtendimento || estado == EstadoPassos.pronto) {
        unawaited(atualizar(historico: false));
      }
      _agendar();
    });
  }

  Future<void> atualizar({bool historico = true}) =>
      _executar((banco) => _atualizar(banco, historico: historico));

  Future<void> alternarAtendimento() async {
    final inicioOuFim = _relogio().millisecondsSinceEpoch;
    await _executar((banco) async {
      if (_atendimento case final id?) {
        await banco.rawUpdate(
          'UPDATE atendimentos SET fim = MAX(inicio, ?) WHERE id = ? AND fim IS NULL',
          [inicioOuFim, id],
        );
        _atendimento = null;
        _notificar();
      } else {
        estado = await _estadoNativo('ativar');
        if (estado != EstadoPassos.pronto) return;
        _fonteAtiva = true;
        _atendimento = await banco.insert('atendimentos', {
          'inicio': _relogio().millisecondsSinceEpoch,
        });
        _notificar();
      }
      await _atualizar(banco, historico: false);
    });
  }

  Future<void> abrirAjustes() => canal.invokeMethod<void>('ajustes');

  Future<bool> resolverServicosGoogle() async =>
      await canal.invokeMethod<bool>('servicosGoogle') ?? false;

  Future<void> _executar(Future<void> Function(Database) acao) {
    if (_descartado) return Future<void>.value();
    return _operacao ??= _abrirBanco().then((banco) async {
      final ativos = await banco.query('atendimentos',
          columns: ['id'], where: 'fim IS NULL', limit: 1);
      _atendimento = ativos.firstOrNull?['id'] as int?;
      await _lerTotais(banco);
      await acao(banco);
    }).onError<MissingPluginException>((_, __) {
      estado = EstadoPassos.atualizacaoApp;
    }).catchError((Object erro) {
      if (kDebugMode) debugPrint('Passos indisponíveis (${erro.runtimeType}).');
      estado = EstadoPassos.indisponivel;
    }).whenComplete(() {
      _operacao = null;
      _notificar();
    });
  }

  Future<Database> _abrirBanco() => _banco ??= () async {
        try {
          final diretorio = await canal.invokeMethod<String>('diretorio');
          if (diretorio == null) throw StateError('Diretório indisponível.');
          return await (_fabrica ?? databaseFactory).openDatabase(
            '$diretorio/passos_garcom.db',
            options: OpenDatabaseOptions(
              version: 1,
              singleInstance: false,
              onCreate: (db, _) async {
                await db.execute('CREATE TABLE atendimentos ('
                    'id INTEGER PRIMARY KEY, inicio INTEGER NOT NULL, fim INTEGER)');
                await db.execute('CREATE UNIQUE INDEX atendimento_aberto '
                    'ON atendimentos((fim IS NULL)) WHERE fim IS NULL');
                await db.execute('CREATE TABLE passos ('
                    'atendimento INTEGER NOT NULL, dia TEXT NOT NULL, '
                    'total INTEGER NOT NULL, PRIMARY KEY (atendimento, dia))');
              },
            ),
          );
        } catch (_) {
          _banco = null;
          rethrow;
        }
      }();

  Future<EstadoPassos> _estadoNativo(String metodo) async {
    final rotulo = await canal.invokeMethod<String>(metodo);
    final retorno = EstadoPassos.values.byName(rotulo ?? 'indisponivel');
    if (kDebugMode && retorno != estado) {
      debugPrint('Disponibilidade do pedômetro: ${retorno.name}.');
    }
    return retorno;
  }

  Future<void> _lerTotais(Database banco) async {
    final linhas = await banco.rawQuery('SELECT dia, SUM(total) AS total '
        'FROM passos GROUP BY dia');
    totais = {
      for (final linha in linhas)
        deslocarDiaOperacional(DateTime.parse(linha['dia'] as String), 0):
            linha['total'] as int,
    };
    _notificar();
  }

  Future<void> _atualizar(Database banco, {required bool historico}) async {
    estado = await _estadoNativo('estado');
    if (estado != EstadoPassos.pronto) {
      _fonteAtiva = false;
      return;
    }
    final agora = _relogio();
    final diaAtual = inicioDiaOperacional(agora);
    final mudouDia = _diaConsultado != diaAtual;
    final diasAnteriores = defaultTargetPlatform == TargetPlatform.iOS ? 6 : 9;
    final primeiroDia = historico || mudouDia
        ? deslocarDiaOperacional(diaAtual, -diasAnteriores)
        : diaAtual;
    final atendimentos = await banco.query('atendimentos',
        where: 'fim IS NULL OR fim > ?',
        whereArgs: [primeiroDia.millisecondsSinceEpoch]);
    if (atendimentos.isEmpty) return;
    if (!_fonteAtiva) {
      estado = await _estadoNativo('ativar');
      if (estado != EstadoPassos.pronto) return;
      _fonteAtiva = true;
    }

    for (final atendimento in atendimentos.reversed) {
      if (_descartado) return;
      final inicio =
          DateTime.fromMillisecondsSinceEpoch(atendimento['inicio'] as int);
      final fim = atendimento['fim'] == null
          ? agora
          : DateTime.fromMillisecondsSinceEpoch(atendimento['fim'] as int);
      var dia = inicio.isBefore(primeiroDia)
          ? primeiroDia
          : inicioDiaOperacional(inicio);
      while (dia.isBefore(fim) && !_descartado) {
        final proximo = deslocarDiaOperacional(dia, 1);
        final inicioConsulta = inicio.isAfter(dia) ? inicio : dia;
        final fimConsulta = fim.isBefore(proximo) ? fim : proximo;
        final total = await canal.invokeMethod<int>('consultar', {
          'inicio': inicioConsulta.millisecondsSinceEpoch,
          'fim': fimConsulta.millisecondsSinceEpoch,
        });
        if (total != null && total >= 0) {
          final data = dia.toIso8601String().split('T').first;
          await banco.rawInsert(
            'INSERT OR REPLACE INTO passos (atendimento, dia, total) VALUES '
            '(?, ?, MAX(?, COALESCE((SELECT total FROM passos '
            'WHERE atendimento = ? AND dia = ?), 0)))',
            [atendimento['id'], data, total, atendimento['id'], data],
          );
        }
        dia = proximo;
      }
    }
    _diaConsultado = diaAtual;
    await _lerTotais(banco);
  }

  void _notificar() {
    if (!_descartado) notifyListeners();
  }

  @override
  void dispose() {
    _descartado = true;
    _timer?.cancel();
    if (_observando) WidgetsBinding.instance.removeObserver(this);
    final operacao = _operacao ?? Future<void>.value();
    final banco = _banco;
    if (banco != null) {
      unawaited(operacao
          .then((_) => banco)
          .then((db) => db.close())
          .catchError((Object _) {}));
    }
    super.dispose();
  }
}
