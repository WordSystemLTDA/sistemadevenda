import 'dart:convert';

import 'package:app/src/essencial/sincronizacao/banco_local.dart';
import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';

/// Cancelar a operacao nao altera nem estorna o pagamento do cliente.
/// O mesmo ID permanece duravel ate o servidor confirmar o cancelamento.
class CancelamentosDeliveryOffline {
  final BancoLocal banco;
  final String escopo;
  CancelamentosDeliveryOffline(this.banco, this.escopo);

  static bool precisaCorrigirSenha(Map<String, Object?> op) =>
      op['acao'] == 'cancelar_delivery' &&
      op['estado'] == 'conflito' &&
      (op['codigo_erro'] == 'cancelamento_nao_autorizado' ||
          op['erro']?.toString().trim() ==
              'Senha Admin de cancelamento incorreta.');

  Future<Map<String, Object?>?> operacao(String id) async =>
      (await banco.db.query('operacoes',
              where: 'escopo = ? AND id = ? AND acao = ?',
              whereArgs: [escopo, id, 'cancelar_delivery'],
              limit: 1))
          .firstOrNull;

  Future<Set<String>> pedidosOcultos() async => {
        for (final op in await banco.db.query('operacoes',
            columns: ['atendimento'],
            where: "escopo = ? AND acao = 'cancelar_delivery' "
                "AND estado NOT IN ('conflito', 'arquivado')",
            whereArgs: [escopo]))
          op['atendimento'] as String,
      };

  Future<String?> statusFinalDoPedido(String id) async {
    final linha = (await banco.db.query('operacoes',
            columns: ['dados'],
            where:
                "escopo = ? AND atendimento = ? AND acao = 'cancelar_delivery' "
                "AND estado NOT IN ('conflito', 'arquivado')",
            whereArgs: [escopo, id],
            orderBy: 'criado DESC',
            limit: 1))
        .firstOrNull;
    if (linha == null) return null;
    final dados = jsonDecode(linha['dados'] as String? ?? '{}');
    return dados is Map && dados['status_final'] == 'Recusado'
        ? 'Recusado'
        : 'Cancelado';
  }

  static bool afetaOperacao(Map<String, Object?> op, Set<String> cancelados) {
    if (cancelados.contains(op['atendimento'])) return true;
    if (op['acao'] != 'delivery') return false;
    final recibo = jsonDecode(op['resposta'] as String? ?? '{}') as Map;
    return cancelados.contains(recibo['idDelivery']?.toString());
  }

  Future<String> guardar({
    required String id,
    required String empresa,
    required String usuario,
    required String senha,
    required String motivo,
    required String etapa,
    required String destino,
    String statusFinal = 'Cancelado',
  }) async {
    if (escopo.isEmpty || (int.tryParse(id) ?? 0) <= 0) {
      throw StateError('Pedido invalido para cancelamento.');
    }
    if (senha.trim().isEmpty) {
      throw StateError('Informe a senha Admin.');
    }
    if (!{'Cancelado', 'Recusado'}.contains(statusFinal)) {
      throw StateError('Situação final inválida para o pedido.');
    }
    return banco.db.transaction((tx) async {
      final anteriores = await tx.query('operacoes',
          where: "escopo = ? AND atendimento = ? "
              "AND acao = 'cancelar_delivery' AND estado <> 'arquivado'",
          whereArgs: [escopo, id],
          orderBy: 'criado DESC, rowid DESC');
      final anterior =
          anteriores.where((op) => op['estado'] != 'conflito').firstOrNull;
      if (anterior != null) return anterior['id'] as String;
      final recusada = anteriores.where(precisaCorrigirSenha).firstOrNull;
      final operacao = recusada?['id'] as String? ?? BancoLocal.novoId();
      final dados = _autorizar(
          operacao,
          {
            'empresa': empresa,
            'id_usuario': usuario,
            'id': id,
            'motivo': motivo.trim(),
            'status_final': statusFinal,
            'statusOrigem': etapa,
          },
          senha);
      if (recusada != null) {
        await _recolocarNaFila(tx, operacao, dados);
        return operacao;
      }
      await tx.insert('operacoes', {
        'id': operacao,
        'escopo': escopo,
        'atendimento': id,
        'acao': 'cancelar_delivery',
        'estado': 'pendente',
        'dados': dados,
        'impressoes': '[]',
        'destino': destino,
        'criado': DateTime.now().millisecondsSinceEpoch,
      });
      return operacao;
    });
  }

  Future<void> corrigirSenha(Map<String, Object?> op, String senha) async {
    if (!precisaCorrigirSenha(op) || op['escopo'] != escopo) return;
    final id = op['id'] as String;
    final dados = jsonDecode(op['dados'] as String) as Map<String, dynamic>;
    await _recolocarNaFila(banco.db, id, _autorizar(id, dados, senha));
  }

  String _autorizar(String id, Map<String, dynamic> dados, String senha) {
    if (senha.trim().isEmpty) throw StateError('Informe a senha Admin.');
    final contexto = jsonEncode([
      'cancelar_delivery',
      id,
      dados['empresa'],
      dados['id_usuario'],
      dados['id'],
    ]);
    final autorizacao =
        Hmac(sha256, utf8.encode(senha.trim())).convert(utf8.encode(contexto));
    return jsonEncode({...dados, 'autorizacao_cancelamento': '$autorizacao'});
  }

  Future<void> _recolocarNaFila(
      DatabaseExecutor db, String id, String dados) async {
    // A API reverte a operacao inteira ao recusar a senha, inclusive o recibo.
    await db.update(
      'operacoes',
      {
        'dados': dados,
        'estado': 'pendente',
        'tentativas': 0,
        'proxima': 0,
        'codigo_erro': null,
        'erro': null,
      },
      where: "id = ? AND escopo = ? AND estado = 'conflito'",
      whereArgs: [id, escopo],
    );
  }
}
