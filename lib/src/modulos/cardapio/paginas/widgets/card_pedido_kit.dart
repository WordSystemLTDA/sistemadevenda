import 'package:app/src/essencial/servicos/modelos/modelo_config_bigchef.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_dados_opcoes_pacotes.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_opcoes_pacotes.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_produto.dart';
import 'package:brasil_fields/brasil_fields.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class CardPedidoKit extends StatelessWidget {
  final Modelowordprodutos item;
  final bool somarValores;
  final bool retirarAcompanhamentos;
  final Map<int, String>? titulosEtapas;
  final Map<int, String>? descricoesEtapas;

  const CardPedidoKit({
    super.key,
    required this.item,
    required this.somarValores,
    this.retirarAcompanhamentos = false,
    this.titulosEtapas,
    this.descricoesEtapas,
  });

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = tema.colorScheme;
    final componente = item.idVinculoCombo?.isNotEmpty == true;
    final quantidade = item.quantidade ?? 1;
    final valor =
        (double.tryParse(item.valorVenda) ?? 0) * (componente ? 1 : quantidade);
    final finais = item.opcoesPacotesListaFinal;
    final catalogo = item.opcoesPacotes ?? const <ModeloOpcoesPacotes>[];
    final base = componente || catalogo.isEmpty ? finais ?? catalogo : catalogo;
    final acompanhamento = finais?.where((grupo) => grupo.id == 5).firstOrNull;
    final grupos = OpcoesConferidas.visiveis([
      for (final grupo in base)
        grupo.id == 5 && retirarAcompanhamentos
            ? acompanhamento ?? grupo
            : grupo,
      if (retirarAcompanhamentos &&
          acompanhamento != null &&
          !base.any((grupo) => grupo.id == 5))
        acompanhamento,
    ], retirarAcompanhamentos);

    final observacao = item.observacao?.trim() ?? '';
    final titulo = Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: cores.primaryContainer,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            child: Text('${NumberFormat('0.###', 'pt_BR').format(quantidade)}×',
                style: tema.textTheme.labelMedium?.copyWith(
                    color: cores.onPrimaryContainer,
                    fontWeight: FontWeight.w700)),
          ),
        ),
        Text(item.nome,
            style: tema.textTheme.titleSmall
                ?.copyWith(fontWeight: FontWeight.w700)),
      ],
    );
    final preco = Text(valor.obterReal(),
        style: tema.textTheme.labelLarge?.copyWith(color: cores.primary));
    const margens = EdgeInsets.symmetric(horizontal: 12, vertical: 4);

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      color: cores.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: cores.outlineVariant),
      ),
      child: grupos.isEmpty && observacao.isEmpty
          ? ListTile(contentPadding: margens, title: titulo, subtitle: preco)
          : ExpansionTile(
              tilePadding: margens,
              childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
              shape: const Border(),
              collapsedShape: const Border(),
              title: titulo,
              subtitle: preco,
              children: [
                OpcoesConferidas(
                  grupos: grupos,
                  retirarAcompanhamentos: retirarAcompanhamentos,
                  titulosEtapas: titulosEtapas,
                  descricoesEtapas: descricoesEtapas,
                ),
                if (observacao.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text('Observação: $observacao',
                          style: tema.textTheme.bodySmall),
                    ),
                  ),
              ],
            ),
    );
  }
}

class OpcoesConferidas extends StatelessWidget {
  final List<ModeloOpcoesPacotes> grupos;
  final bool retirarAcompanhamentos;
  final Map<int, String>? titulosEtapas;
  final Map<int, String>? descricoesEtapas;

  const OpcoesConferidas({
    super.key,
    required this.grupos,
    required this.retirarAcompanhamentos,
    this.titulosEtapas,
    this.descricoesEtapas,
  });

  static List<ModeloOpcoesPacotes> paraPedido(List<ModeloOpcoesPacotes>? opcoes,
          ModeloConfigBigchef? configuracao) =>
      visiveis(opcoes ?? const [],
          configuracao?.imprimirAcompanhamentosRetirados == true);

  static List<ModeloOpcoesPacotes> visiveis(
      List<ModeloOpcoesPacotes> opcoes, bool retirar) {
    return opcoes
        .map((grupo) => grupo.paraExibicao(retirar: retirar))
        .where((grupo) =>
            grupo.produtos?.isNotEmpty == true ||
            grupo.dados?.any((dado) => _mostrarDado(grupo, dado)) == true)
        .toList();
  }

  static bool _montagem(ModeloOpcoesPacotes grupo) =>
      grupo.tipo == 8 ||
      grupo.id == 12 ||
      (grupo.dados ?? const []).any((dado) {
        final categoria = dado.idCategoriaCardapio?.trim().toLowerCase();
        return dado.montagemCardapio != null ||
            (categoria != null &&
                categoria.isNotEmpty &&
                categoria != '0' &&
                categoria != 'null');
      });

  static bool _mostrarDado(
          ModeloOpcoesPacotes grupo, ModeloDadosOpcoesPacotes dado) =>
      dado.estaSelecionado != false || _montagem(grupo);

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = tema.colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final grupo in grupos)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _grupo(tema, cores, grupo),
        ),
    ]);
  }

  Widget _grupo(ThemeData tema, ColorScheme cores, ModeloOpcoesPacotes grupo) {
    final montagem = _montagem(grupo);
    final descricao =
        grupo.descricaoExibida(descricoesEtapas: descricoesEtapas);
    final retirada = retirarAcompanhamentos && grupo.id == 5;
    final dados = (grupo.dados ?? const <ModeloDadosOpcoesPacotes>[])
        .where((dado) => dado.estaSelecionado != false || montagem)
        .toList();
    final produtos = grupo.produtos ?? const <Modelowordprodutos>[];
    return DecoratedBox(
      decoration: BoxDecoration(
        color: cores.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(
            grupo.tituloExibido(
                titulosEtapas: titulosEtapas,
                padrao: montagem ? 'Ingredientes do Cardápio' : null),
            style: tema.textTheme.titleSmall
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          if (descricao != null)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(descricao,
                  style: tema.textTheme.bodySmall
                      ?.copyWith(color: cores.onSurfaceVariant)),
            ),
          const SizedBox(height: 6),
          for (final dado in dados)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: _linha(tema, cores, dado,
                  montagem: montagem, retirada: retirada),
            ),
          for (final (indice, produto) in produtos.indexed)
            CardPedidoKit(
              key: ValueKey((produto.idVinculoCombo ?? produto.id, indice)),
              item: produto,
              somarValores: false,
              retirarAcompanhamentos: retirarAcompanhamentos,
              titulosEtapas: titulosEtapas,
              descricoesEtapas: descricoesEtapas,
            ),
        ]),
      ),
    );
  }

  Widget _linha(
      ThemeData tema, ColorScheme cores, ModeloDadosOpcoesPacotes dado,
      {required bool montagem, required bool retirada}) {
    final quantidade = dado.quantidade ?? 1;
    final fracao = dado.quantimaximaselecao;
    final nome = montagem
        ? (dado.alteracaoMontagemCardapio ?? dado.montagemCardapio)
                ?.descricaoVisualizacao ??
            dado.nome
        : fracao != null && fracao.isNotEmpty
            ? '($fracao) ${dado.nome}'
            : '${quantidade > 1 ? '$quantidade× ' : ''}${dado.nome}';
    final valor = (double.tryParse(dado.valor ?? '') ?? 0) * quantidade;
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (retirada) ...[
        Icon(Icons.remove_circle_outline, size: 16, color: cores.error),
        const SizedBox(width: 6),
      ],
      Expanded(
        child: Text(nome,
            style: tema.textTheme.bodyMedium
                ?.copyWith(color: retirada ? cores.error : cores.onSurface)),
      ),
      if (!retirada && valor != 0) ...[
        const SizedBox(width: 8),
        Text(valor.obterReal(),
            style: tema.textTheme.labelMedium?.copyWith(color: cores.primary)),
      ],
    ]);
  }
}
