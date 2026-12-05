import 'package:app/src/modulos/cardapio/modelos/modelo_dados_opcoes_pacotes.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_opcoes_pacotes.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_produto.dart';
import 'package:app/src/modulos/cardapio/modelos/valores_pizza.dart';
import 'package:app/src/modulos/cardapio/uteis/montagem_cardapio.dart';

abstract final class ComposicaoVenda {
  static void iniciar(ModeloOpcoesPacotes grupo, ModeloOpcoesPacotes? salvos) {
    final anteriores = [...?salvos?.produtos];
    for (final item in grupo.produtos ?? <Modelowordprodutos>[]) {
      final indice = anteriores.indexWhere((salvo) =>
          salvo.idVinculoCombo == null
              ? salvo.id == item.id
              : salvo.chaveComponente == item.chaveComponente);
      final anterior = indice < 0 ? null : anteriores.removeAt(indice);
      final etapasSalvas =
          anterior?.opcoesPacotesListaFinal ?? anterior?.opcoesPacotes;
      for (final etapa in item.opcoesPacotes ?? <ModeloOpcoesPacotes>[]) {
        final catalogo = etapa.dados ?? [];
        final salvo = etapasSalvas
            ?.where((etapaSalva) => etapaSalva.id == etapa.id)
            .firstOrNull;
        final dados = etapa.fixoNoCombo
            ? etapa.dadosFixosCombo ?? []
            : salvo == null
                ? etapasSalvas == null && etapa.id != 7
                    ? catalogo
                        .where((dado) => dado.estaSelecionado == true)
                        .toList()
                    : <ModeloDadosOpcoesPacotes>[]
                : [
                    for (final escolha
                        in salvo.dados ?? <ModeloDadosOpcoesPacotes>[])
                      if (catalogo
                              .where((dado) => escolha.hash?.isNotEmpty == true
                                  ? dado.hash == escolha.hash
                                  : dado.id == escolha.id)
                              .firstOrNull
                          case final atual?)
                        ModeloDadosOpcoesPacotes.fromMap({
                          ...atual.toMap(),
                          'quantidade': escolha.quantidade ?? atual.quantidade,
                          'somenteMetadeBorda': escolha.somenteMetadeBorda,
                          'montagemCardapio': escolha.montagemCardapio?.toMap(),
                        }),
                  ];
        etapa.dados = etapa.tipo == 8 && !etapa.fixoNoCombo
            ? MontagemCardapio.iniciar(catalogo, salvos: salvo?.dados ?? dados)
            : [
                for (final dado in dados)
                  ModeloDadosOpcoesPacotes.fromMap(
                      {...dado.toMap(), 'estaSelecionado': true}),
              ];
        if (etapa.ehCategoriaOpcoes &&
            etapa.limiteOpcoes > 0 &&
            salvo == null &&
            !etapa.fixoNoCombo) {
          etapa.dados = etapa.dados!.take(etapa.limiteOpcoes).toList();
        }
      }
      ajustarBordas(item);
    }
  }

  static ModeloDadosOpcoesPacotes? tamanhoPizza(Modelowordprodutos produto) =>
      produto.opcoesPacotes
          ?.where((grupo) => grupo.id == 9)
          .firstOrNull
          ?.dados
          ?.firstOrNull;

  static void ajustarBordas(Modelowordprodutos produto) {
    final grupos = produto.opcoesPacotes ?? [];
    final bordas = grupos.where((grupo) => grupo.id == 6).firstOrNull;
    if (bordas == null || !grupos.any((grupo) => grupo.id == 9)) return;
    final tamanho = tamanhoPizza(produto);
    final limite = int.tryParse(tamanho?.quantimaximaselecao ?? '') ?? 0;
    bordas.dados = (bordas.dados ?? [])
        .where((dado) => dado.idtamanhospizza == tamanho?.id)
        .take(limite)
        .toList();
  }

  static List<ModeloOpcoesPacotes> etapas(
      Modelowordprodutos produto, Modelowordprodutos escolhas) {
    final grupos = (produto.opcoesPacotes ?? [])
        .where((grupo) => !grupo.fixoNoCombo)
        .toList();
    final tamanho = tamanhoPizza(escolhas);
    final pizza = grupos.indexWhere((grupo) => grupo.id == 9);
    final borda = grupos.indexWhere((grupo) => grupo.id == 6);
    if (borda >= 0 && pizza > borda) {
      grupos.insert(borda, grupos.removeAt(pizza));
    }
    return grupos.where((grupo) {
      if (grupo.id == 6 &&
          produto.opcoesPacotes!.any((grupo) => grupo.id == 9)) {
        return tamanho != null &&
            (grupo.dados ?? [])
                .any((dado) => dado.idtamanhospizza == tamanho.id);
      }
      return grupo.obrigatorio || grupo.dados?.isNotEmpty == true;
    }).toList();
  }

  static String? erroEtapa(
      ModeloOpcoesPacotes definicao, ModeloOpcoesPacotes? selecao) {
    final dados = selecao?.dados ?? [];
    if (escolhaObrigatoria(definicao) && dados.isEmpty) {
      return 'Confira a seleção em “${definicao.tituloNaVenda}”.';
    }
    if (definicao.ehCategoriaOpcoes &&
        definicao.limiteOpcoes > 0 &&
        dados.length > definicao.limiteOpcoes) {
      return 'Selecione até ${definicao.limiteOpcoes} opções.';
    }
    return null;
  }

  static bool escolhaObrigatoria(ModeloOpcoesPacotes grupo) =>
      (grupo.obrigatorio || const {4, 9, 11}.contains(grupo.id)) &&
      grupo.tipo != 8;

  static double numero(String? texto) => double.tryParse(texto ?? '') ?? 0;

  static double valorComponente(Modelowordprodutos item, String modeloBorda,
      {bool precoProprio = false}) {
    final grupos = item.opcoesPacotes ?? [];
    final tamanho = grupos
        .where((grupo) => const {4, 9}.contains(grupo.id) && !grupo.fixoNoCombo)
        .firstOrNull
        ?.dados
        ?.firstOrNull;
    final quantidade = item.quantidade ?? 1;
    final valorBase = precoProprio
        ? 0.0
        : tamanho == null
            ? numero(item.valorVenda)
            : numero(tamanho.valor) * quantidade;
    return valorBase + _extras(grupos, modeloBorda) * quantidade;
  }

  static double total(ModeloOpcoesPacotes grupo,
      List<ModeloOpcoesPacotes> etapas, String modeloBorda,
      {required bool precoProprio, required double base}) {
    final outras = etapas.where((opcao) =>
        opcao.id != 2 &&
        (!grupo.fluxoKit || precoProprio || opcao.ehCategoriaOpcoes));
    final tamanhoKit = grupo.fluxoKit && precoProprio
        ? etapas.where((opcao) => opcao.id == 4).firstOrNull?.dados?.firstOrNull
        : null;
    return (precoProprio
            ? tamanhoKit == null
                ? base
                : numero(tamanhoKit.valor)
            : 0.0) +
        _extras(outras, modeloBorda) +
        (grupo.produtos ?? []).fold<double>(
            0,
            (soma, item) =>
                soma +
                valorComponente(item, modeloBorda, precoProprio: precoProprio));
  }

  static double _extras(
          Iterable<ModeloOpcoesPacotes> grupos, String modeloBorda) =>
      grupos.where((grupo) => !const {4, 9}.contains(grupo.id)).fold<double>(0,
          (soma, grupo) {
        final dados = grupo.dados ?? [];
        if (grupo.id == 6) {
          return soma + ValoresPizza.calcular(dados, modeloBorda);
        }
        return soma +
            dados.fold<double>(
                0,
                (valor, dado) =>
                    valor + numero(dado.valor) * (dado.quantidade ?? 1));
      });

  static void prepararEnvio(ModeloOpcoesPacotes grupo, String modeloBorda) {
    for (final item in grupo.produtos ?? <Modelowordprodutos>[]) {
      final preco = valorComponente(item, modeloBorda);
      item.opcoesPacotesListaFinal = (item.opcoesPacotes ?? []).map((opcao) {
        final etapa = ModeloOpcoesPacotes.fromMap(
            opcao.toMap()..remove('dadosFixosCombo'));
        if (etapa.id == 6) {
          etapa.dados = ValoresPizza.ratear(etapa.dados ?? [], modeloBorda);
        }
        if (etapa.fixoNoCombo && const {4, 9}.contains(etapa.id)) {
          etapa.dados = (etapa.dados ?? [])
              .map((dado) => ModeloDadosOpcoesPacotes.fromMap(
                  {...dado.toMap(), 'valor': '0.00'}))
              .toList();
        }
        return etapa;
      }).toList();
      item.valorVenda = preco.toStringAsFixed(2);
      item.opcoesPacotes = [];
    }
  }
}
