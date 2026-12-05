import 'package:app/src/essencial/utils/url_imagem.dart';
import 'package:app/src/essencial/widgets/descricao_etapa.dart';
import 'package:app/src/essencial/widgets/visual_atendimento.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_produto.dart';
import 'package:app/src/modulos/produto/paginas/widgets/card_opcoes_pacotes.dart';
import 'package:brasil_fields/brasil_fields.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class CardKit extends StatefulWidget {
  const CardKit({
    super.key,
    required this.item,
    this.escolhas,
    this.tipo = 'combo',
    this.valor,
    this.pendente = false,
    this.conferido = false,
    this.baseHostImagens,
    this.aoPersonalizar,
  });

  final Modelowordprodutos item;
  final Modelowordprodutos? escolhas;
  final String tipo;
  final double? valor;
  final bool pendente;
  final bool conferido;
  final String? baseHostImagens;
  final VoidCallback? aoPersonalizar;

  @override
  State<CardKit> createState() => _CardKitState();
}

class _CardKitState extends State<CardKit> {
  bool _expandido = false;

  @override
  Widget build(BuildContext context) {
    final cores = Theme.of(context).colorScheme;
    return Card(
      color: cores.surfaceContainerLowest,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: cores.outlineVariant.withValues(alpha: 0.65)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _cabecalho(context),
            _resumoEAcoes(context),
            if (_expandido) ...[
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 10),
                child: Divider(height: 1),
              ),
              _detalhes(context),
            ],
          ],
        ),
      ),
    );
  }

  Widget _resumoEAcoes(BuildContext context) {
    final escolhas = widget.escolhas;
    final resumo = escolhas == null
        ? const SizedBox.shrink()
        : ItensFixosComposicao(escolhas: escolhas, tipo: widget.tipo);
    final personalizar = widget.aoPersonalizar;
    if (personalizar == null) return resumo;

    final cores = Theme.of(context).colorScheme;
    final botao = Padding(
      padding: const EdgeInsets.only(top: 6),
      child: FilledButton.tonalIcon(
        onPressed: personalizar,
        icon: const Icon(Icons.tune_rounded, size: 18),
        label: const Text('Personalizar'),
        style: FilledButton.styleFrom(
          backgroundColor: cores.primaryContainer,
          foregroundColor: cores.onPrimaryContainer,
          minimumSize: const Size(0, 42),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
    );
    return LayoutBuilder(builder: (context, limites) {
      if (limites.maxWidth >= 300 &&
          MediaQuery.textScalerOf(context).scale(14) <= 18) {
        return Row(
          spacing: 10,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(child: resumo),
            botao,
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          SizedBox(width: double.infinity, child: resumo),
          botao,
        ],
      );
    });
  }

  Widget _cabecalho(BuildContext context) {
    final item = widget.item;
    final baseHost = widget.baseHostImagens;
    final foto = baseHost == null
        ? item.foto
        : UrlImagem.montarUrlImagem(foto: item.foto, baseHost: baseHost);
    final tema = Theme.of(context);
    final cores = tema.colorScheme;
    const tamanhoFoto = 50.0;
    final placeholder = ColoredBox(
      color: cores.secondaryContainer,
      child: Center(
        child: Icon(
          Icons.restaurant_menu_rounded,
          color: cores.onSecondaryContainer,
        ),
      ),
    );

    return Semantics(
      button: true,
      expanded: _expandido,
      child: Tooltip(
        message: _expandido ? 'Ocultar detalhes' : 'Ver detalhes',
        child: InkWell(
          onTap: () => setState(() => _expandido = !_expandido),
          borderRadius: BorderRadius.circular(8),
          child: Row(
            spacing: 10,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox.square(
                  dimension: tamanhoFoto,
                  child: foto.trim().isEmpty || foto.endsWith('sem-foto.png')
                      ? placeholder
                      : CachedNetworkImage(
                          imageUrl: foto,
                          fit: BoxFit.cover,
                          memCacheWidth: (tamanhoFoto *
                                  MediaQuery.devicePixelRatioOf(context))
                              .ceil(),
                          placeholder: (_, __) => placeholder,
                          errorWidget: (_, __, ___) => placeholder,
                        ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 3,
                  children: [
                    Text(
                      '${NumberFormat('0.###', 'pt_BR').format(item.quantidade ?? 0)}× ${item.nome}',
                      style: tema.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      (widget.valor ?? double.tryParse(item.valorVenda) ?? 0)
                          .obterReal(),
                      style: tema.textTheme.labelLarge?.copyWith(
                        color: VisualAtendimento.verde(context),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (widget.pendente)
                      StatusAtendimento(
                        texto: 'Escolha obrigatória',
                        icone: Icons.info_outline_rounded,
                        cor: cores.tertiary,
                      )
                    else if (widget.conferido)
                      StatusAtendimento(
                        texto: 'Conferido',
                        icone: Icons.check_rounded,
                        cor: cores.primary,
                      ),
                    if (item.erroPersonalizacaoCombo case final erro?)
                      Text(
                        erro,
                        style: tema.textTheme.bodySmall
                            ?.copyWith(color: cores.error),
                      ),
                  ],
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: cores.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: Icon(
                    _expandido ? Icons.expand_less : Icons.expand_more,
                    size: 20,
                    color: cores.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _detalhes(BuildContext context) {
    final item = widget.item;
    final escolhas = widget.escolhas;
    final tema = Theme.of(context);
    final grupos = escolhas == null
        ? item.opcoesPacotes ?? []
        : (escolhas.opcoesPacotes ?? []).where(
            (grupo) => grupo.dados?.isNotEmpty == true,
          );
    final descricao = item.descricao.trim();
    final ingredientes = item.ingredientes
        .map((ingrediente) => ingrediente.nome.trim())
        .where((nome) => nome.isNotEmpty)
        .join(', ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        if (descricao.isNotEmpty)
          Text(descricao, style: tema.textTheme.bodyMedium),
        if (ingredientes.isNotEmpty)
          Text(ingredientes, style: tema.textTheme.bodySmall),
        for (final grupo in grupos)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 4,
            children: [
              Text(grupo.tituloNaVenda, style: tema.textTheme.titleSmall),
              if (escolhas != null)
                Text(
                  grupo.dados!.map((dado) => dado.nome).join(', '),
                  style: tema.textTheme.bodySmall,
                )
              else ...[
                if (grupo.descricaoEtapa case final texto?)
                  DescricaoEtapa(texto: texto),
                if (grupo.id == 2)
                  for (final produto in grupo.produtos ?? [])
                    CardKit(
                      item: produto,
                      baseHostImagens: widget.baseHostImagens,
                    )
                else
                  for (final opcao in grupo.dados ?? [])
                    CardOpcoesPacotes(
                      opcoesPacote: grupo,
                      kit: true,
                      item: opcao,
                      idProduto: item.id,
                    ),
              ],
            ],
          ),
        if (descricao.isEmpty && ingredientes.isEmpty && grupos.isEmpty)
          Text('Sem detalhes cadastrados.', style: tema.textTheme.bodySmall),
      ],
    );
  }
}

class ItensFixosComposicao extends StatelessWidget {
  const ItensFixosComposicao({
    super.key,
    required this.escolhas,
    required this.tipo,
  });

  final Modelowordprodutos escolhas;
  final String tipo;

  @override
  Widget build(BuildContext context) {
    final nomes = (escolhas.opcoesPacotes ?? [])
        .where((grupo) => grupo.fixoNoCombo)
        .expand((grupo) => grupo.dados ?? [])
        .map((dado) => dado.nome.trim())
        .where((nome) => nome.isNotEmpty)
        .toList();
    if (nomes.isEmpty) return const SizedBox.shrink();

    final tema = Theme.of(context);
    final cores = tema.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          Text(
            'Definido no $tipo',
            style: tema.textTheme.labelMedium?.copyWith(
              color: cores.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final nome in nomes)
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: cores.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    child: Text(
                      nome,
                      style: tema.textTheme.bodySmall
                          ?.copyWith(color: cores.onSurface),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
