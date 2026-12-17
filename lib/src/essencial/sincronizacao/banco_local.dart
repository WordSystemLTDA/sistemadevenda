import 'dart:convert';
import 'dart:math';
import '../diagnosticos/servico_diagnostico.dart';
import '../servicos/modelos/modelo_config_bigchef.dart';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

/// Dados de trabalho usam SQLite; preferencias continuam apenas para ajustes.
class BancoLocal {
  static BancoLocal? instancia;
  final Database db;
  String servidor = '';

  BancoLocal(this.db);

  static Future<BancoLocal> abrir(
      {DatabaseFactory? factory, String? path}) async {
    final fabrica = factory ?? databaseFactory;
    final banco = await fabrica.openDatabase(
      path ?? '${await fabrica.getDatabasesPath()}/garcom_offline.db',
      options: OpenDatabaseOptions(
        version: 2,
        onConfigure: (db) async {
          await db.execute('PRAGMA synchronous = FULL');
        },
        onCreate: (db, _) async {
          await db.execute('CREATE TABLE documentos ('
              'chave TEXT PRIMARY KEY, valor TEXT NOT NULL)');
          await db.execute('CREATE TABLE consultas ('
              'escopo TEXT NOT NULL, chave TEXT NOT NULL, valor TEXT NOT NULL, '
              'atualizado INTEGER NOT NULL, PRIMARY KEY (escopo, chave))');
          await db.execute('CREATE TABLE operacoes ('
              'id TEXT PRIMARY KEY, escopo TEXT NOT NULL, '
              'atendimento TEXT NOT NULL, acao TEXT NOT NULL, '
              'estado TEXT NOT NULL, dados TEXT NOT NULL, '
              'impressoes TEXT NOT NULL, destino TEXT NOT NULL, '
              'criado INTEGER NOT NULL, tentativas INTEGER NOT NULL DEFAULT 0, '
              'proxima INTEGER NOT NULL DEFAULT 0, erro TEXT, resposta TEXT, '
              'codigo_erro TEXT)');
          await db.execute('CREATE INDEX fila_por_escopo '
              'ON operacoes (escopo, estado, criado)');
        },
        onUpgrade: (db, anterior, _) async {
          if (anterior < 2) {
            await db
                .execute('ALTER TABLE operacoes ADD COLUMN codigo_erro TEXT');
          }
        },
      ),
    );
    return BancoLocal(banco);
  }

  static String novoId() => List.generate(24,
          (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'))
      .join();

  static String escopo(String servidor, String empresa, String usuario) =>
      jsonEncode([servidor, empresa, usuario]);

  String get chaveCarrinhos => 'carrinhos:$servidor';

  static Future<String?> lerDocumento(DatabaseExecutor db, String chave) async {
    final linhas = await db.query('documentos',
        where: 'chave = ?', whereArgs: [chave], limit: 1);
    return linhas.firstOrNull?['valor'] as String?;
  }

  static Future<void> gravarDocumento(
          DatabaseExecutor db, String chave, String valor) async =>
      db.insert('documentos', {'chave': chave, 'valor': valor},
          conflictAlgorithm: ConflictAlgorithm.replace);

  Future<String?> ler(String chave) => lerDocumento(db, chave);
  Future<void> gravar(String chave, String valor) =>
      gravarDocumento(db, chave, valor);

  Future<void> migrarPreferencia(String origem, String destino) async {
    final prefs = await SharedPreferences.getInstance();
    final valor = prefs.getString(origem);
    await db.transaction((tx) async {
      if (await lerDocumento(tx, destino) == null && valor != null) {
        await gravarDocumento(tx, destino, valor);
      }
    });
    // Remove somente depois do commit, nunca em caso de erro de armazenamento.
    if (valor != null && !await prefs.remove(origem)) {
      throw StateError(
          'Nao foi possivel concluir a migracao dos dados locais.');
    }
  }

  Future<List<Map<String, Object?>>> operacoes(String escopo) => db.query(
        'operacoes',
        where: 'escopo = ? AND estado NOT IN (?, ?)',
        whereArgs: [escopo, 'concluido', 'arquivado'],
        orderBy: 'criado, rowid',
      );

  Future<void> atualizarOperacao(String id, Map<String, Object?> campos) async {
    if (campos['erro'] != null && campos['erro'] != '') {
      ServicoDiagnostico.instancia.registrar(
          origem: 'lancamento.fila_local',
          mensagem: campos['erro'].toString(),
          dados: {
            'id_operacao': id,
            'estado_operacao': campos,
            'operacao': ServicoDiagnostico.instancia.contextoOperacao(id)
          });
    }
    await db.update('operacoes', campos, where: 'id = ?', whereArgs: [id]);
  }

  // O mesmo item pode aparecer pelo id local da abertura e pelo id definitivo.
  // A identificação de itens_venda continua a mesma nos dois casos.
  static String _chaveBrinde(String escopo, String item) =>
      'preparo-brinde:$escopo:$item';

  static Future<bool> brindeEnfileirado(
      DatabaseExecutor executor, String escopo, String item) async {
    final operacao = await lerDocumento(executor, _chaveBrinde(escopo, item));
    if (operacao == null) return false;
    final registros = await executor.query('operacoes',
        columns: ['estado'],
        where: 'id = ? AND escopo = ?',
        whereArgs: [operacao, escopo]);
    return registros.isNotEmpty && registros.single['estado'] != 'arquivado';
  }

  static Set<String> _brindesDoPreparo(List<String> impressoes) {
    final ids = <String>{};
    for (final mensagem in impressoes) {
      if (!mensagem.contains('"brindePendentePreparo"')) continue;
      final preparo = jsonDecode(mensagem) as Map;
      if (preparo['tipoImpressao'].toString() != '1' ||
          preparo['protocoloImpressao'] != 2) {
        continue;
      }
      for (final item in (preparo['produtos'] as List).whereType<Map>()) {
        final id = item['iditensvenda'].toString();
        if (item['brindePendentePreparo'] == true && (int.tryParse(id) ?? 0) > 0) {
          ids.add(id);
        }
      }
    }
    return ids;
  }

  Future<String> guardarPedido({
    required String escopo,
    required String chaveCarrinho,
    required String atendimento,
    required List<Map<String, dynamic>> itens,
    required Map<String, dynamic> dados,
    required List<String> impressoes,
    required String destino,
    bool recorrentes = false,
    String acao = 'produtos',
    String? idOperacao,
    bool permitirBloqueado = false,
  }) async {
    final id = idOperacao ?? novoId();
    final campo = recorrentes ? 'recorrentes' : 'itens';
    final brindes = acao == 'produtos' && !recorrentes
        ? _brindesDoPreparo(impressoes)
        : const <String>{};
    await db.transaction((tx) async {
      final carrinhos =
          jsonDecode(await lerDocumento(tx, chaveCarrinhos) ?? '{}')
              as Map<String, dynamic>;
      final carrinho = carrinhos[chaveCarrinho] as Map<String, dynamic>?;
      if ((itens.isEmpty && brindes.isEmpty) ||
          carrinho == null ||
          ((carrinho['encerrado'] == true || carrinho['bloqueado'] == true) &&
              !permitirBloqueado) ||
          jsonEncode(carrinho[campo]) != jsonEncode(itens)) {
        throw StateError('O carrinho mudou. Confira os produtos novamente.');
      }
      for (final item in brindes) {
        if (await brindeEnfileirado(tx, escopo, item)) {
          throw StateError(
              'Este brinde já foi enviado. Reabra o carrinho para conferir.');
        }
        await gravarDocumento(tx, _chaveBrinde(escopo, item), id);
      }
      await tx.insert('operacoes', {
        'id': id,
        'escopo': escopo,
        'atendimento': atendimento,
        'acao': acao,
        'estado': 'pendente',
        'dados': jsonEncode({
          ...dados,
          if (brindes.isNotEmpty) 'brindes_preparo': brindes.toList(),
        }),
        'impressoes': jsonEncode(impressoes),
        'destino': destino,
        'criado': DateTime.now().millisecondsSinceEpoch,
      });
      carrinho[campo] = [];
      if (recorrentes) carrinho['recorrentesImportados'] = true;
      await gravarDocumento(tx, chaveCarrinhos, jsonEncode(carrinhos));
    });
    ServicoDiagnostico.instancia.lembrarOperacao(id, {
      'atendimento': atendimento,
      'acao': acao,
      'dados': dados,
      'itens': itens
    });
    return id;
  }

  Future<void> guardarConsulta(
      String escopo, String chave, Object? valor) async {
    if (valor is Map &&
        chave.startsWith('["config_bigchef/listar.php",') &&
        ModeloConfigBigchef.lerTipoImpressaoAcompanhamento(valor) == null) {
      await db.transaction((tx) async {
        final anterior = (await tx.query('consultas',
                columns: ['valor'],
                where: 'escopo = ? AND chave = ?',
                whereArgs: [escopo, chave],
                limit: 1))
            .firstOrNull;
        final dadosAnteriores =
            jsonDecode(anterior?['valor'] as String? ?? '{}');
        final modo = dadosAnteriores is Map
            ? ModeloConfigBigchef.lerTipoImpressaoAcompanhamento(
                dadosAnteriores)
            : null;
        await _gravarConsulta(
            tx,
            escopo,
            chave,
            modo == null
                ? valor
                : {
                    ...valor,
                    ModeloConfigBigchef.chaveTipoImpressaoAcompanhamento: modo,
                  });
      });
      return;
    }
    await _gravarConsulta(db, escopo, chave, valor);
  }

  Future<void> _gravarConsulta(DatabaseExecutor executor, String escopo,
      String chave, Object? valor) async {
    await executor.insert(
        'consultas',
        {
          'escopo': escopo,
          'chave': chave,
          'valor': jsonEncode(valor),
          'atualizado': DateTime.now().millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// O preparo iniciado antes de uma consulta da tela nao substitui seu preco
  /// ou configuracao mais recente. A comparacao faz parte da mesma gravacao.
  Future<void> guardarConsultaPreparada(
      String escopo, String chave, Object? valor, int inicio) async {
    await db.rawInsert(
      'INSERT INTO consultas (escopo, chave, valor, atualizado) VALUES (?, ?, ?, ?) '
      'ON CONFLICT (escopo, chave) DO UPDATE SET '
      'valor = excluded.valor, atualizado = excluded.atualizado '
      'WHERE consultas.atualizado < ?',
      [
        escopo,
        chave,
        jsonEncode(valor),
        DateTime.now().millisecondsSinceEpoch,
        inicio
      ],
    );
  }

  Future<Map<String, Object?>?> consulta(String escopo, String chave) async =>
      (await db.query('consultas',
              where: 'escopo = ? AND chave = ?',
              whereArgs: [escopo, chave],
              limit: 1))
          .firstOrNull;
}
