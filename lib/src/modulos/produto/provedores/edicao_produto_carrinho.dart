import 'dart:convert';
import 'package:app/src/essencial/diagnosticos/registrador_diagnostico.dart' as developer;
import 'dart:math' as math;

import 'package:app/src/essencial/provedores/usuario/usuario_provedor.dart';
import 'package:app/src/essencial/servicos/modelos/modelo_config_bigchef.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_dados_opcoes_pacotes.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_opcoes_pacotes.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_produto.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_tamanhos_pizza.dart';
import 'package:app/src/modulos/cardapio/modelos/montagem_ingrediente_cardapio.dart';
import 'package:app/src/modulos/cardapio/modelos/observacao_produto.dart';
import 'package:app/src/modulos/cardapio/modelos/valores_pizza.dart';
import 'package:app/src/modulos/cardapio/provedores/provedor_cardapio.dart';
import 'package:app/src/modulos/cardapio/provedores/provedor_produtos.dart';
import 'package:app/src/modulos/cardapio/servicos/servicos_categoria.dart';
import 'package:app/src/modulos/cardapio/uteis/montagem_cardapio.dart';
import 'package:app/src/modulos/produto/provedores/provedor_produto.dart';
import 'package:app/src/modulos/produto/servicos/servico_produto.dart';
import 'package:app/src/modulos/produto/uteis/composicao_venda.dart';
import 'package:flutter/foundation.dart';

class EdicaoProdutoCarrinho extends ChangeNotifier {
  final Modelowordprodutos original;
  final ServicoProduto servico;
  final ServicosCategoria categorias;
  final ProvedorCardapio cardapio;
  late final ProvedorProduto produto;
  late final ProvedorProdutos pesquisa;
  List<ModeloOpcoesPacotes> opcoes = [];
  Modelowordprodutos? _catalogo;
  Modelowordprodutos? get catalogo => _catalogo;
  String observacao;
  bool carregando = true;
  String? erro;
  bool _descartado = false;
  bool _modeloRecorrente = false;
  double _composicaoInicial = 0;
  double _correcaoEmbalagemSeparadaInicial = 0;
  String _assinaturaInicial = '';
  late final _saboresOriginais = _dadosOriginais(10);

  EdicaoProdutoCarrinho({
    required Modelowordprodutos item,
    required this.servico,
    required this.categorias,
    required UsuarioProvedor usuario,
  })  : original = Modelowordprodutos.fromMap(item.toMap()),
        observacao = item.observacao ?? '',
        cardapio = ProvedorCardapio(categorias, usuario) {
    produto = ProvedorProduto(cardapio, usuario);
    pesquisa = ProvedorProdutos(servico);
    if (observacao.isEmpty) {
      observacao = (original.opcoesPacotesListaFinal ?? [])
              .where(_ehObservacao)
              .firstOrNull
              ?.dados
              ?.firstOrNull
              ?.nome ??
          '';
    }
  }

  static bool _ehObservacao(ModeloOpcoesPacotes opcao) =>
      grupoObservacaoProduto(opcao);

  static bool _idCardapioValido(String? id) {
    final texto = id?.trim() ?? '';
    return texto.isNotEmpty && texto != '0' && texto.toLowerCase() != 'null';
  }

  static bool _ehMontagemCardapio(ModeloOpcoesPacotes opcao) {
    if (_ehObservacao(opcao)) return false;
    if (opcao.tipo == 8) return true;
    return (opcao.dados ?? const <ModeloDadosOpcoesPacotes>[]).any((dado) =>
        dado.montagemCardapio != null ||
        _idCardapioValido(dado.idCategoriaCardapio));
  }

  static double _valor(Object? valor) {
    final texto = (valor ?? '0').toString().replaceAll(',', '.');
    return double.tryParse(texto) ?? 0;
  }

  double _normalizarEmbalagensSeparadas(
    List<ModeloOpcoesPacotes> selecionadas,
  ) {
    if (!produtoVinculadoCardapio) return 0;

    final valorConfigurado = _valor(
      cardapio.configBigchef?.valorembalagemseparada,
    );
    var valorAusente = 0.0;
    for (final grupo in selecionadas.where(_ehMontagemCardapio)) {
      final dados = grupo.dados;
      if (dados == null) continue;
      for (var indice = 0; indice < dados.length; indice++) {
        final item = dados[indice];
        final montagem = item.montagemCardapio;
        if (montagem == null ||
            !montagem.separado ||
            montagem.acao == AcaoIngredienteCardapio.sem) {
          continue;
        }

        final valorMais = montagem.acao == AcaoIngredienteCardapio.mais
            ? _valor(montagem.valorAdicionalMais)
            : 0.0;
        final valorItem = math.max(0.0, _valor(item.valor) - valorMais);
        final valorSnapshot = _valor(montagem.valorEmbalagemSeparada);
        final tarifa = valorSnapshot > 0
            ? valorSnapshot
            : valorItem > 0
                ? valorItem
                : valorConfigurado;
        if (tarifa <= 0) continue;

        valorAusente += math.max(0, tarifa - valorItem);
        final snapshot = montagem.copyWith(
          valorEmbalagemSeparada: tarifa.toStringAsFixed(2),
        );
        dados[indice] = ModeloDadosOpcoesPacotes.fromMap({
          ...item.toMap(),
          'nome': snapshot.descricao,
          'valor': (valorMais + tarifa).toStringAsFixed(2),
          'montagemCardapio': snapshot.toMap(),
        });
      }
    }
    return valorAusente;
  }

  bool _deveCorrigirEmbalagemSeparada(double valorAusente) {
    if (valorAusente <= 0) return false;
    final valorOriginal = _valor(original.valorVenda);
    final diferencaSemTarifa =
        (valorOriginal - (_composicaoInicial - valorAusente)).abs();
    final diferencaComTarifa = (valorOriginal - _composicaoInicial).abs();
    return diferencaSemTarifa < diferencaComTarifa;
  }

  List<ModeloDadosOpcoesPacotes> _dadosOriginais(int id) =>
      (original.opcoesPacotesListaFinal ?? [])
          .where((opcao) => opcao.id == id)
          .firstOrNull
          ?.dados ??
      [];

  bool get pizza => _saboresOriginais.isNotEmpty;
  bool get modeloRecorrente => _modeloRecorrente;
  bool get produtoVinculadoCardapio =>
      _idCardapioValido(original.idCategoriaCardapio) ||
      _idCardapioValido(_catalogo?.idCategoriaCardapio);
  String get _idTamanhoOriginal => _dadosOriginais(9).firstOrNull?.id ?? '0';
  double get _valorTamanhoOriginal =>
      _valor(_dadosOriginais(9).firstOrNull?.valor);
  String get idTamanho => cardapio.tamanhosPizza?.id ?? _idTamanhoOriginal;
  bool get tamanhoAlterado => idTamanho != _idTamanhoOriginal;
  double get valorUnitario => carregando || erro != null
      ? _valor(original.valorVenda)
      : _valor((_valor(original.valorVenda) +
              produto.valorVenda -
              _composicaoInicial +
              _correcaoEmbalagemSeparadaInicial)
          .toStringAsFixed(2));
  double get total => valorUnitario * (original.quantidade ?? 1);
  int get limiteBordas => math.max(
      int.tryParse(cardapio.configBigchef?.saborlimitedeborda ?? '0') ?? 0,
      math.max(1, original.limiteSaboresBorda ?? _dadosOriginais(6).length));
  bool get saboresAlterados =>
      tamanhoAlterado ||
      !listEquals(cardapio.saboresPizzaSelecionados.map((s) => s.id).toList(),
          _saboresOriginais.map((s) => s.id).toList());
  double get quantidade => original.quantidade ?? 1;
  bool get alterado =>
      !carregando && erro == null && _assinatura() != _assinaturaInicial;

  String _assinatura() => jsonEncode({
        'quantidade': quantidade,
        'opcoes':
            produto.opcoesPacotesListaFinal.map((o) => o.toMap()).toList(),
        'tamanho': idTamanho,
        'sabores': cardapio.saboresPizzaSelecionados.map((s) => s.id).toList(),
        'borda': cardapio.limiteSaborBordaSelecionado,
        'observacao': observacao,
      });

  EdicaoProdutoCarrinho criarRascunho() {
    final rascunho = EdicaoProdutoCarrinho(
      item: original,
      servico: servico,
      categorias: categorias,
      usuario: cardapio.usuarioProvedor,
    );
    rascunho
      .._catalogo = _catalogo
      ..opcoes =
          opcoes.map((o) => ModeloOpcoesPacotes.fromMap(o.toMap())).toList()
      ..observacao = observacao
      .._composicaoInicial = _composicaoInicial
      .._correcaoEmbalagemSeparadaInicial = _correcaoEmbalagemSeparadaInicial
      .._modeloRecorrente = _modeloRecorrente
      ..carregando = false;
    rascunho.cardapio
      ..configBigchef = cardapio.configBigchef
      ..categorias = cardapio.categorias
      ..tamanhosPizza = cardapio.tamanhosPizza == null
          ? null
          : ModeloTamanhosPizza.fromMap(cardapio.tamanhosPizza!.toMap());
    rascunho.aplicarRascunho(this);
    rascunho._assinaturaInicial = rascunho._assinatura();
    return rascunho;
  }

  void aplicarRascunho(EdicaoProdutoCarrinho rascunho) {
    // Copias independentes: salvar uma etapa ainda nao grava no carrinho.
    original.quantidade = rascunho.original.quantidade;
    cardapio
      ..tamanhosPizza = rascunho.cardapio.tamanhosPizza == null
          ? null
          : ModeloTamanhosPizza.fromMap(
              rascunho.cardapio.tamanhosPizza!.toMap())
      ..saboresPizzaSelecionados = rascunho.cardapio.saboresPizzaSelecionados
          .map((s) => Modelowordprodutos.fromMap(s.toMap()))
          .toList()
      ..limiteSaborBordaSelecionado =
          rascunho.cardapio.limiteSaborBordaSelecionado;
    produto
      ..opcoesPacotesListaFinal = rascunho.produto.opcoesPacotesListaFinal
          .map((o) => ModeloOpcoesPacotes.fromMap(o.toMap()))
          .toList()
      ..quantidade = rascunho.produto.quantidade
      ..valorVendaOriginal = rascunho.produto.valorVendaOriginal;
    produto.calcularValorVenda(false, '0');
    notifyListeners();
  }

  void definirQuantidade(double quantidade) {
    if (quantidade < 1) return;
    final normalizada = quantidade.roundToDouble();
    if (normalizada == original.quantidade) return;
    original.quantidade = normalizada;
    produto.quantidade = normalizada.toInt();
    notifyListeners();
  }

  Future<List<Modelowordprodutos>> _carregarSabores() async {
    final catalogoPorId = <String, Modelowordprodutos>{};
    final categoriasCarregadas = <String>{};
    final sabores = <Modelowordprodutos>[];
    for (final selecionado in _saboresOriginais) {
      if (!catalogoPorId.containsKey(selecionado.id)) {
        final detalhes = selecionado.id == original.id
            ? _catalogo
            : await servico.listarPorId(
                selecionado.id,
                idTamanho,
                modeloRecorrente: _modeloRecorrente,
              );
        if (_descartado) return [];
        if (detalhes == null) {
          throw StateError('Sabor indisponível: ${selecionado.id}.');
        }
        // A consulta por ID traz opcoes, mas o nome real e os precos por tamanho
        // da pizza pertencem ao catalogo paginado do cardapio.
        if (categoriasCarregadas.add(detalhes.categoria)) {
          for (var pagina = 1;; pagina++) {
            final lista =
                await servico.listarPorCategoria(detalhes.categoria, pagina);
            if (_descartado) return [];
            final quantidadeAnterior = catalogoPorId.length;
            for (final item in lista) {
              catalogoPorId[item.id] = item;
            }
            if (lista.length < 15) break;
            if (catalogoPorId.length == quantidadeAnterior) {
              throw StateError('Paginação de sabores sem novos produtos.');
            }
          }
        }
      }
      final sabor = catalogoPorId[selecionado.id];
      if (sabor == null || cardapio.tamanhoPizzaDoProduto(sabor) == null) {
        throw StateError(
            'Sabor ${selecionado.id} indisponível no tamanho $idTamanho.');
      }
      sabores.add(Modelowordprodutos.fromMap(sabor.toMap()));
    }
    return sabores;
  }

  Future<void> carregar({
    ModeloConfigBigchef? configuracao,
    bool modeloRecorrente = false,
  }) async {
    carregando = true;
    erro = null;
    _modeloRecorrente = modeloRecorrente;
    notifyListeners();
    try {
      _catalogo = await servico.listarPorId(
        original.id,
        idTamanho,
        modeloRecorrente: _modeloRecorrente,
      );
      if (_descartado) return;
      if (_catalogo == null) throw StateError('Produto indisponível.');
      cardapio.configBigchef = configuracao;
      if (pizza) {
        final listaCategorias = await categorias.listar();
        if (_descartado) return;
        cardapio.categorias = listaCategorias;
        final tamanho = listaCategorias
            .expand((c) => c.tamanhosPizza ?? [])
            .where((t) => t.id == idTamanho)
            .firstOrNull;
        if (tamanho == null) throw StateError('Tamanho indisponível.');
        cardapio.tamanhosPizza = tamanho;
        final sabores = await _carregarSabores();
        if (_descartado) return;
        cardapio.saboresPizzaSelecionados = sabores;
      }
      final selecionadas = (original.opcoesPacotesListaFinal ?? [])
          .where((o) => o.id != 9 && o.id != 10 && !_ehObservacao(o))
          .map((o) => ModeloOpcoesPacotes.fromMap(o.toMap()))
          .toList();
      opcoes = (_catalogo!.opcoesPacotes ?? [])
          .where((o) => o.id != 9 && o.id != 10 && !_ehObservacao(o))
          .map((o) => ModeloOpcoesPacotes.fromMap(o.toMap()))
          .toList();
      // Conserva escolhas anteriores mesmo quando deixaram de aparecer no catalogo.
      for (final selecionada in selecionadas) {
        final disponivel =
            opcoes.where((o) => o.id == selecionada.id).firstOrNull;
        if (disponivel == null) {
          opcoes.add(ModeloOpcoesPacotes.fromMap(selecionada.toMap()));
        } else if (selecionada.dados != null) {
          disponivel.dados ??= [];
          for (final dado in selecionada.dados!) {
            if (!disponivel.dados!.any((d) => d.id == dado.id)) {
              disponivel.dados!
                  .add(ModeloDadosOpcoesPacotes.fromMap(dado.toMap()));
            }
          }
        }
      }
      for (final opcao in opcoes) {
        final indiceSelecionada = selecionadas
            .indexWhere((selecionada) => selecionada.id == opcao.id);
        if (opcao.fluxoComposicao) {
          final copia = ModeloOpcoesPacotes.fromMap(opcao.toMap());
          ComposicaoVenda.iniciar(copia, indiceSelecionada < 0 ? null : selecionadas[indiceSelecionada]);
          if (indiceSelecionada < 0) {
            selecionadas.add(copia);
          } else {
            selecionadas[indiceSelecionada] = copia;
          }
        } else if (indiceSelecionada < 0) {
          final copia = ModeloOpcoesPacotes.fromMap(opcao.toMap());
          copia.dados = _ehMontagemCardapio(copia)
              ? MontagemCardapio.iniciar(copia.dados ?? [])
              : [];
          selecionadas.add(copia);
        } else if (opcao.ehCategoriaOpcoes) {
          selecionadas[indiceSelecionada] =
              ModeloOpcoesPacotes.fromMap(opcao.toMap())
                ..dados = selecionadas[indiceSelecionada].dados;
        } else if (_modeloRecorrente && _ehMontagemCardapio(opcao)) {
          final salva = selecionadas[indiceSelecionada];
          final mesclada = ModeloOpcoesPacotes.fromMap(opcao.toMap());
          mesclada.dados = MontagemCardapio.iniciar(
            opcao.dados ?? [],
            salvos: salva.dados,
            novosComoNormal: true,
          );
          selecionadas[indiceSelecionada] = mesclada;
        } else if (_ehMontagemCardapio(opcao)) {
          final salva = selecionadas[indiceSelecionada];
          salva.dados = (salva.dados ?? []).map((dado) {
            final atual = (opcao.dados ?? [])
                .where((item) => item.id == dado.id)
                .firstOrNull;
            return ModeloDadosOpcoesPacotes.fromMap({
              ...dado.toMap(),
              if (atual?.valorAdicionalMais != null)
                'valorAdicionalMais': atual!.valorAdicionalMais,
              if (atual != null && atual.permissoesMontagemCardapio.isNotEmpty)
                'permissoesMontagemCardapio': atual.permissoesMontagemCardapio,
            });
          }).toList();
        }
      }
      final correcaoEmbalagemSeparada =
          _normalizarEmbalagensSeparadas(selecionadas);
      produto.opcoesPacotesListaFinal = selecionadas;
      produto.composicaoTemPrecoProprio = _catalogo!.habilValorKit == 'Sim';
      for (final adicional in produto.retornarDadosPorID([7], false, '0')) {
        adicional.quantidade ??= 1;
      }
      cardapio.limiteSaborBordaSelecionado =
          math.max(1, original.limiteSaboresBorda ?? _dadosOriginais(6).length);
      produto.quantidade = (original.quantidade ?? 1).toInt();
      produto.valorVendaOriginal =
          pizza ? _valorTamanhoOriginal : _valor(_catalogo!.valorVenda);
      produto.calcularValorVenda(false, '0');
      // Aplica apenas a diferenca da edicao, sem cobrar a montagem duas vezes.
      _composicaoInicial = produto.valorVenda;
      _correcaoEmbalagemSeparadaInicial =
          _deveCorrigirEmbalagemSeparada(correcaoEmbalagemSeparada)
              ? correcaoEmbalagemSeparada
              : 0;
      final bordasOriginais = (original.opcoesPacotesListaFinal ?? [])
          .where((o) => o.id == 6)
          .firstOrNull;
      if (pizza && bordasOriginais != null) {
        _composicaoInicial += ValoresPizza.subtotal(original, bordasOriginais) -
            produto.calcularPrecoBorda();
      }
      _assinaturaInicial = _assinatura();
    } catch (error, stackTrace) {
      developer.log('Falha ao carregar produto ${original.id} para edição.',
          name: 'EdicaoProdutoCarrinho', error: error, stackTrace: stackTrace);
      erro = 'Não foi possível carregar as opções do produto. Tente novamente.';
    } finally {
      if (!_descartado) {
        carregando = false;
        notifyListeners();
      }
    }
  }

  String? selecionarSabor(Modelowordprodutos sabor) {
    final selecionado =
        cardapio.saboresPizzaSelecionados.any((s) => s.id == sabor.id);
    if (!selecionado &&
        cardapio.saboresPizzaSelecionados.length >=
            (int.tryParse(cardapio.tamanhosPizza!.saboreslimite) ?? 1)) {
      return 'Limite de sabores atingido. Desmarque um sabor para trocar.';
    }
    cardapio.selecionarSaborPizza(sabor);
    produto.valorVendaOriginal = saboresAlterados
        ? cardapio.calcularPrecoPizza()
        : _valorTamanhoOriginal;
    produto.calcularValorVenda(false, '0');
    notifyListeners();
    return null;
  }

  bool selecionarTamanhoPizza(ModeloTamanhosPizza tamanho) {
    if (cardapio.tamanhosPizza?.id == tamanho.id) return false;
    cardapio.tamanhosPizza = tamanho;
    produto.valorVendaOriginal = cardapio.saboresPizzaSelecionados.isEmpty
        ? 0
        : cardapio.calcularPrecoPizza();
    produto.calcularValorVenda(false, '0');
    notifyListeners();
    return true;
  }

  void selecionarLimiteBorda(int limite) {
    if (limite < produto.retornarDadosPorID([6], false, '0').length) return;
    cardapio.limiteSaborBordaSelecionado = limite;
    produto.calcularValorVenda(false, '0');
    notifyListeners();
  }

  String? validar({
    bool validarSaboresPizza = true,
    bool Function(int idOpcao)? validarOpcao,
  }) {
    if (produto.composicao != null && (validarOpcao?.call(2) ?? true)) {
      final erro = produto.validarOpcoesVenda(opcoes);
      if (erro != null) return erro;
    }
    if (pizza &&
        validarSaboresPizza &&
        cardapio.saboresPizzaSelecionados.isEmpty) {
      return 'Selecione pelo menos um sabor de pizza.';
    }
    for (final opcao in opcoes) {
      if (validarOpcao != null && !validarOpcao(opcao.id)) continue;
      if (opcao.ehCategoriaOpcoes) {
        final selecionada = ModeloOpcoesPacotes.fromMap(opcao.toMap())
          ..dados = produto.retornarDadosPorID([opcao.id], false, '0');
        final erro = selecionada.validarOpcoes();
        if (erro != null) return erro;
      }
      if ((opcao.obrigatorio || opcao.id == 4 || opcao.id == 11) &&
          (opcao.dados?.isNotEmpty ?? false) &&
          produto.retornarDadosPorID([opcao.id], false, '0').isEmpty) {
        return 'Confira a seleção: ${opcao.titulo}.';
      }
    }
    return null;
  }

  Future<Modelowordprodutos> concluir({
    bool validarSaboresPizza = true,
    bool Function(int idOpcao)? validarOpcao,
  }) async {
    if (carregando || erro != null) {
      throw StateError('As opções do produto ainda não foram carregadas.');
    }
    final erroValidacao = validar(
      validarSaboresPizza: validarSaboresPizza,
      validarOpcao: validarOpcao,
    );
    if (erroValidacao != null) throw StateError(erroValidacao);
    final resultado = Modelowordprodutos.fromMap(original.toMap());
    final montagem = <ModeloOpcoesPacotes>[];
    if (pizza) {
      if (saboresAlterados) {
        final saborPrincipal = Modelowordprodutos.fromMap(
            cardapio.saboresPizzaSelecionados.first.toMap());
        final primeiro = await servico.listarPorId(
          saborPrincipal.id,
          idTamanho,
          modeloRecorrente: _modeloRecorrente,
        );
        if (primeiro == null) throw StateError('Produto indisponível.');
        resultado
          ..id = primeiro.id
          ..hashprodutos = primeiro.hashprodutos
          ..nome = primeiro.nome
          ..codigo = primeiro.codigo
          ..categoria = primeiro.categoria
          ..nomeCategoria = primeiro.nomeCategoria
          ..imprimirCodigoProdutoPreparo = primeiro.imprimirCodigoProdutoPreparo
          ..destinoDeImpressao = primeiro.destinoDeImpressao
          ..habilsepardelivery = primeiro.habilsepardelivery
          ..habilItensRetirada = primeiro.habilItensRetirada
          ..ingredientes = primeiro.ingredientes
          ..tamanhosPizza = saborPrincipal.tamanhosPizza
          ..foto = primeiro.foto;
      }
      montagem.add(ModeloOpcoesPacotes(
        id: 9,
        titulo: 'Tamanho Pizza',
        obrigatorio: false,
        dados: [
          ModeloDadosOpcoesPacotes(
            id: idTamanho,
            nome: cardapio.tamanhosPizza!.nomedotamanho,
            valor: produto.valorVendaOriginal.toStringAsFixed(2),
          )
        ],
      ));
      final sabores = cardapio.saboresPizzaSelecionados;
      montagem.add(ModeloOpcoesPacotes(
        id: 10,
        titulo: 'Sabores Pizza (${sabores.length})',
        obrigatorio: false,
        dados: saboresAlterados
            ? cardapio.saboresParaCarrinho()
            : _saboresOriginais,
      ));
    }
    montagem.addAll(produto.opcoesParaCarrinho(catalogo: opcoes));
    if (observacao.trim().isNotEmpty) {
      montagem.add(montarGrupoObservacaoProduto(observacao));
    }
    observacao = normalizarObservacaoProduto(observacao);
    resultado
      ..opcoesPacotes = _catalogoSemMarcacoes(opcoes)
      ..opcoesPacotesListaFinal =
          montagem.map((o) => ModeloOpcoesPacotes.fromMap(o.toMap())).toList()
      ..quantidade = quantidade
      ..observacao = observacao
      ..valorVenda = valorUnitario.toStringAsFixed(2)
      ..valorTotalVendas = total.toStringAsFixed(2)
      ..limiteSaboresBorda = cardapio.limiteSaborBordaSelecionado;
    return resultado;
  }

  List<ModeloOpcoesPacotes> _catalogoSemMarcacoes(
      List<ModeloOpcoesPacotes> opcoes) {
    return opcoes.map(_opcaoSemMarcacoes).toList();
  }

  ModeloOpcoesPacotes _opcaoSemMarcacoes(ModeloOpcoesPacotes opcao) {
    final copia = ModeloOpcoesPacotes.fromMap(opcao.toMap());
    for (final dado in copia.dados ?? <ModeloDadosOpcoesPacotes>[]) {
      dado.estaSelecionado = false;
      dado.excluir = false;
    }
    copia.opcoesPacote = copia.opcoesPacote?.map(_opcaoSemMarcacoes).toList();
    copia.produtos = copia.produtos?.map((produto) {
      final copiaProduto = Modelowordprodutos.fromMap(produto.toMap());
      copiaProduto.opcoesPacotes = copiaProduto.opcoesPacotes == null
          ? null
          : _catalogoSemMarcacoes(copiaProduto.opcoesPacotes!);
      return copiaProduto;
    }).toList();
    return copia;
  }

  @override
  void dispose() {
    _descartado = true;
    produto.dispose();
    cardapio.dispose();
    pesquisa.dispose();
    super.dispose();
  }
}
