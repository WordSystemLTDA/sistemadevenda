import 'package:app/src/modulos/cardapio/modelos/modelo_produto.dart';
import 'package:app/src/modulos/produto/paginas/widgets/card_opcoes_pacotes.dart';
import 'package:brasil_fields/brasil_fields.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:app/src/essencial/widgets/descricao_etapa.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class CardKit extends StatefulWidget {
  const CardKit({super.key, required this.item});

  final Modelowordprodutos item;

  @override
  State<CardKit> createState() => _CardKitState();
}

class _CardKitState extends State<CardKit> {
  bool _expandido = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final tema = Theme.of(context);
    final cores = tema.colorScheme;
    final descricao = item.descricao.trim();
    final ingredientes = item.ingredientes
        .map((ingrediente) => ingrediente.nome)
        .where((nome) => nome.trim().isNotEmpty)
        .join(', ');
    final grupos = item.opcoesPacotes ?? [];
    final placeholder = ColoredBox(
      color: cores.surfaceContainerHighest,
      child: Center(
          child:
              Icon(Icons.restaurant_outlined, color: cores.onSurfaceVariant)),
    );
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: cores.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(spacing: 10, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox.square(
                dimension: 56,
                child: item.foto.trim().isEmpty ||
                        item.foto.endsWith('sem-foto.png')
                    ? placeholder
                    : CachedNetworkImage(
                        imageUrl: item.foto,
                        fit: BoxFit.cover,
                        memCacheWidth:
                            (56 * MediaQuery.devicePixelRatioOf(context))
                                .ceil(),
                        placeholder: (_, __) => placeholder,
                        errorWidget: (_, __, ___) => placeholder,
                      ),
              ),
            ),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(
                      '${NumberFormat('0.###', 'pt_BR').format(item.quantidade ?? 0)}× ${item.nome}',
                      style: tema.textTheme.titleSmall),
                  Text((double.tryParse(item.valorVenda) ?? 0).obterReal(),
                      style: tema.textTheme.bodySmall),
                ])),
          ]),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              onPressed: () => setState(() => _expandido = !_expandido),
              icon: Icon(_expandido ? Icons.expand_less : Icons.expand_more,
                  size: 20),
              label: Text(_expandido ? 'Ocultar detalhes' : 'Ver detalhes'),
            ),
          ),
          if (_expandido) ...[
            const Divider(),
            if (descricao.isNotEmpty) Text(descricao),
            if (ingredientes.isNotEmpty)
              Text(ingredientes, style: tema.textTheme.bodySmall),
            for (final grupo in grupos)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(grupo.tituloNaVenda,
                          style: tema.textTheme.titleSmall),
                      if (grupo.descricaoEtapa case final descricao?)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: DescricaoEtapa(texto: descricao),
                        ),
                      if (grupo.id == 2)
                        for (final produto in grupo.produtos ?? [])
                          CardKit(item: produto)
                      else
                        for (final opcao in grupo.dados ?? [])
                          CardOpcoesPacotes(
                              opcoesPacote: grupo,
                              kit: true,
                              item: opcao,
                              idProduto: item.id),
                    ]),
              ),
            if (descricao.isEmpty && ingredientes.isEmpty && grupos.isEmpty)
              Text('Sem detalhes cadastrados.',
                  style: tema.textTheme.bodySmall),
          ],
        ]),
      ),
    );
  }
}
