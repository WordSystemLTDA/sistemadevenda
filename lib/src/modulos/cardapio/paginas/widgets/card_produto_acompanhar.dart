import 'dart:async';

import 'package:app/src/essencial/config_sistema.dart';
import 'package:app/src/essencial/widgets/foto_produto.dart';
import 'package:app/src/essencial/widgets/visual_atendimento.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_dados_cardapio.dart';
import 'package:app/src/essencial/servicos/modelos/modelo_config_bigchef.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_produto.dart';
import 'package:app/src/modulos/cardapio/paginas/pagina_cardapio.dart';
import 'package:app/src/modulos/cardapio/paginas/widgets/card_pedido_kit.dart';
import 'package:app/src/modulos/cardapio/uteis/nome_exibicao_produto.dart';
import 'package:app/src/modulos/cardapio/uteis/produto_vendido_por_peso.dart';
import 'package:app/src/modulos/finalizar_pagamento/uteis/calculo_finalizacao_atendimento.dart';
import 'package:brasil_fields/brasil_fields.dart';
import 'package:flutter/material.dart';

class CardProdutoAcompanhar extends StatefulWidget {
  final Modelowordprodutos item;
  final Modeloworddadoscardapio? dados;
  final String idComanda;
  final String idComandaPedido;
  final String idMesa;
  final dynamic value;
  final TipoCardapio tipo;
  final Function(bool increase) setarQuantidade;
  final bool podeEditar;
  final VoidCallback? onEditar;
  final bool podeExcluir;
  final VoidCallback? onExcluir;
  final bool cabecalhoAdaptavel;
  final int lancamentos;
  final bool aguardandoEnvio;
  final bool ocupado;
  final ModeloConfigBigchef? configuracao;
  final Widget? rodape;
  final bool destacado;
  final Color? corDestaque;
  final Color? corBordaDestaque;

  const CardProdutoAcompanhar({
    super.key,
    required this.item,
    required this.dados,
    required this.idComanda,
    required this.idComandaPedido,
    required this.idMesa,
    required this.value,
    required this.setarQuantidade,
    required this.tipo,
    this.podeEditar = false,
    this.onEditar,
    this.podeExcluir = false,
    this.onExcluir,
    this.cabecalhoAdaptavel = false,
    this.lancamentos = 1,
    this.aguardandoEnvio = false,
    this.ocupado = false,
    this.configuracao,
    this.rodape,
    this.destacado = false,
    this.corDestaque,
    this.corBordaDestaque,
  });

  @override
  State<CardProdutoAcompanhar> createState() => _CardProdutoAcompanharState();
}

class _CardProdutoAcompanharState extends State<CardProdutoAcompanhar>
    with TickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _animation;
  late final Tween<double> _sizeTween;
  bool _isExpanded = false;

  Timer? _tickerTempoLancado;
  final tempoLancadoController = StreamController<String>();

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 150),
    );
    _animation = CurvedAnimation(
      parent: _controller,
      curve: Curves.fastOutSlowIn,
    );
    _sizeTween = Tween(begin: 0, end: 1);
    if (widget.lancamentos == 1 && !widget.aguardandoEnvio) {
      _updateTimer();
      _tickerTempoLancado =
          Timer.periodic(const Duration(seconds: 1), (_) => _updateTimer());
    }
  }

  void _updateTimer() {
    if (tempoLancadoController.isClosed) return;
    final textoData = widget.item.dataLancado?.trim();
    if (textoData == null || textoData.isEmpty) {
      tempoLancadoController.add('agora');
      return;
    }
    final dataLancado = DateTime.tryParse(textoData);
    if (dataLancado == null) {
      tempoLancadoController.add('agora');
      return;
    }
    final duration = DateTime.now().difference(dataLancado);
    final newDuration = ConfigSistema.formatarHora(duration);

    tempoLancadoController.add(newDuration);
  }

  void _expandOnChanged() {
    setState(() {
      _isExpanded = !_isExpanded;
    });
    _isExpanded ? _controller.forward() : _controller.reverse();
  }

  @override
  void dispose() {
    if (_tickerTempoLancado != null) {
      _tickerTempoLancado!.cancel();
    }
    if (!tempoLancadoController.isClosed) {
      tempoLancadoController.close();
    }
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final total = numeroMonetario(item.valorVenda) * (item.quantidade ?? 1);
    final grupos = OpcoesConferidas.paraPedido(
        item.gruposFinaisComCombo, widget.configuracao);
    final cs = Theme.of(context).colorScheme;
    final mostrarAcoes = (widget.podeEditar && widget.onEditar != null) ||
        (widget.podeExcluir && widget.onExcluir != null);

    return Card(
      color: widget.corDestaque ??
          (widget.destacado
              ? cs.primaryContainer
              : widget.cabecalhoAdaptavel
                  ? null
                  : VisualAtendimento.superficie(context)),
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: widget.corBordaDestaque ??
              (widget.destacado ? cs.primary : cs.outlineVariant),
          width: widget.cabecalhoAdaptavel ? 1 : 0.65,
        ),
      ),
      margin: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.cabecalhoAdaptavel)
            _cabecalhoDetalhado(context, total, grupos.isNotEmpty)
          else
            _cabecalhoPedido(context, total, grupos.isNotEmpty),
          if (widget.rodape != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
              child: widget.rodape!,
            ),
          if (grupos.isNotEmpty)
            SizeTransition(
              sizeFactor: _sizeTween.animate(_animation),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                child: OpcoesConferidas(
                  grupos: grupos,
                  retirarAcompanhamentos:
                      widget.configuracao?.imprimirAcompanhamentosRetirados ==
                          true,
                  titulosEtapas: widget.configuracao?.titulosEtapasVenda,
                  descricoesEtapas: widget.configuracao?.descricoesEtapasVenda,
                ),
              ),
            ),
          if (mostrarAcoes) _acoes(context),
        ],
      ),
    );
  }

  Widget _cabecalhoPedido(BuildContext context, double total, bool temOpcoes) {
    final item = widget.item;
    final cs = Theme.of(context).colorScheme;
    final tema = Theme.of(context).textTheme;
    final compacto = MediaQuery.sizeOf(context).width < 360 ||
        MediaQuery.textScalerOf(context).scale(14) > 18;
    final nome = nomeExibicaoProduto(item);
    final quantidade = item.quantidade ?? 1;
    final qtd = produtoVendidoPorPeso(item)
        ? formatarQuantidadeEmGramas(item)
        : '${quantidade == quantidade.roundToDouble() ? quantidade.toInt() : quantidade}×';
    final observacao = item.observacao?.trim() ?? '';
    final detalhe = tema.bodySmall?.copyWith(color: cs.onSurfaceVariant);
    final tamanho = item.tamanho.trim();
    return InkWell(
      onTap: temOpcoes ? _expandOnChanged : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                FotoProduto(
                  foto: item.foto,
                  lado: compacto ? 60 : 80,
                  icone: Icons.fastfood_rounded,
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Text(nome,
                          maxLines: nome.contains('\n') && !compacto
                              ? '\n'.allMatches(nome).length + 1
                              : null,
                          overflow: nome.contains('\n') && !compacto
                              ? TextOverflow.ellipsis
                              : TextOverflow.visible,
                          style: tema.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700, height: 1.25)),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: cs.primary.withValues(alpha: 0.09),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(qtd,
                                style: tema.labelMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: cs.primary)),
                          ),
                          if (item.codigo.isNotEmpty && item.codigo != '0')
                            Text('Código: ${item.codigo}', style: detalhe),
                          if (tamanho.isNotEmpty && tamanho != '0')
                            Text(tamanho, style: detalhe),
                        ],
                      ),
                      Text(total.obterReal(),
                          style: tema.titleMedium?.copyWith(
                              color: VisualAtendimento.verde(context),
                              fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
                if (temOpcoes)
                  IconButton(
                    tooltip: _isExpanded ? 'Ocultar detalhes' : 'Ver detalhes',
                    onPressed: _expandOnChanged,
                    style: IconButton.styleFrom(
                      foregroundColor: cs.primary,
                      backgroundColor: cs.primary.withValues(alpha: 0.08),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: AnimatedRotation(
                      turns: _isExpanded ? .5 : 0,
                      duration: const Duration(milliseconds: 150),
                      child: const Icon(Icons.expand_more_rounded),
                    ),
                  ),
              ],
            ),
            if (observacao.isNotEmpty)
              Text('Observação: $observacao', style: tema.bodyMedium),
            Row(
              spacing: 6,
              children: [
                Icon(
                    widget.aguardandoEnvio
                        ? Icons.cloud_upload_outlined
                        : widget.lancamentos > 1
                            ? Icons.layers_outlined
                            : Icons.schedule_rounded,
                    size: 16,
                    color: cs.onSurfaceVariant),
                Expanded(
                  child: widget.aguardandoEnvio
                      ? Text('Aguardando sincronização', style: detalhe)
                      : widget.lancamentos > 1
                          ? Text('${widget.lancamentos} lançamentos agrupados',
                              style: detalhe)
                          : StreamBuilder<String>(
                              stream: tempoLancadoController.stream,
                              initialData: 'agora',
                              builder: (_, snapshot) => Text(
                                snapshot.data == 'agora'
                                    ? 'Lançado agora'
                                    : 'Lançado há ${snapshot.data}',
                                style: detalhe,
                              ),
                            ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _acoes(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final botoes = <Widget>[
      if (widget.podeExcluir && widget.onExcluir != null)
        TextButton.icon(
          key: ValueKey('excluir_item_${widget.item.iditensvenda}'),
          onPressed: widget.ocupado ? null : widget.onExcluir,
          icon: const Icon(Icons.delete_outline_rounded, size: 19),
          label: const Text('Excluir Item'),
          style: TextButton.styleFrom(
            minimumSize: const Size(0, 44),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            foregroundColor: cs.error,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
      if (widget.podeEditar && widget.onEditar != null)
        FilledButton.tonalIcon(
          key: ValueKey('editar_item_${widget.item.iditensvenda}'),
          onPressed: widget.ocupado ? null : widget.onEditar,
          icon: const Icon(Icons.edit_outlined, size: 18),
          label: const Text('Editar Produto'),
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 44),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            foregroundColor: cs.onPrimaryContainer,
            backgroundColor: cs.primaryContainer,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Divider(height: 1, color: cs.outlineVariant.withValues(alpha: .65)),
          const SizedBox(height: 8),
          LayoutBuilder(builder: (context, constraints) {
            if (botoes.length == 1) return botoes.single;
            if (constraints.maxWidth <
                MediaQuery.textScalerOf(context).scale(275)) {
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 4,
                  children: botoes);
            }
            return Row(spacing: 8, children: [
              for (final botao in botoes) Expanded(child: botao),
            ]);
          }),
        ],
      ),
    );
  }

  Widget _cabecalhoDetalhado(
      BuildContext context, double total, bool temOpcoes) {
    final item = widget.item;
    final tema = Theme.of(context);
    final cores = tema.colorScheme;
    final nomeExibicao = item.brindePromocional
        ? item.nome.substring(Modelowordprodutos.prefixoBrinde.length)
        : nomeExibicaoProduto(item);
    final quantidade = item.quantidade ?? 1;
    final textoQuantidade = produtoVendidoPorPeso(item)
        ? formatarQuantidadeEmGramas(item)
        : quantidade == quantidade.roundToDouble()
            ? quantidade.toInt().toString()
            : quantidade.toString();
    return InkWell(
      onTap: temOpcoes ? _expandOnChanged : null,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          LayoutBuilder(builder: (context, limites) {
            final nome = Text(nomeExibicao,
                style: tema.textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700));
            final preco = Text(total.obterReal(),
                style: tema.textTheme.titleMedium?.copyWith(
                    color: cores.primary, fontWeight: FontWeight.w700));
            if (limites.maxWidth <
                MediaQuery.textScalerOf(context).scale(215)) {
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [nome, preco]);
            }
            return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 12,
                children: [Expanded(child: nome), preco]);
          }),
          const SizedBox(height: 6),
          Wrap(spacing: 12, runSpacing: 4, children: [
            if (item.brindePromocional)
              Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.card_giftcard_outlined,
                    size: 16, color: cores.primary),
                const SizedBox(width: 4),
                Text('Brinde',
                    style: tema.textTheme.labelMedium?.copyWith(
                        color: cores.primary, fontWeight: FontWeight.w700)),
              ]),
            if (item.codigo.trim().isNotEmpty && item.codigo != '0')
              Text('Código: ${item.codigo}',
                  style: tema.textTheme.bodySmall
                      ?.copyWith(color: cores.onSurfaceVariant)),
            Text('Quantidade: $textoQuantidade',
                style: tema.textTheme.bodySmall
                    ?.copyWith(color: cores.onSurfaceVariant)),
          ]),
          Row(children: [
            Expanded(
                child: StreamBuilder<String>(
                    stream: tempoLancadoController.stream,
                    initialData: 'agora',
                    builder: (_, snapshot) => Text(
                        snapshot.data == 'agora'
                            ? 'Lançado agora'
                            : 'Lançado há ${snapshot.data}',
                        style: tema.textTheme.bodySmall
                            ?.copyWith(color: cores.onSurfaceVariant)))),
            if (temOpcoes)
              IconButton(
                  tooltip: _isExpanded ? 'Ocultar detalhes' : 'Ver detalhes',
                  onPressed: _expandOnChanged,
                  icon: Icon(
                      _isExpanded ? Icons.expand_less : Icons.expand_more)),
          ]),
          if ((item.observacao?.trim().isNotEmpty ?? false) &&
              !(item.brindePromocional && item.observacao == item.nome))
            Text('Observação: ${item.observacao}'),
        ]),
      ),
    );
  }
}
