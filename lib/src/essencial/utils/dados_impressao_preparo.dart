import 'package:app/src/modulos/cardapio/modelos/modelo_dados_opcoes_pacotes.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_opcoes_pacotes.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_produto.dart';
import 'package:app/src/modulos/cardapio/modelos/montagem_ingrediente_cardapio.dart';
import 'package:app/src/modulos/cardapio/modelos/observacao_produto.dart';
import 'package:app/src/modulos/cardapio/modelos/valores_pizza.dart';

class DadosImpressaoPreparo {
  static final RegExp _proporcaoNoInicio = RegExp(r'^\(\d+(?:/\d+)?\)\s+');
  static final RegExp _codigoComProporcaoNoInicio =
      RegExp(r'^\S+\s+-\s+\(\d+(?:/\d+)?\)\s+');
  static final RegExp _meioBordaNoInicio = RegExp(
    r'^(Meio|MEIA BORDA|MEIA PIZZA)\s+-\s+',
    caseSensitive: false,
  );

  static Map<String, List<Map<String, dynamic>>> porComputador(
    Iterable<Modelowordprodutos> produtos, {
    String? modeloValorBorda,
    bool imprimirCodigoSaboresPizza = false,
  }) {
    final pedidosPorComputador = <String, List<Map<String, dynamic>>>{};
    String? computadorDe(Map<String, dynamic> item) {
      final destino = item['destinoDeImpressao'] as Map<String, dynamic>?;
      final impressora =
          destino?['nomeDaImpressora']?.toString().trim().toLowerCase() ?? '';
      if (impressora.isEmpty || impressora == 'sem impressora') return null;
      return destino?['nomedopc']?.toString().trim() ?? '';
    }

    for (final item in produtos) {
      final dados = produto(
        item,
        modeloValorBorda: modeloValorBorda,
        imprimirCodigoSaboresPizza: imprimirCodigoSaboresPizza,
      );
      final campoOpcoes = item.opcoesPacotesListaFinal == null
          ? 'opcoesPacotes'
          : 'opcoesPacotesListaFinal';
      final opcoes = dados[campoOpcoes] as List<Map<String, dynamic>>? ?? [];
      final ehCombo = item.ehComboVenda;
      final gruposCombo = opcoes.every((opcao) => opcao['titulo'] == 'Combos')
          ? opcoes
          : opcoes
              .where((opcao) =>
                  opcao['id'] == 2 &&
                  (opcao['fluxoCombo'] == true ||
                      (ehCombo && opcao['fluxoKit'] != true)))
              .toList();
      if (gruposCombo.isEmpty || gruposCombo.length < opcoes.length) {
        final computador = computadorDe(dados);
        if (computador != null) {
          // As opções do produto pai continuam no seu destino cadastrado.
          final dadosPai = gruposCombo.isEmpty
              ? dados
              : {
                  ...dados,
                  campoOpcoes: opcoes
                      .where((opcao) => !gruposCombo.contains(opcao))
                      .toList(),
                };
          pedidosPorComputador.putIfAbsent(computador, () => []).add(dadosPai);
        }
      }
      if (gruposCombo.isEmpty) continue;

      // O destino recebe a quantidade do combo e a sua parte da composição.
      final opcoesPorComputador = <String, List<Map<String, dynamic>>>{};
      for (final opcao in gruposCombo) {
        final componentesPorComputador = <String, List<Map<String, dynamic>>>{};
        final componentes =
            opcao['produtos'] as List<Map<String, dynamic>>? ?? [];
        for (final componente in componentes) {
          final computador = computadorDe(componente);
          if (computador != null) {
            componentesPorComputador
                .putIfAbsent(computador, () => [])
                .add(componente);
          }
        }
        for (final destino in componentesPorComputador.entries) {
          // "Combos" identifica a composição no contrato da central,
          // inclusive nas instalações que recebem pedidos de apps antigos.
          opcoesPorComputador.putIfAbsent(destino.key, () => []).add({
            ...opcao,
            'titulo': 'Combos',
            'produtos': destino.value,
          });
        }
      }

      for (final destino in opcoesPorComputador.entries) {
        pedidosPorComputador.putIfAbsent(destino.key, () => []).add({
          ...dados,
          'opcoesPacotes': null,
          'opcoesPacotesListaFinal': destino.value,
        });
      }
    }
    return pedidosPorComputador;
  }

  static String _nome(String nome, String? codigo, String imprimirCodigo) {
    final codigoProduto = codigo?.trim() ?? '';
    if (imprimirCodigo != 'Sim' || codigoProduto.isEmpty) return nome;

    final prefixo = '$codigoProduto - ';
    return nome.startsWith(prefixo) ? nome : '$prefixo$nome';
  }

  static String _nomeSabor(
    String nome,
    String? codigo,
    String imprimirCodigo,
    String? proporcao,
  ) {
    final nomeLimpo = nome.trim();
    if (_codigoComProporcaoNoInicio.hasMatch(nomeLimpo)) return nomeLimpo;

    final codigoProduto = codigo?.trim() ?? '';
    final imprimirCodigoProduto =
        imprimirCodigo == 'Sim' && codigoProduto.isNotEmpty;
    final prefixoCodigo = '$codigoProduto - ';
    final nomeSemCodigo = imprimirCodigoProduto &&
            nomeLimpo.toLowerCase().startsWith(prefixoCodigo.toLowerCase())
        ? nomeLimpo.substring(prefixoCodigo.length).trimLeft()
        : nomeLimpo;

    final textoProporcao =
        (proporcao?.trim().isNotEmpty ?? false) ? proporcao!.trim() : '1';
    final nomeComProporcao = _proporcaoNoInicio.hasMatch(nomeSemCodigo)
        ? nomeSemCodigo
        : '($textoProporcao) $nomeSemCodigo';

    return imprimirCodigoProduto
        ? '$codigoProduto - $nomeComProporcao'
        : nomeComProporcao;
  }

  static Map<String, dynamic> produto(
    Modelowordprodutos produto, {
    String? modeloValorBorda,
    bool imprimirCodigoSaboresPizza = false,
  }) {
    final dados = produto.toMap();
    final opcoes =
        produto.opcoesPacotesListaFinal ?? produto.opcoesPacotes ?? [];
    final temSaboresPizza = opcoes
        .any((opcao) => opcao.id == 10 && (opcao.dados?.isNotEmpty ?? false));

    // Na pizza montada, o codigo pertence a cada sabor, nao ao cabecalho.
    if (!temSaboresPizza) {
      dados['nome'] = _nome(
        produto.nome,
        produto.codigo,
        produto.imprimirCodigoProdutoPreparo,
      );
    }
    dados['quantidadeController'] = null;
    final opcoesFinais = produto.opcoesPacotesListaFinal;
    final observacao = normalizarObservacaoProduto(produto.observacao);
    dados['observacao'] = observacao.isNotEmpty
        ? observacao
        : _observacaoNasOpcoes(opcoesFinais) ??
            _observacaoNasOpcoes(produto.opcoesPacotes) ??
            '';
    dados['opcoesPacotes'] = opcoesFinais == null
        ? _opcoesParaPreparo(
            produto.opcoesPacotes,
            modeloValorBorda: modeloValorBorda,
            imprimirCodigoSaboresPizza: imprimirCodigoSaboresPizza,
          )
        : null;
    dados['opcoesPacotesListaFinal'] = _opcoesParaPreparo(
      opcoesFinais,
      modeloValorBorda: modeloValorBorda,
      imprimirCodigoSaboresPizza: imprimirCodigoSaboresPizza,
    );
    return dados;
  }

  static List<Map<String, dynamic>>? _opcoesParaPreparo(
    List<ModeloOpcoesPacotes>? opcoes, {
    String? modeloValorBorda,
    bool imprimirCodigoSaboresPizza = false,
  }) {
    if (opcoes == null) return null;
    final resultado = <Map<String, dynamic>>[];

    for (final opcao in opcoes) {
      if (grupoObservacaoProduto(opcao)) continue;

      if (_grupoMontagemCardapio(opcao)) {
        final alteracoes = (opcao.dados ?? const <ModeloDadosOpcoesPacotes>[])
            .where((dado) => dado.alteracaoMontagemCardapio != null)
            .toList();
        if (alteracoes.isEmpty) continue;
        resultado.add(_opcao(
          opcao,
          dadosFiltrados: alteracoes,
          modeloValorBorda: modeloValorBorda,
          imprimirCodigoSaboresPizza: imprimirCodigoSaboresPizza,
        ));
        continue;
      }

      resultado.add(_opcao(
        opcao,
        modeloValorBorda: modeloValorBorda,
        imprimirCodigoSaboresPizza: imprimirCodigoSaboresPizza,
      ));
    }

    return resultado;
  }

  static bool _grupoMontagemCardapio(ModeloOpcoesPacotes grupo) =>
      grupo.tipo == 8 ||
      tituloIngredientesCardapio(grupo.titulo) ||
      (grupo.dados ?? const <ModeloDadosOpcoesPacotes>[]).any((dado) =>
          dado.montagemCardapio != null ||
          _idCardapioValido(dado.idCategoriaCardapio));

  static bool _idCardapioValido(Object? valor) {
    final texto = (valor ?? '').toString().trim().toLowerCase();
    return texto.isNotEmpty && texto != '0' && texto != 'null';
  }

  static String? _observacaoNasOpcoes(List<ModeloOpcoesPacotes>? opcoes) {
    for (final opcao in opcoes ?? const <ModeloOpcoesPacotes>[]) {
      if (!grupoObservacaoProduto(opcao)) continue;
      final dados = opcao.dados ?? const <ModeloDadosOpcoesPacotes>[];
      if (dados.isEmpty) continue;
      final texto = normalizarObservacaoProduto(dados.first.nome);
      if (texto.isNotEmpty) return texto;
    }
    return null;
  }

  static Map<String, dynamic> _opcao(
    ModeloOpcoesPacotes opcao, {
    List<ModeloDadosOpcoesPacotes>? dadosFiltrados,
    String? modeloValorBorda,
    bool imprimirCodigoSaboresPizza = false,
  }) {
    final dados = opcao.toMap();
    final dadosOpcao = dadosFiltrados ?? opcao.dados;
    final montagemCardapio = _grupoMontagemCardapio(opcao);
    if (montagemCardapio) {
      dados['titulo'] = 'Cardápio';
    }
    dados['produtos'] = opcao.produtos
        ?.map((item) => produto(
              item,
              modeloValorBorda: modeloValorBorda,
              imprimirCodigoSaboresPizza: imprimirCodigoSaboresPizza,
            ))
        .toList();
    dados['opcoesPacote'] = _opcoesParaPreparo(
      opcao.opcoesPacote,
      modeloValorBorda: modeloValorBorda,
      imprimirCodigoSaboresPizza: imprimirCodigoSaboresPizza,
    );
    dados['dados'] = dadosOpcao?.map((item) {
      final mapa = item.toMap();
      final montagem = item.alteracaoMontagemCardapio;
      if (montagemCardapio && montagem != null) {
        // Mantem o texto pronto tambem para centrais de impressao antigas,
        // sem depender apenas da leitura do bloco estruturado abaixo.
        mapa['nome'] = montagem.descricaoImpressao;
        mapa['montagemCardapio'] = montagem.toMap();
      }
      return mapa;
    }).toList();
    if (opcao.id == 10) {
      dados['dados'] = dadosOpcao?.map((sabor) {
        return {
          ...sabor.toMap(),
          'nome': _nomeSabor(
            sabor.nome,
            sabor.codigo,
            imprimirCodigoSaboresPizza
                ? 'Sim'
                : sabor.imprimirCodigoProdutoPreparo,
            sabor.quantimaximaselecao,
          ),
          'quantimaximaselecao': null,
        };
      }).toList();
    } else if (opcao.id == 6) {
      final bordas = ValoresPizza.normalizarMeiaBordaVendida(
        _dadosSelecionadosQuandoMarcados(opcao),
        modeloValorBorda,
      );
      final meiaBorda = ValoresPizza.bordaSomenteMetade(bordas);
      dados['titulo'] = meiaBorda
          ? 'Bordas - MEIA PIZZA (${bordas.length})'
          : 'Bordas (${bordas.length})';
      dados['dados'] = bordas.map((borda) {
        return {
          ...borda.toMap(),
          'nome': _nomeBordaPreparo(borda, bordas.length),
          'quantimaximaselecao': null,
        };
      }).toList();
    } else if (opcao.id == 7) {
      dados['titulo'] = 'Adicionais';
    }
    return dados;
  }

  static List<ModeloDadosOpcoesPacotes> _dadosSelecionadosQuandoMarcados(
    ModeloOpcoesPacotes opcao,
  ) {
    final dados = opcao.dados ?? [];
    final temMarcacaoSelecao =
        dados.any((dado) => dado.estaSelecionado != null);
    if (!temMarcacaoSelecao) return dados;
    return dados.where((dado) => dado.estaSelecionado == true).toList();
  }

  static String _nomeBordaPreparo(
    ModeloDadosOpcoesPacotes borda,
    int totalBordas,
  ) {
    final nome = ValoresPizza.nomeBordaDetalhada(borda, totalBordas);
    if (!borda.somenteMetadeBorda) return nome;

    final nomeLimpo = nome.trimLeft();
    if (nomeLimpo.toUpperCase().startsWith('MEIA BORDA - ')) return nome;

    return 'MEIA BORDA - ${nomeLimpo.replaceFirst(_meioBordaNoInicio, '')}';
  }
}
