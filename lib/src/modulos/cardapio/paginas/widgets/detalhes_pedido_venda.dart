import 'package:app/src/essencial/servicos/modelos/modelo_config_bigchef.dart';
import 'package:app/src/essencial/utils/dados_impressao_preparo.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_produto.dart';
import 'package:app/src/modulos/cardapio/paginas/pagina_cardapio.dart';
import 'package:app/src/modulos/cardapio/paginas/widgets/card_produto_acompanhar.dart';
import 'package:brasil_fields/brasil_fields.dart';
import 'package:flutter/material.dart';

Modelowordprodutos produtoParaDetalhesPedido(Modelowordprodutos produto) {
  final exibicao =
      Modelowordprodutos.fromMap(DadosImpressaoPreparo.produto(produto));
  final pizza = (produto.opcoesPacotesListaFinal ?? []).any((o) => o.id == 10);
  if (pizza) {
    exibicao.nome = produto.nomeCategoria.isNotEmpty &&
            produto.nomeCategoria != 'Sem Categoria'
        ? produto.nomeCategoria
        : 'Pizza';
  }
  return exibicao;
}

class DetalhesPedidoVenda extends StatelessWidget {
  final TipoCardapio tipo;
  final String numero, cliente, telefone, modalidade, endereco, observacao;
  final List<Modelowordprodutos> produtos;
  final double total, recebido, entrega, desconto, acrescimo;
  final Widget? pagamentos;
  final ModeloConfigBigchef? configuracao;
  final VoidCallback? editarPedido;
  final ValueChanged<Modelowordprodutos>? editarProduto;

  const DetalhesPedidoVenda({
    super.key,
    required this.tipo,
    required this.numero,
    required this.cliente,
    required this.produtos,
    required this.total,
    required this.recebido,
    this.telefone = '',
    this.modalidade = '',
    this.endereco = '',
    this.observacao = '',
    this.entrega = 0,
    this.desconto = 0,
    this.acrescimo = 0,
    this.pagamentos,
    this.configuracao,
    this.editarPedido,
    this.editarProduto,
  });

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cs = tema.colorScheme;
    final quantidade = produtos.fold(0.0, (n, p) => n + (p.quantidade ?? 1));
    final quantidadeTexto = quantidade == quantidade.roundToDouble()
        ? quantidade.toInt().toString()
        : quantidade.toString();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Color.alphaBlend(
              cs.primaryContainer.withValues(alpha: .55), cs.surface),
          border: Border.all(color: cs.outlineVariant),
          borderRadius: BorderRadius.circular(16),
        ),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              spacing: 12,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: cs.primaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(9),
                    child: Icon(
                        tipo == TipoCardapio.delivery
                            ? Icons.delivery_dining
                            : Icons.point_of_sale,
                        color: cs.onPrimaryContainer,
                        size: 22),
                  ),
                ),
                Expanded(
                    child: Text('${tipo.nome} #$numero',
                        style: tema.textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w700))),
                if (editarPedido != null)
                  IconButton(
                      tooltip: 'Editar pedido',
                      onPressed: editarPedido,
                      icon: const Icon(Icons.edit_outlined)),
              ]),
          if (cliente.isNotEmpty ||
              telefone.isNotEmpty ||
              modalidade.isNotEmpty ||
              endereco.isNotEmpty)
            const Divider(height: 22),
          if (cliente.isNotEmpty || telefone.isNotEmpty)
            _informacao(tema, Icons.person_outline,
                [cliente, telefone].where((valor) => valor.isNotEmpty)),
          if (modalidade.isNotEmpty || endereco.isNotEmpty)
            _informacao(tema, Icons.place_outlined,
                [modalidade, endereco].where((valor) => valor.isNotEmpty)),
        ]),
      ),
      const SizedBox(height: 14),
      LayoutBuilder(builder: (context, limites) {
        final itens = _resumo(
            context, 'Itens', quantidadeTexto, Icons.shopping_bag_outlined);
        final valores = _resumo(context, 'Total do pedido', total.obterReal(),
            Icons.payments_outlined);
        if (limites.maxWidth < MediaQuery.textScalerOf(context).scale(220)) {
          return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [itens, valores]);
        }
        return Row(spacing: 8, children: [
          Expanded(child: itens),
          Expanded(flex: 2, child: valores)
        ]);
      }),
      if (observacao.isNotEmpty)
        Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text('Observação: $observacao')),
      const SizedBox(height: 10),
      Card(
          elevation: 0,
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: cs.outlineVariant)),
          child: ExpansionTile(
            tilePadding: const EdgeInsets.symmetric(horizontal: 12),
            childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            shape: const Border(),
            collapsedShape: const Border(),
            leading: Icon(Icons.payments_outlined, size: 20, color: cs.primary),
            title: Text('Valores e pagamentos',
                style: tema.textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w600)),
            subtitle: (total - recebido).abs() > .009
                ? Text(
                    '${recebido > total ? 'A devolver' : 'A receber'}: ${(total - recebido).abs().obterReal()}')
                : null,
            children: [
              _valor(
                  'Produtos',
                  produtos.fold(
                      0.0,
                      (n, p) =>
                          n +
                          (double.tryParse(p.valorVenda) ?? 0) *
                              (p.quantidade ?? 1))),
              if (entrega != 0) _valor('Taxa de entrega', entrega),
              if (acrescimo != 0) _valor('Acréscimo', acrescimo),
              if (desconto != 0) _valor('Desconto', -desconto),
              _valor('Total', total),
              _valor('Recebido', recebido),
              _valor(recebido > total + .009 ? 'A devolver' : 'A receber',
                  (total - recebido).abs()),
              if (pagamentos != null) pagamentos!,
            ],
          )),
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Row(children: [
          Icon(Icons.list_alt_rounded, size: 20),
          SizedBox(width: 8),
          Expanded(
              child: Text('ITENS DO PEDIDO',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)))
        ]),
      ),
      if (produtos.isEmpty)
        const Padding(
            padding: EdgeInsets.all(24),
            child: Text('Nenhum produto adicionado')),
      for (final produto in produtos)
        CardProdutoAcompanhar(
          key: ValueKey(
              'item-pedido-${produto.iditensvenda ?? produto.hashprodutos ?? produto.id}'),
          item: produtoParaDetalhesPedido(produto),
          cabecalhoAdaptavel: true,
          configuracao: configuracao,
          dados: null,
          idComanda: '0',
          idComandaPedido: '0',
          idMesa: '0',
          value: null,
          setarQuantidade: (_) {},
          tipo: tipo,
          podeEditar: editarProduto != null,
          onEditar:
              editarProduto == null ? null : () => editarProduto!(produto),
        ),
    ]);
  }

  Widget _informacao(ThemeData tema, IconData icone, Iterable<String> linhas) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              Icon(icone, size: 19, color: tema.colorScheme.primary),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                    for (final (indice, linha) in linhas.indexed)
                      Text(linha,
                          style: indice == 0
                              ? tema.textTheme.bodyMedium
                                  ?.copyWith(fontWeight: FontWeight.w600)
                              : tema.textTheme.bodySmall?.copyWith(
                                  color: tema.colorScheme.onSurfaceVariant)),
                  ])),
            ]),
      );

  Widget _resumo(
      BuildContext context, String titulo, String valor, IconData icone) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
          color: cs.surfaceContainerLow,
          border: Border.all(color: cs.outlineVariant),
          borderRadius: BorderRadius.circular(12)),
      child: Row(children: [
        Icon(icone, size: 22),
        const SizedBox(width: 10),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(titulo, style: Theme.of(context).textTheme.labelMedium),
          Text(valor,
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700)),
        ]))
      ]),
    );
  }

  Widget _valor(String nome, double valor) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
          children: [Expanded(child: Text(nome)), Text(valor.obterReal())]));
}

class RodapeTotalPedidoVenda extends StatelessWidget {
  final double total;
  const RodapeTotalPedidoVenda({super.key, required this.total});
  @override
  Widget build(BuildContext context) => Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        border: Border(
            top: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(children: [
        Icon(Icons.receipt_long_outlined,
            color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 10),
        Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
              const Text('Total do pedido'),
              Text(total.obterReal(),
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      color: Theme.of(context).colorScheme.primary,
                      fontWeight: FontWeight.w700)),
            ])),
      ]));
}
