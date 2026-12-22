import 'dart:convert';

import 'package:app/src/essencial/sincronizacao/pedidos_compartilhados.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_produto.dart';
import 'package:app/src/modulos/cardapio/uteis/produto_vendido_por_peso.dart';
import 'package:shared_preferences/shared_preferences.dart';

class GrupoItensPedido {
  final Modelowordprodutos produto;
  final List<Modelowordprodutos> itensOriginais;

  const GrupoItensPedido({
    required this.produto,
    required this.itensOriginais,
  });

  bool get possuiMaisDeUmLancamento => itensOriginais.length > 1;
}

// Lançamentos em uma mesma operação local podem compartilhar o ID temporário.
bool itemPedidoConfirmado(Modelowordprodutos produto) {
  final id = produto.iditensvenda?.trim() ?? '';
  return id.isNotEmpty &&
      id != '0' &&
      id != 'null' &&
      !id.startsWith('local-item:') &&
      !PedidosCompartilhados.local(id);
}

List<GrupoItensPedido> organizarItensPedido(
  List<Modelowordprodutos> produtos, {
  required bool agrupar,
  bool paraRepetir = false,
}) {
  if (!agrupar) {
    return produtos
        .map((produto) => GrupoItensPedido(
              produto: produto,
              itensOriginais: [produto],
            ))
        .toList();
  }

  final grupos = <String, List<Modelowordprodutos>>{};
  for (final (indice, produto) in produtos.indexed) {
    // Na conta, mesmo pesagens iguais com ID provisório são lançamentos distintos.
    final chave = !paraRepetir && produtoVendidoPorPeso(produto)
        ? 'pesagem:$indice'
        : chaveProdutoPedido(produto, paraRepetir: paraRepetir);
    grupos.putIfAbsent(chave, () => []).add(produto);
  }

  return grupos.values.map((itens) {
    if (itens.length == 1 ||
        (paraRepetir && produtoVendidoPorPeso(itens.first))) {
      return GrupoItensPedido(produto: itens.first, itensOriginais: itens);
    }

    final produtoAgrupado = Modelowordprodutos.fromMap(itens.first.toMap());
    produtoAgrupado.quantidade = itens.fold<double>(
      0,
      (total, item) => total + (item.quantidade ?? 1),
    );
    return GrupoItensPedido(
      produto: produtoAgrupado,
      itensOriginais: List.unmodifiable(itens),
    );
  }).toList();
}

String chaveProdutoPedido(Modelowordprodutos produto,
    {bool paraRepetir = false}) {
  return jsonEncode(<String, dynamic>{
    'id': produto.id,
    'codigo': produto.codigo,
    'nome': produto.nome,
    'valorVenda': produto.valorVenda,
    'porPeso': produtoVendidoPorPeso(produto),
    if (paraRepetir && produtoVendidoPorPeso(produto))
      'peso': produto.quantidade,
    'tipo': produto.habilTipo,
    'destino': produto.destinoDeImpressao?.toMap(),
    if (!paraRepetir) ...{
      'confirmado': itemPedidoConfirmado(produto),
      'valorPago': produto.valorPago,
    },
    'tamanho': produto.tamanho,
    'observacao': produto.observacao?.trim() ?? '',
    'ingredientes': produto.ingredientes.map((item) => item.toMap()).toList(),
    'opcoes':
        produto.gruposFinaisComCombo?.map((opcao) => opcao.toMap()).toList() ??
            [],
    'desconto': produto.descontoProduto?.toMap(),
  });
}

class PreferenciaAgrupamentoItensPedido {
  static const chave = 'detalhes_pedido_agrupar_itens_iguais';

  Future<bool> carregar() async {
    final preferencias = await SharedPreferences.getInstance();
    return preferencias.getBool(chave) ?? false;
  }

  Future<bool> salvar(bool agrupar) async {
    final preferencias = await SharedPreferences.getInstance();
    return preferencias.setBool(chave, agrupar);
  }
}
