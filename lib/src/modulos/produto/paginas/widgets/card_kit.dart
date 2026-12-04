import 'package:app/src/essencial/utils/url_imagem.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_produto.dart';
import 'package:app/src/modulos/produto/paginas/widgets/card_opcoes_pacotes.dart';
import 'package:brasil_fields/brasil_fields.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:app/src/essencial/widgets/descricao_etapa.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class CardKit extends StatefulWidget {
  const CardKit(
      {super.key,
      required this.item,
      this.escolhas,
      this.tipo,
      this.valor,
      this.pendente = false,
      this.baseHostImagens,
      this.aoPersonalizar});

  final Modelowordprodutos item;
  final Modelowordprodutos? escolhas;
  final String? tipo;
  final double? valor;
  final bool pendente;
  final String? baseHostImagens;
  final VoidCallback? aoPersonalizar;

  @override
  State<CardKit> createState() => _CardKitState();
}

class _CardKitState extends State<CardKit> {
  bool _expandido = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final baseHost = widget.baseHostImagens;
    final foto = baseHost == null
        ? item.foto
        : UrlImagem.montarUrlImagem(foto: item.foto, baseHost: baseHost);
    final tema = Theme.of(context);
    final cores = tema.colorScheme;
    final descricao = item.descricao.trim();
    final ingredientes = item.ingredientes
        .map((ingrediente) => ingrediente.nome)
        .where((nome) => nome.trim().isNotEmpty)
        .join(', ');
    final grupos = item.opcoesPacotes ?? [];
    final gruposEscolhidos = widget.escolhas?.opcoesPacotes ?? [];
    final fixos = gruposEscolhidos
        .where((grupo) => grupo.fixoNoCombo)
        .expand((grupo) => grupo.dados ?? [])
        .map((dado) => dado.nome)
        .join(', ');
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
                child: foto.trim().isEmpty || foto.endsWith('sem-foto.png')
                    ? placeholder
                    : CachedNetworkImage(
                        imageUrl: foto,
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
                  Text(
                      (widget.valor ?? double.tryParse(item.valorVenda) ?? 0)
                          .obterReal(),
                      style: tema.textTheme.bodySmall),
                  if (widget.pendente)
                    Text('Escolha obrigatória',
                        style: tema.textTheme.labelMedium
                            ?.copyWith(color: cores.primary)),
                  if (item.erroPersonalizacaoCombo case final erro?)
                    Text(erro,
                        style: tema.textTheme.bodySmall
                            ?.copyWith(color: cores.error)),
                ])),
          ]),
          if (fixos.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('Definido no ${widget.tipo} · $fixos',
                  style:
                      tema.textTheme.bodySmall?.copyWith(color: cores.primary)),
            ),
          Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton.icon(
                  onPressed: () => setState(() => _expandido = !_expandido),
                  icon: Icon(_expandido ? Icons.expand_less : Icons.expand_more,
                      size: 20),
                  label: Text(_expandido ? 'Ocultar detalhes' : 'Ver detalhes'),
                ),
                if (widget.aoPersonalizar case final personalizar?)
                  OutlinedButton(
                      onPressed: personalizar,
                      child: const Text('Personalizar')),
              ]),
          if (_expandido) ...[
            const Divider(),
            if (descricao.isNotEmpty) Text(descricao),
            if (ingredientes.isNotEmpty)
              Text(ingredientes, style: tema.textTheme.bodySmall),
            if (widget.escolhas != null)
              for (final grupo
                  in gruposEscolhidos.where((g) => g.dados?.isNotEmpty == true))
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                      '${grupo.tituloNaVenda} · ${grupo.dados!.map((dado) => dado.nome).join(', ')}',
                      style: tema.textTheme.bodySmall),
                )
            else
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
            if (descricao.isEmpty &&
                ingredientes.isEmpty &&
                (widget.escolhas == null
                    ? grupos.isEmpty
                    : !gruposEscolhidos
                        .any((grupo) => grupo.dados?.isNotEmpty == true)))
              Text('Sem detalhes cadastrados.',
                  style: tema.textTheme.bodySmall),
          ],
        ]),
      ),
    );
  }
}
