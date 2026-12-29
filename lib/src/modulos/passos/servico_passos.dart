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

class _LeituraAoVivo {
  _LeituraAoVivo(this.banco, this.id, this.dia, this.total);

  final Database banco;
  final int id;
  final DateTime dia;
  int total;
  StreamSubscription<int>? assinatura;
  Timer? gravacao;
}

class ServicoPassos extends ChangeNotifier with WidgetsBindingObserver {
  ServicoPassos({DatabaseFactory? fabrica, DateTime Function()? relogio})
      : _fabrica = fabrica,
        _relogio = relogio ?? DateTime.now;

  static const canal = MethodChannel('bigchef/passos');
  static const canalAoVivo = EventChannel('bigchef/passos/ao_vivo');
  final DatabaseFactory? _fabrica;
  final DateTime Function() _relogio;
  Future<Database>? _banco;
  Future<void>? _operacao;
  Timer? _timer;
  _LeituraAoVivo? _leitura;
  Future<void>? _gravando;
  Future<void>? _fechamento;

  @visibleForTesting
  Future<void>? get fechamentoBanco => _fechamento;
  bool _emPrimeiroPlano = false;
  bool _alternando = false;
  bool _observando = false;
  bool _descartado = false;
  bool _fonteAtiva = false;
  DateTime? _diaConsultado;
  int? _atendimento;

  EstadoPassos estado = EstadoPassos.verificando;
  bool get ocupado => _alternando;
  bool get emAtendimento => _atendimento != null;
  DateTime get hoje => inicioDiaOperacional(_relogio());
  Map<DateTime, int> totais = const {};

  void iniciar() {
    if (_observando || _descartado) return;
    _observando = true;
    _emPrimeiroPlano = WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    unawaited(atualizar());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _emPrimeiroPlano = state == AppLifecycleState.resumed;
    _timer?.cancel();
    if (_emPrimeiroPlano) {
      unawaited(atualizar());
    } else {
      _pararLeitura();
    }
  }

  void _agendar() {
    _timer?.cancel();
    if (!_emPrimeiroPlano || _descartado) return;
    final ateVirada = deslocarDiaOperacional(hoje, 1).difference(_relogio());
    // O histórico cobre atrasos do sensor e aparelhos sem eventos ao vivo.
    final intervalo = switch ((emAtendimento, estado)) {
      (false, _) => ateVirada,
      (true, EstadoPassos.pronto) =>
        Duration(seconds: _leitura == null ? 8 : 30),
      _ => const Duration(minutes: 1),
    };
    _timer = Timer(ateVirada < intervalo ? ateVirada : intervalo, () {
      unawaited(atualizar(historico: false));
    });
  }

  Future<void> atualizar({bool historico = true}) {
    if (_alternando) return _operacao ?? Future<void>.value();
    return _executar((banco) => _atualizar(banco, historico: historico));
  }

  Future<void> alternarAtendimento() async {
    if (_descartado || _alternando) return;
    final inicioOuFim = _relogio().millisecondsSinceEpoch;
    _alternando = true;
    _pararLeitura();
    _notificar();
    // Uma atualização automática em andamento não pode descartar o toque.
    try {
      if (_operacao != null) await _operacao;
      _pararLeitura();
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
    } finally {
      _alternando = false;
      _notificar();
    }
  }

  Future<void> abrirAjustes() => canal.invokeMethod<void>('ajustes');

  Future<bool> resolverServicosGoogle() async =>
      await canal.invokeMethod<bool>('servicosGoogle') ?? false;

  Future<void> _executar(Future<void> Function(Database) acao) {
    if (_descartado) return Future<void>.value();
    return _operacao ??= _abrirBanco().then((banco) async {
      await _gravando;
      if (_descartado) return;
      final ativos = await banco.query('atendimentos',
          columns: ['id'], where: 'fim IS NULL', limit: 1);
      _atendimento = ativos.firstOrNull?['id'] as int?;
      if (_diaConsultado == null) await _lerTotais(banco);
      if (_descartado) return;
      await acao(banco);
    }).onError<MissingPluginException>((_, __) {
      estado = EstadoPassos.atualizacaoApp;
    }).catchError((Object erro) {
      if (kDebugMode) debugPrint('Passos indisponíveis (${erro.runtimeType}).');
      estado = EstadoPassos.indisponivel;
    }).whenComplete(() {
      if (!emAtendimento || estado != EstadoPassos.pronto) _pararLeitura();
      _operacao = null;
      _agendar();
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

  Future<int> _lerTotais(Database banco) async {
    final linhas = await banco.rawQuery(
        'SELECT dia, SUM(total) AS total, '
        'SUM(CASE WHEN atendimento = ? THEN total ELSE 0 END) AS atual '
        'FROM passos GROUP BY dia',
        [_atendimento]);
    final resultado = <DateTime, int>{};
    final leitura = _leitura;
    final diaAtual = hoje;
    var atual = 0;
    for (final linha in linhas) {
      final dia =
          deslocarDiaOperacional(DateTime.parse(linha['dia'] as String), 0);
      resultado[dia] = linha['total'] as int;
      if (dia == diaAtual) atual = linha['atual'] as int;
    }
    // As duas fontes medem o mesmo período. Preserva os turnos anteriores,
    // substituindo apenas a parcela do atendimento aberto pelo maior total.
    if (leitura != null &&
        leitura.dia == diaAtual &&
        leitura.id == _atendimento) {
      if (leitura.total > atual) {
        resultado[diaAtual] =
            (resultado[diaAtual] ?? 0) + leitura.total - atual;
      } else {
        leitura.total = atual;
      }
    }
    totais = resultado;
    return atual;
  }

  static Future<void> _salvar(
      Database banco, int id, DateTime dia, int total) async {
    final data = dia.toIso8601String().split('T').first;
    await banco.rawInsert(
      'INSERT OR REPLACE INTO passos (atendimento, dia, total) VALUES '
      '(?, ?, MAX(?, COALESCE((SELECT total FROM passos '
      'WHERE atendimento = ? AND dia = ?), 0)))',
      [id, data, total, id, data],
    );
  }

  void _gravarLeitura(_LeituraAoVivo leitura) {
    leitura.gravacao?.cancel();
    leitura.gravacao = null;
    _gravando = _salvar(leitura.banco, leitura.id, leitura.dia, leitura.total)
        .catchError((Object erro) {
      if (kDebugMode) {
        debugPrint('Falha ao salvar passos (${erro.runtimeType}).');
      }
    });
  }

  void _pararLeitura() {
    final leitura = _leitura;
    if (leitura == null) return;
    _leitura = null;
    unawaited(leitura.assinatura?.cancel());
    if (leitura.gravacao != null) _gravarLeitura(leitura);
  }

  void _acompanhar(Database banco, DateTime dia, DateTime inicio, int total) {
    final id = _atendimento;
    if (id == null ||
        _descartado ||
        !_emPrimeiroPlano ||
        dia != hoje ||
        _leitura != null) {
      return;
    }
    final leitura = _leitura = _LeituraAoVivo(banco, id, dia, total);
    void interromper() {
      if (_leitura != leitura) return;
      _pararLeitura();
      _agendar();
    }

    leitura.assinatura = canalAoVivo
        .receiveBroadcastStream({
          'inicio': inicio.millisecondsSinceEpoch,
          'total': total,
        })
        .cast<int>()
        .listen((passos) {
          if (_leitura != leitura ||
              _atendimento != id ||
              dia != hoje ||
              passos <= leitura.total) {
            return;
          }
          totais = {
            ...totais,
            dia: (totais[dia] ?? 0) + passos - leitura.total
          };
          leitura.total = passos;
          // Atualiza a tela de imediato e agrupa as gravações no aparelho.
          leitura.gravacao ??=
              Timer(const Duration(seconds: 5), () => _gravarLeitura(leitura));
          _notificar();
        }, onError: (Object _) => interromper(), onDone: interromper);
  }

  Future<void> _atualizar(Database banco, {required bool historico}) async {
    final agora = _relogio();
    final diaAtual = inicioDiaOperacional(agora);
    if (_leitura?.dia != diaAtual || _leitura?.id != _atendimento) {
      _pararLeitura();
      await _gravando;
    }
    estado = await _estadoNativo('estado').timeout(const Duration(seconds: 5));
    if (estado != EstadoPassos.pronto) {
      _fonteAtiva = false;
      return;
    }
    final mudouDia = _diaConsultado != diaAtual;
    final diasAnteriores = defaultTargetPlatform == TargetPlatform.iOS ? 6 : 9;
    final primeiroDia = historico || mudouDia
        ? deslocarDiaOperacional(diaAtual, -diasAnteriores)
        : diaAtual;
    final soAtual = emAtendimento && !historico && !mudouDia;
    final atendimentos = await banco.query('atendimentos',
        where: soAtual ? 'id = ?' : 'fim IS NULL OR fim > ?',
        whereArgs: [
          soAtual ? _atendimento : primeiroDia.millisecondsSinceEpoch
        ],
        orderBy: 'id DESC');
    if (atendimentos.isEmpty) return;
    if (!_fonteAtiva) {
      estado = await _estadoNativo('ativar');
      if (estado != EstadoPassos.pronto) return;
      _fonteAtiva = true;
    }

    DateTime? inicioAtivo;
    for (final atendimento in atendimentos) {
      if (_descartado) return;
      final id = atendimento['id'] as int;
      final inicio =
          DateTime.fromMillisecondsSinceEpoch(atendimento['inicio'] as int);
      if (id == _atendimento) {
        inicioAtivo = inicio.isAfter(diaAtual) ? inicio : diaAtual;
      }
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
        if (!fimConsulta.isAfter(inicioConsulta)) {
          dia = proximo;
          continue;
        }
        final total = await canal.invokeMethod<int>('consultar', {
          'inicio': inicioConsulta.millisecondsSinceEpoch,
          'fim': fimConsulta.millisecondsSinceEpoch,
        }).timeout(const Duration(seconds: 5), onTimeout: () => null);
        if (total != null && total >= 0) {
          await _salvar(banco, id, dia, total);
        }
        dia = proximo;
      }
    }
    _diaConsultado = diaAtual;
    final total = await _lerTotais(banco);
    if (inicioAtivo != null) _acompanhar(banco, diaAtual, inicioAtivo, total);
  }

  void _notificar() {
    if (!_descartado) notifyListeners();
  }

  @override
  void dispose() {
    _descartado = true;
    _pararLeitura();
    _timer?.cancel();
    if (_observando) WidgetsBinding.instance.removeObserver(this);
    final operacao = _operacao ?? Future<void>.value();
    final banco = _banco;
    if (banco != null) {
      final fechamento = _fechamento = operacao.then((_) async {
        await _gravando;
        await (await banco).close();
      });
      unawaited(fechamento.catchError((Object _) {}));
    }
    super.dispose();
  }
}
