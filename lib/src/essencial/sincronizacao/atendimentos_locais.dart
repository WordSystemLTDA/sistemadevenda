import 'dart:convert';

import 'package:dio/dio.dart';

import 'banco_local.dart';
import 'cache_consultas.dart';
import 'pedidos_compartilhados.dart';

/// Identidades locais permanecem estaveis mesmo com uma tela/carrinho aberto.
class AtendimentosLocais {
  final BancoLocal banco;
  final String escopo;
  AtendimentosLocais(this.banco, this.escopo);

  static bool local(String id) => id.startsWith('local:');

  Future<Map<String, Object?>?> abertura(String id) async =>
      (await banco.db.query('operacoes',
              where: 'escopo = ? AND atendimento = ? AND acao = ?',
              whereArgs: [escopo, id, 'abertura'],
              limit: 1))
          .firstOrNull;

  Future<List<Map<String, Object?>>> _aberturasAtivas() => banco.db.query(
        'operacoes',
        where: "escopo = ? AND acao = 'abertura' "
            "AND estado NOT IN ('conflito', 'arquivado')",
        whereArgs: [escopo],
      );

  Future<String?> idLocalConfirmado(String idServidor) async {
    for (final abertura in await _aberturasAtivas()) {
      if (recibo(abertura)['id_comanda_pedido']?.toString() == idServidor) {
        return abertura['atendimento'] as String;
      }
    }
    return null;
  }

  Future<({String id, String idCliente})?> aberturaPendenteDoRecurso(
      String tipo, String idRecurso) async {
    final pendentes = await banco.db.query('operacoes',
        columns: ['atendimento', 'dados'],
        where: 'escopo = ? AND acao = ? AND estado = ? AND resposta IS NULL',
        whereArgs: [escopo, 'abertura', 'pendente']);
    for (final abertura in pendentes) {
      final campos = dados(abertura);
      if (campos['id_$tipo']?.toString() == idRecurso) {
        return (
          id: abertura['atendimento'] as String,
          idCliente: campos['id_cliente']?.toString() ?? '0',
        );
      }
    }
    return null;
  }

  static Map<String, dynamic> dados(Map<String, Object?> op) =>
      jsonDecode(op['dados'] as String) as Map<String, dynamic>;

  static Map<String, dynamic> recibo(Map<String, Object?> op) =>
      jsonDecode(op['resposta'] as String? ?? '{}') as Map<String, dynamic>;

  static bool _encerradaNoServidor(Map<String, Object?> op, Map estado) {
    final real = recibo(op)['id_comanda_pedido']?.toString();
    if (real == null ||
        (estado['atendimentos'] as Map? ?? {}).containsKey(real)) {
      return false;
    }
    final original = dados(op);
    final tipo = original['tipo'];
    final chave = '$tipo:${original['id_$tipo']}';
    final atual = (estado['recursos'] as Map?)?[chave] as Map?;
    // So uma consulta posterior pode encerrar uma abertura ja confirmada.
    return atual?['versao'] != null &&
        atual!['versao'] != (original['recursos'] as Map?)?[chave];
  }

  Future<String> idServidor(String id) async {
    if (PedidosCompartilhados.local(id)) {
      throw StateError('Aguarde a confirmacao do pedido recebido pelo Wi-Fi.');
    }
    if (!local(id)) return id;
    final op = await abertura(id);
    final real = op == null ? null : recibo(op)['id_comanda_pedido'];
    if (real == null || ['conflito', 'arquivado'].contains(op!['estado'])) {
      throw StateError(
          'Aguarde a confirmacao da abertura para alterar este atendimento.');
    }
    return real.toString();
  }

  /// Resolve a identidade confirmada no servidor e impede o recebimento
  /// somente quando ainda existe uma alteração que pode mudar a conta.
  ///
  /// Operações em `registrado` já foram confirmadas pelo servidor e podem
  /// estar aguardando apenas a impressão local, portanto não bloqueiam o caixa.
  Future<String> idServidorParaRecebimento(String id) async {
    final real = await idServidor(id);
    final partes = jsonDecode(escopo) as List;
    final compartilhados = PedidosCompartilhados(banco)
      ..configurar(
          escopo,
          'online|${Uri.parse(partes[0] as String).host.toLowerCase()}|${partes[1]}',
          null);
    if (await compartilhados.temPendencia(real)) {
      throw StateError(
          'Existe um pedido recebido pelo Wi-Fi ainda nao confirmado. Aguarde a sincronizacao antes de receber.');
    }
    final atendimentos = <String>{id, real}.toList(growable: false);
    final marcadores = List.filled(atendimentos.length, '?').join(', ');
    final operacoes = await banco.db.query(
      'operacoes',
      where: 'escopo = ? AND atendimento IN ($marcadores) '
          "AND estado NOT IN ('concluido', 'arquivado', 'registrado')",
      whereArgs: [escopo, ...atendimentos],
      orderBy: 'criado, rowid',
    );
    if (operacoes.any((operacao) => operacao['estado'] == 'conflito')) {
      throw StateError(
        'Existe uma alteração com conflito neste atendimento. '
        'Confira as pendências antes de receber a conta.',
      );
    }
    if (operacoes.isNotEmpty) {
      throw StateError(
        'Existe um pedido deste atendimento ainda não confirmado pelo servidor. '
        'Conecte-se e tente novamente antes de receber a conta.',
      );
    }
    return real;
  }

  Future<String> abrir(Map<String, dynamic> dados, String destino) async {
    final operacao = BancoLocal.novoId();
    final id = 'local:$operacao';
    await banco.db.transaction((tx) async {
      final pendentes = await tx.query('operacoes',
          where:
              "escopo = ? AND acao = 'abertura' AND estado NOT IN ('arquivado', 'conflito')",
          whereArgs: [escopo]);
      final estado = jsonDecode(
          await BancoLocal.lerDocumento(tx, 'estado:$escopo') ?? '{}') as Map;
      for (final op in pendentes) {
        if (_encerradaNoServidor(op, estado)) continue;
        final anterior = AtendimentosLocais.dados(op);
        if (['id_mesa', 'id_comanda'].any((campo) =>
            dados[campo] != '0' && dados[campo] == anterior[campo])) {
          throw StateError(
              'Esta mesa ou comanda já tem uma abertura salva. Aguarde a sincronização do encerramento antes de abrir novamente.');
        }
      }
      await tx.insert('operacoes', {
        'id': operacao,
        'escopo': escopo,
        'atendimento': id,
        'acao': 'abertura',
        'estado': 'pendente',
        'dados': jsonEncode(dados),
        'impressoes': '[]',
        'destino': destino,
        'criado': DateTime.now().millisecondsSinceEpoch,
      });
    });
    return id;
  }

  Future<Map<String, dynamic>> detalhe(String id) async {
    final op = await abertura(id);
    if (op == null) {
      throw StateError('Atendimento local nao encontrado nesta conta.');
    }
    final recebido = await banco.ler('recebimento-atendimento:$escopo:$id');
    if (recebido != null) {
      final snapshot = jsonDecode(recebido) as Map;
      if (snapshot['ultima_operacao'] != null) {
        return Map<String, dynamic>.from(snapshot['detalhe']);
      }
    }
    final estado = jsonDecode(await banco.ler('estado:$escopo') ?? '{}') as Map;
    final base = Map<String, dynamic>.from(dados(op)['detalhe'] as Map);
    final resposta = recibo(op);
    final itens = <dynamic>[];
    for (final pedido in await banco.db.query('operacoes',
        where:
            "escopo = ? AND atendimento = ? AND acao = 'produtos' AND estado <> 'arquivado'",
        whereArgs: [escopo, id])) {
      itens.addAll(dados(pedido)['produtos'] as List? ?? []);
    }
    final total = itens.fold<double>(
        0,
        (soma, item) =>
            soma +
            (double.tryParse(item['valorVenda'].toString()) ?? 0) *
                (double.tryParse(item['quantidade'].toString()) ?? 0));
    return {
      ...base,
      'id': id,
      'produtos': itens,
      'status': ['conflito', 'arquivado'].contains(op['estado']) ||
              _encerradaNoServidor(op, estado)
          ? 'Fechamento'
          : 'Andamento',
      'numeroPedido': resposta['numeroPedido']?.toString() ?? '',
      'valorTotal': total.toStringAsFixed(2)
    };
  }

  Future<List<dynamic>> projetarLista(
      List<dynamic> grupos, String tipo, String pesquisa) async {
    final campo = tipo == 'mesa' ? 'mesas' : 'comandas';
    final ocupado = tipo == 'mesa' ? 'mesaOcupada' : 'comandaOcupada';
    final copia =
        List<Map<String, dynamic>>.from(jsonDecode(jsonEncode(grupos)) as List);
    final idsNaLista = {
      for (final grupo in copia)
        for (final recurso in grupo[campo] as List? ?? [])
          recurso['idComandaPedido']?.toString(),
    };
    final aberturas = await _aberturasAtivas();
    final estado = jsonDecode(await banco.ler('estado:$escopo') ?? '{}') as Map;
    final projetados = <String>{};
    for (final op in aberturas) {
      final d = dados(op);
      final id = d['id_$tipo'];
      final resposta = recibo(op);
      final real = resposta['id_comanda_pedido'];
      // A mesma conta confirmada pode aparecer na mesa e na comanda vinculada.
      if (d['tipo'] != tipo &&
          (real == null || !idsNaLista.contains(real.toString()))) {
        continue;
      }
      final localId = op['atendimento'] as String;
      final recebido =
          await banco.ler('recebimento-atendimento:$escopo:$localId');
      if (recebido != null &&
          jsonDecode(recebido)['detalhe']['status'] == 'Finalizada') {
        continue;
      }
      if (real != null) {
        var encontrado = false;
        for (final grupo in copia) {
          for (final recurso in grupo[campo] as List? ?? []) {
            if (recurso['idComandaPedido']?.toString() == real.toString()) {
              recurso['idComandaPedido'] = localId;
              encontrado = true;
            }
          }
        }
        if (encontrado || _encerradaNoServidor(op, estado)) continue;
      }
      if (d['tipo'] != tipo) continue;
      final detalhe = await this.detalhe(localId);
      if (pesquisa.isNotEmpty &&
          !['nome', 'nomeCliente', 'codigo', 'observacaoDoPedido'].any((c) =>
              (detalhe[c] ?? '')
                  .toString()
                  .toLowerCase()
                  .contains(pesquisa.toLowerCase()))) {
        continue;
      }
      // Nao esconde outro atendimento ja recebido do servidor.
      if (copia.any((g) => (g[campo] as List? ?? [])
          .any((r) => r['id'] == id && r[ocupado] == true))) {
        continue;
      }
      for (final grupo in copia) {
        (grupo[campo] as List?)?.removeWhere((r) => r['id'] == id);
      }
      var grupo = copia.where((g) => g['titulo'] == 'Ocupadas').firstOrNull;
      if (grupo == null) {
        grupo = {'titulo': 'Ocupadas', campo: <dynamic>[]};
        copia.insert(0, grupo);
      }
      (grupo[campo] as List).add({
        'id': id,
        'nome': detalhe['nome'],
        'codigo': detalhe['codigo'],
        'ativo': 'Sim',
        ocupado: true,
        'idComandaPedido': localId,
        'idCliente': detalhe['idCliente'],
        'nomeCliente': detalhe['nomeCliente'],
        'obs': detalhe['observacaoDoPedido'],
        'nomeMesa': detalhe['nomeMesa'],
        'idmesa': detalhe['idMesa'],
        'dataAbertura': detalhe['dataAbertura'],
        'horaAbertura': '',
        'dataultimopedido': '',
        'valor': detalhe['valorTotal'],
        'fechamento': false,
      });
      projetados.add(localId);
    }
    // O encerramento permanece visível mesmo quando a lista vem do cache,
    // sem ocultar uma nova abertura que outro aparelho já criou no servidor.
    final recebidos = await banco.db.query('documentos',
        where: 'chave LIKE ?',
        whereArgs: ['recebimento-atendimento:$escopo:%']);
    for (final registro in recebidos) {
      final snapshot = jsonDecode(registro['valor'] as String) as Map;
      if (snapshot['tipo'] != tipo || snapshot['ultima_operacao'] == null) {
        continue;
      }
      final detalhe = snapshot['detalhe'] as Map;
      if (detalhe['status'] != 'Finalizada') continue;
      final operacao = (await banco.db.query('operacoes',
              where: 'escopo = ? AND id = ?',
              whereArgs: [escopo, snapshot['ultima_operacao']]))
          .firstOrNull;
      if (operacao == null ||
          ['conflito', 'arquivado'].contains(operacao['estado'])) {
        continue;
      }
      final localId = operacao['atendimento'] as String;
      final abertura = await this.abertura(localId);
      final real = abertura == null
          ? localId
          : recibo(abertura)['id_comanda_pedido']?.toString();
      final recursoId =
          detalhe[tipo == 'mesa' ? 'idMesa' : 'idComanda']?.toString();
      Map<String, dynamic>? livre;
      for (final grupo in copia) {
        final itens = grupo[campo] as List? ?? [];
        itens.removeWhere((r) {
          if (r['id']?.toString() != recursoId ||
              ![localId, real, '0', null]
                  .contains(r['idComandaPedido']?.toString())) {
            return false;
          }
          livre = {
            ...Map<String, dynamic>.from(r),
            ocupado: false,
            'idComandaPedido': '0',
            'idCliente': '0',
            'nomeCliente': '',
            'valor': '0',
            'fechamento': false
          };
          return true;
        });
      }
      if (livre == null &&
          AtendimentosLocais.local(localId) &&
          !copia.any((g) => (g[campo] as List? ?? [])
              .any((r) => r['id']?.toString() == recursoId))) {
        livre = {
          'id': recursoId,
          'nome': detalhe['nome'],
          'codigo': detalhe['codigo'],
          'ativo': 'Sim',
          ocupado: false,
          'idComandaPedido': '0',
          'valor': '0'
        };
      }
      if (livre != null) {
        var grupo = copia.where((g) => g['titulo'] == 'Livres').firstOrNull;
        if (grupo == null) {
          grupo = {'titulo': 'Livres', campo: <dynamic>[]};
          copia.add(grupo);
        }
        (grupo[campo] as List).add(livre);
      }
    }
    // Itens de um atendimento ja aberto tambem precisam aparecer no cartao.
    final produtos = await banco.db.query('operacoes',
        where: "escopo = ? AND acao = 'produtos' AND estado = 'pendente'",
        whereArgs: [escopo]);
    for (final op in produtos) {
      final d = dados(op);
      if (d['tipo'] != tipo || projetados.contains('${op['atendimento']}')) {
        continue;
      }
      for (final grupo in copia) {
        for (final recurso in grupo[campo] as List? ?? []) {
          if ('${recurso['idComandaPedido']}' != '${op['atendimento']}') {
            continue;
          }
          recurso['valor'] = (PedidosCompartilhados.numero(recurso['valor']) +
                  PedidosCompartilhados.total(d))
              .toStringAsFixed(2);
          recurso['dataultimopedido'] =
              DateTime.fromMillisecondsSinceEpoch(op['criado'] as int)
                  .toIso8601String();
        }
      }
    }
    return copia;
  }

  Future<Map<String, dynamic>> projetarDetalhe(
      Map<String, dynamic> base, String tipo) async {
    final id = '${base['id']}';
    final opcoes = await banco.db.query('operacoes',
        where: "escopo = ? AND acao = 'produtos' AND estado = 'pendente'",
        whereArgs: [escopo]);
    final copia =
        Map<String, dynamic>.from(jsonDecode(jsonEncode(base)) as Map);
    final brindes = (copia['produtos'] as List? ?? const [])
        .whereType<Map>()
        .where((item) => item['brindePendentePreparo'] == true);
    for (final item in brindes) {
      if (await BancoLocal.brindeEnfileirado(
          banco.db, escopo, item['iditensvenda'].toString())) {
        item['brindePendentePreparo'] = false;
      }
    }
    for (final op in opcoes) {
      final d = dados(op);
      if (d['tipo'] != tipo) continue;
      final atendimento = '${op['atendimento']}';
      if (atendimento != id) {
        if (!local(atendimento)) continue;
        final origem = await abertura(atendimento);
        if (origem == null || '${recibo(origem)['id_comanda_pedido']}' != id) {
          continue;
        }
      }
      copia['produtos'] = [
        ...copia['produtos'] as List? ?? [],
        for (final p in d['produtos'] as List? ?? [])
          {
            ...Map<String, dynamic>.from(p as Map),
            'novo': false,
            'iditensvenda': 'local-item:${op['id']}'
          }
      ];
      copia['valorTotal'] = (PedidosCompartilhados.numero(copia['valorTotal']) +
              PedidosCompartilhados.total(d))
          .toStringAsFixed(2);
    }
    return copia;
  }

  Future<String> nomeCliente(String id) async {
    final chave = CacheConsultas.chave(RequestOptions(
        path: 'comandas/listar_clientes.php',
        queryParameters: {
          'empresa': (jsonDecode(escopo) as List)[1],
          'pesquisa': ''
        }));
    final consulta = await banco.consulta(escopo, chave);
    if (consulta == null) return '';
    final clientes = jsonDecode(consulta['valor'] as String) as List;
    final cliente = clientes
        .whereType<Map>()
        .where((c) => c['id'].toString() == id)
        .firstOrNull;
    return (cliente?['nome'] ?? cliente?['razao_social'] ?? '').toString();
  }
}
