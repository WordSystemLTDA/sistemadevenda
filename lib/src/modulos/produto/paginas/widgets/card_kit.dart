import 'package:app/src/essencial/widgets/descricao_etapa.dart';
import 'package:app/src/essencial/widgets/visual_atendimento.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_opcoes_pacotes.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_produto.dart';
import 'package:app/src/modulos/produto/paginas/widgets/card_opcoes_pacotes.dart';
import 'package:app/src/modulos/produto/paginas/widgets/foto_componente.dart';
import 'package:brasil_fields/brasil_fields.dart';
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

  void _alternarDetalhes() => setState(() => _expandido = !_expandido);

  @override
  Widget build(BuildContext context) {
    final cores = Theme.of(context).colorScheme;
    final item = widget.item;
    final escolhas = widget.escolhas;
    final descricao = item.descricao.trim();
    final ingredientes = item.ingredientes
        .map((ingrediente) => ingrediente.nome.trim())
        .where((nome) => nome.isNotEmpty)
        .join(', ');
    final grupos = escolhas == null
        ? item.opcoesPacotes ?? const <ModeloOpcoesPacotes>[]
        : (escolhas.opcoesPacotes ?? const <ModeloOpcoesPacotes>[])
            .where((grupo) => grupo.dados?.isNotEmpty == true)
            .toList();
    // No cadastro antigo, as opções são editadas dentro dos detalhes.
    final temDetalhes = escolhas == null ||
        descricao.isNotEmpty ||
        ingredientes.isNotEmpty ||
        grupos.isNotEmpty;
    final aberto = temDetalhes && _expandido;
    final fixo = grupos.where((grupo) => grupo.fixoNoCombo).singleOrNull;
    final tamanho =
        escolhas != null && !aberto && (fixo?.id == 4 || fixo?.id == 9)
            ? fixo?.dados?.singleOrNull?.nome.trim()
            : null;
    final personalizar = widget.aoPersonalizar;
    final rotulo = aberto ? 'Ocultar detalhes' : 'Ver detalhes';
    final cabecalho = _cabecalho(context, tamanho);

    return Card(
      color: VisualAtendimento.superficie(context),
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: aberto
              ? cores.primary.withValues(alpha: 0.55)
              : cores.outlineVariant.withValues(alpha: 0.65),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (temDetalhes)
              Semantics(
                button: true,
                expanded: aberto,
                child: Tooltip(
                  message: rotulo,
                  child: InkWell(
                    onTap: _alternarDetalhes,
                    borderRadius: BorderRadius.circular(14),
                    child: cabecalho,
                  ),
                ),
              )
            else
              cabecalho,
            if (temDetalhes || personalizar != null) ...[
              const SizedBox(height: 8),
              Wrap(
                alignment: temDetalhes
                    ? WrapAlignment.spaceBetween
                    : WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 4,
                children: [
                  if (temDetalhes)
                    TextButton.icon(
                      onPressed: _alternarDetalhes,
                      icon: Icon(aberto
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded),
                      label: Text(aberto ? 'Ocultar' : 'Detalhes'),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        foregroundColor: cores.primary,
                      ),
                    ),
                  if (personalizar != null)
                    FilledButton.tonalIcon(
                      onPressed: personalizar,
                      icon: const Icon(Icons.tune_rounded, size: 18),
                      label: const Text('Personalizar'),
                      style: FilledButton.styleFrom(
                        backgroundColor: cores.primaryContainer,
                        foregroundColor: cores.onPrimaryContainer,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 8),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                ],
              ),
            ],
            if (!aberto && tamanho == null && escolhas != null)
              ItensFixosComposicao(escolhas: escolhas, tipo: widget.tipo),
            if (aberto) ...[
              const Divider(height: 20),
              if (descricao.isNotEmpty)
                Text(descricao,
                    style:
                        TextStyle(color: cores.onSurfaceVariant, height: 1.4)),
              if (ingredientes.isNotEmpty) ...[
                if (descricao.isNotEmpty) const SizedBox(height: 6),
                Text(ingredientes,
                    style: TextStyle(color: cores.onSurfaceVariant)),
              ],
              for (final grupo in grupos)
                if (escolhas != null)
                  _GrupoSelecionado(grupo: grupo)
                else
                  _opcoesDoKit(context, grupo),
              if (descricao.isEmpty && ingredientes.isEmpty && grupos.isEmpty)
                Text('Sem detalhes cadastrados.',
                    style: Theme.of(context).textTheme.bodySmall),
            ],
          ],
        ),
      ),
    );
  }

  Widget _cabecalho(BuildContext context, String? tamanho) {
    final tema = Theme.of(context);
    final cores = tema.colorScheme;
    final item = widget.item;
    final quantidade =
        NumberFormat('0.###', 'pt_BR').format(item.quantidade ?? 1);
    return Row(
      spacing: 12,
      children: [
        FotoComponente(
            foto: item.foto, baseHostImagens: widget.baseHostImagens),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              Text.rich(
                TextSpan(children: [
                  TextSpan(
                      text: '$quantidade× ',
                      style: TextStyle(color: cores.primary)),
                  TextSpan(text: item.nome),
                ]),
                style: tema.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  height: 1.25,
                ),
              ),
              Wrap(
                spacing: 10,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                      (widget.valor ?? double.tryParse(item.valorVenda) ?? 0)
                          .obterReal(),
                      style: tema.textTheme.titleMedium?.copyWith(
                          color: VisualAtendimento.verde(context),
                          fontWeight: FontWeight.w700)),
                  if (tamanho != null && tamanho.isNotEmpty)
                    _OpcaoComponente(nome: tamanho),
                ],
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
                  cor: VisualAtendimento.verde(context),
                ),
              if (item.erroPersonalizacaoCombo case final erro?)
                Text(erro,
                    style:
                        tema.textTheme.bodySmall?.copyWith(color: cores.error)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _opcoesDoKit(BuildContext context, ModeloOpcoesPacotes grupo) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        Text(grupo.tituloNaVenda,
            style: Theme.of(context).textTheme.titleSmall),
        if (grupo.descricaoEtapa case final texto?)
          DescricaoEtapa(texto: texto),
        if (grupo.id == 2)
          for (final produto in grupo.produtos ?? [])
            CardKit(item: produto, baseHostImagens: widget.baseHostImagens)
        else
          for (final opcao in grupo.dados ?? [])
            CardOpcoesPacotes(
              opcoesPacote: grupo,
              kit: true,
              item: opcao,
              idProduto: widget.item.id,
            ),
      ],
    );
  }
}

class _GrupoSelecionado extends StatelessWidget {
  const _GrupoSelecionado({required this.grupo});
  final ModeloOpcoesPacotes grupo;

  static final _instrucao = RegExp(r'^selecione\s+(?:(?:um|uma|o|a|os|as)\s+)?',
      caseSensitive: false);

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final titulo = grupo.tituloNaVenda.trim().replaceFirst(_instrucao, '');
    final nomes = _nomesDasEscolhas(grupo).toList();
    if (nomes.isEmpty) return const SizedBox.shrink();
    final cabecalho = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        Icon(Icons.check_circle_outline_rounded,
            size: 18, color: VisualAtendimento.verde(context)),
        Flexible(
          child: Text(titulo.isEmpty ? 'Opções' : titulo,
              style: tema.textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w700)),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 7,
        children: [
          cabecalho,
          _opcoesSelecionadas(nomes),
        ],
      ),
    );
  }
}

Widget _opcoesSelecionadas(List<String> nomes) {
  if (nomes.length == 1) return _OpcaoComponente(nome: nomes.single);
  return SizedBox(
    width: double.infinity,
    child: Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [for (final nome in nomes) _OpcaoComponente(nome: nome)],
    ),
  );
}

Iterable<String> _nomesDasEscolhas(ModeloOpcoesPacotes grupo) sync* {
  final dados = grupo.dados;
  if (dados == null) return;
  for (final dado in dados) {
    final nome = dado.nome.trim();
    if (nome.isEmpty) continue;
    if (grupo.id == 7 && (dado.quantidade ?? 1) > 1) {
      yield '${dado.quantidade}× $nome';
    } else if (grupo.id == 6 && dado.somenteMetadeBorda) {
      yield '½ $nome';
    } else {
      yield nome;
    }
  }
}

class _OpcaoComponente extends StatelessWidget {
  const _OpcaoComponente({required this.nome});
  final String nome;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tema.colorScheme.primary.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        child: Text(nome,
            style: tema.textTheme.labelLarge?.copyWith(
                color: tema.colorScheme.onSurface,
                fontWeight: FontWeight.w500)),
      ),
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
        .expand(_nomesDasEscolhas)
        .toList();
    if (nomes.isEmpty) return const SizedBox.shrink();
    final tema = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          Text('Definido no $tipo',
              style: tema.textTheme.labelMedium?.copyWith(
                color: tema.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              )),
          _opcoesSelecionadas(nomes),
        ],
      ),
    );
  }
}
