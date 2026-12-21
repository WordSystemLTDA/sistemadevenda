import 'package:app/src/essencial/diagnosticos/registrador_diagnostico.dart';
import 'package:app/src/essencial/widgets/descricao_etapa.dart';
import 'package:app/src/essencial/widgets/visual_atendimento.dart';
import 'package:app/src/essencial/widgets/foto_produto.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_dados_opcoes_pacotes.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_opcoes_pacotes.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_produto.dart';
import 'package:app/src/modulos/cardapio/modelos/contexto_carrinho.dart';
import 'package:app/src/modulos/cardapio/modelos/montagem_ingrediente_cardapio.dart';
import 'package:app/src/modulos/cardapio/modelos/observacao_produto.dart';
import 'package:app/src/modulos/cardapio/paginas/widgets/lista_bordas.dart';
import 'package:app/src/modulos/cardapio/provedores/provedor_cardapio.dart';
import 'package:app/src/modulos/cardapio/provedores/provedor_carrinho.dart';
import 'package:app/src/modulos/cardapio/paginas/widgets/sugestoes_observacao.dart';
import 'package:app/src/modulos/cardapio/uteis/montagem_cardapio.dart';
import 'package:app/src/modulos/produto/paginas/widgets/card_kit.dart';
import 'package:app/src/modulos/produto/paginas/widgets/composicao_produto.dart';
import 'package:app/src/modulos/produto/uteis/composicao_venda.dart';
import 'package:app/src/modulos/produto/paginas/widgets/botao_acao_pedido.dart';
import 'package:app/src/modulos/produto/paginas/widgets/card_opcoes_pacotes.dart';
import 'package:app/src/modulos/produto/paginas/widgets/etapa_montagem_cardapio.dart';
import 'package:app/src/modulos/produto/provedores/provedor_produto.dart';
import 'package:app/src/modulos/produto/servicos/servico_produto.dart';
import 'package:brasil_fields/brasil_fields.dart';
import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';

enum _FiltroComplementos { todos, adicionais, retirada }

class PaginaProduto extends StatefulWidget {
  final Modelowordprodutos produto;
  final double? valorVenda;
  final bool editar;
  final bool montagemPizza;
  final bool detalhesJaCarregados;
  final bool temEtapaBordasAnterior;
  final int? indexProduto;
  final Function(Modelowordprodutos produto)? inserirEmItensRecorrentes;
  final bool modeloRecorrente;

  const PaginaProduto({
    super.key,
    required this.produto,
    this.valorVenda,
    this.editar = false,
    this.montagemPizza = false,
    this.detalhesJaCarregados = false,
    this.temEtapaBordasAnterior = false,
    this.indexProduto,
    this.inserirEmItensRecorrentes,
    this.modeloRecorrente = false,
  });

  @override
  State<PaginaProduto> createState() => _PaginaProdutoState();
}

class _PaginaProdutoState extends State<PaginaProduto>
    with SingleTickerProviderStateMixin {
  final ProvedorCarrinho carrinhoProvedor = Modular.get<ProvedorCarrinho>();
  final ProvedorProduto _provedorProduto = Modular.get<ProvedorProduto>();
  final ProvedorCardapio provedorCardapio = Modular.get<ProvedorCardapio>();
  late final ContextoCarrinho? _contextoPedido;

  Modelowordprodutos? itemProduto;
  bool carregando = false;
  bool _carregamentoInicialConcluido = false;
  String? erroConsulta;
  TextEditingController obsController = TextEditingController();
  final TextEditingController _pesquisaOpcoesController =
      TextEditingController();
  final TextEditingController _pesquisaMontagemController =
      TextEditingController();
  final _focoObservacao = FocusNode();
  _FiltroComplementos _filtroComplementos = _FiltroComplementos.todos;
  bool _montagemConfirmada = false;
  bool _montagemJaConfirmada = false;
  ModeloDadosOpcoesPacotes? _itemTrocaCardapio;
  ModeloDadosOpcoesPacotes? _destinoTrocaCardapio;
  String? _tipoDestinoTrocaCardapio;
  int _quantidadeTrocaCardapio = 1;
  int _indiceEtapa = 0;
  bool _trocandoEtapa = false;
  late final AnimationController _animacaoEtapa;

  String get _fotoProduto => FotoProduto.temFoto(itemProduto?.foto)
      ? itemProduto!.foto
      : widget.produto.foto;

  String get _valorEmbalagemSeparada =>
      (double.tryParse(provedorCardapio.configBigchef?.valorembalagemseparada
                      .replaceAll(',', '.') ??
                  '') ??
              0)
          .toStringAsFixed(2);

  @override
  void initState() {
    super.initState();
    _contextoPedido = carrinhoProvedor.contexto;
    _animacaoEtapa = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
      value: 1,
    );
    if (widget.editar) obsController.text = widget.produto.observacao ?? '';
    _pesquisaOpcoesController.addListener(_atualizarPesquisaOpcoes);
    if (widget.montagemPizza && !widget.temEtapaBordasAnterior) {
      provedorCardapio.garantirConfigBigChef().catchError((_) {});
    }

    if (widget.editar == false) {
      itemProduto = widget.produto;
      _prepararProdutoParaExibicao(widget.produto);
      if (widget.detalhesJaCarregados) {
        _carregamentoInicialConcluido = true;
      } else {
        listar(forcar: true);
      }
    } else {
      itemProduto = widget.produto;
      _carregamentoInicialConcluido = true;
      _montagemConfirmada = true;
      _montagemJaConfirmada = true;
      _provedorProduto.opcoesPacotesListaFinal =
          widget.produto.opcoesPacotesListaFinal ?? [];
      _provedorProduto.valorVenda = double.parse(widget.produto.valorVenda);
      _provedorProduto.valorVendaOriginal =
          double.parse(widget.produto.valorVenda);
      _provedorProduto.calcularValorVenda(false, '0');
    }
  }

  void _prepararProdutoParaExibicao(Modelowordprodutos produto) {
    itemProduto = produto;
    _provedorProduto.composicaoTemPrecoProprio = produto.habilValorKit == 'Sim';
    _provedorProduto.quantidade = 1;
    final valor = widget.valorVenda ?? double.tryParse(produto.valorVenda) ?? 0;
    final bordasSelecionadas = widget.montagemPizza
        ? _grupoBordasSelecionadas(_provedorProduto.opcoesPacotesListaFinal) ??
            _grupoBordasSelecionadas(produto.opcoesPacotesListaFinal ?? [])
        : null;
    final opcoesIniciais = _opcoesIniciaisProduto(produto);
    _preservarBordasSelecionadas(opcoesIniciais, bordasSelecionadas);
    _provedorProduto.valorVenda = valor;
    _provedorProduto.valorVendaOriginal = _provedorProduto.valorVenda;
    _provedorProduto.definirOpcoesPacotesListaFinal(
      opcoesIniciais,
      notificar: false,
    );
    _provedorProduto.calcularValorVenda(false, '0', notificar: false);
  }

  List<ModeloOpcoesPacotes> _opcoesIniciaisProduto(
    Modelowordprodutos produto,
  ) {
    return [
      for (final opcao in produto.opcoesPacotes ?? <ModeloOpcoesPacotes>[])
        ModeloOpcoesPacotes.fromMap(opcao.toMap())
    ].map((e) {
      if (_grupoMontagemCardapio(e)) {
        final salvos = widget.produto.opcoesPacotesListaFinal
            ?.where(_grupoMontagemCardapio)
            .firstOrNull
            ?.dados;
        e.dados = MontagemCardapio.iniciar(e.dados ?? [], salvos: salvos);
        return e;
      }

      if (e.fluxoComposicao) {
        ComposicaoVenda.iniciar(e, widget.produto.opcoesPacotesListaFinal?.where((grupo) => grupo.fluxoComposicao).firstOrNull);
        return e;
      }

      if (e.id == 2) {
        e.produtos = e.produtos?.map((produto) {
          produto.opcoesPacotes = produto.opcoesPacotes?.map((opcao) {
            if (opcao.id == 1 || opcao.id == 5 || opcao.id == 13) {
              opcao.dados = (opcao.dados ?? [])
                  .where((element) => element.estaSelecionado == true)
                  .toList();
              return opcao;
            }
            opcao.dados = [];
            return opcao;
          }).toList();
          return produto;
        }).toList();

        return e;
      }

      if (e.id == 1 || e.id == 5 || e.id == 13) {
        e.dados = (e.dados ?? [])
            .where((element) => element.estaSelecionado == true)
            .toList();
        return e;
      }

      e.dados = [];
      return e;
    }).toList();
  }

  ModeloOpcoesPacotes? _grupoBordasSelecionadas(
    List<ModeloOpcoesPacotes> opcoes,
  ) {
    final bordas = opcoes.where((opcao) => opcao.id == 6).firstOrNull;
    if (bordas == null || (bordas.dados?.isNotEmpty ?? false) == false) {
      return null;
    }
    return ModeloOpcoesPacotes.fromMap(bordas.toMap());
  }

  void _preservarBordasSelecionadas(
    List<ModeloOpcoesPacotes> opcoes,
    ModeloOpcoesPacotes? bordasSelecionadas,
  ) {
    if (bordasSelecionadas == null) return;

    final index = opcoes.indexWhere((opcao) => opcao.id == 6);
    if (index < 0) {
      opcoes.add(bordasSelecionadas);
      return;
    }

    opcoes[index] = bordasSelecionadas;
  }

  @override
  void dispose() {
    _animacaoEtapa.dispose();
    _pesquisaOpcoesController.removeListener(_atualizarPesquisaOpcoes);
    _pesquisaOpcoesController.dispose();
    _pesquisaMontagemController.dispose();
    obsController.dispose();
    _focoObservacao.dispose();
    super.dispose();
  }

  void _atualizarPesquisaOpcoes() {
    if (mounted) setState(() {});
  }

  Future<void> listar({bool forcar = false}) async {
    if (carregando && !forcar) return;
    setState(() {
      carregando = true;
      erroConsulta = null;
    });

    var inicioServico = Modular.get<ServicoProduto>();
    final idTamanhoPizza =
        widget.montagemPizza ? provedorCardapio.tamanhosPizza?.id ?? '0' : '0';
    await inicioServico
        .listarPorId(
      widget.produto.id,
      idTamanhoPizza,
      modeloRecorrente: widget.modeloRecorrente,
    )
        .then((value) {
      if (!mounted) return;
      itemProduto = value;
      if (value != null) {
        if (!_idCardapioValido(value.idCategoriaCardapio) &&
            _idCardapioValido(widget.produto.idCategoriaCardapio)) {
          value.idCategoriaCardapio = widget.produto.idCategoriaCardapio;
        }
        if (_idCardapioValido(value.idCategoriaCardapio) &&
            !(value.opcoesPacotes?.any(_grupoMontagemCardapio) ?? false)) {
          itemProduto = null;
          throw StateError('Os ingredientes do cardápio não foram carregados.');
        }
        if (widget.valorVenda == null) {
          _provedorProduto.composicaoTemPrecoProprio = value.habilValorKit == 'Sim';
          final bordasSelecionadas = widget.montagemPizza
              ? _grupoBordasSelecionadas(
                      _provedorProduto.opcoesPacotesListaFinal) ??
                  _grupoBordasSelecionadas(
                      widget.produto.opcoesPacotesListaFinal ?? [])
              : null;
          final opcoesIniciais = _opcoesIniciaisProduto(value);
          _preservarBordasSelecionadas(opcoesIniciais, bordasSelecionadas);
          _provedorProduto.opcoesPacotesListaFinal = opcoesIniciais;

          _provedorProduto.valorVenda = double.parse(value.valorVenda);
          _provedorProduto.valorVendaOriginal = double.parse(value.valorVenda);
          _provedorProduto.calcularValorVenda(false, '0');
        }
      }
    }).catchError((Object erro) {
      if (mounted) {
        setState(() {
          itemProduto = null;
          erroConsulta = 'Não foi possível carregar o produto.';
        });
      }
    }).whenComplete(() {
      if (mounted) {
        setState(() {
          carregando = false;
          _carregamentoInicialConcluido = true;
        });
      }
    });
  }

  Future<void> inserirNoCarrinho() async {
    if (carregando || itemProduto == null) return;
    if (widget.inserirEmItensRecorrentes == null &&
        (_contextoPedido == null ||
            !identical(_contextoPedido, carrinhoProvedor.contexto))) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('O atendimento mudou. Abra o produto novamente.'),
      ));
      return;
    }
    final erroOpcoes =
        _provedorProduto.validarOpcoesVenda(itemProduto!.opcoesPacotes ?? []);
    if (erroOpcoes != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(erroOpcoes)));
      return;
    }

    if (widget.montagemPizza &&
        (provedorCardapio.tamanhosPizza == null ||
            provedorCardapio.saboresPizzaSelecionados.isEmpty)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text(
            'Selecione o tamanho e os sabores da pizza antes de continuar.'),
      ));
      return;
    }

    if ((itemProduto?.opcoesPacotes?.where((element) => element.id == 4) ?? [])
            .isNotEmpty &&
        _provedorProduto.retornarDadosPorID([4], false, '0').isEmpty) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Selecione um tamanho antes de continuar.'),
        showCloseIcon: true,
      ));

      return;
    }

    if ((itemProduto?.opcoesPacotes?.where((element) => element.id == 11) ?? [])
            .isNotEmpty &&
        _provedorProduto.retornarDadosPorID([11], false, '0').isEmpty) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Selecione um sabor antes de continuar.'),
        showCloseIcon: true,
      ));

      return;
    }

    FocusManager.instance.primaryFocus?.unfocus();

    setState(() => carregando = true);
    try {
      await _salvarNoCarrinho(normalizarObservacaoProduto(obsController.text));
    } catch (erro, pilha) {
      log('Falha ao gravar o produto no carrinho',
          name: 'carrinho.produto', error: erro, stackTrace: pilha);
      _mostrarFalhaCarrinho(
          'Não foi possível salvar o produto neste aparelho. Tente novamente.');
    } finally {
      if (mounted) setState(() => carregando = false);
    }
  }

  Future<void> _salvarNoCarrinho(String observacao) async {
    if (widget.montagemPizza && provedorCardapio.tamanhosPizza != null) {
      _provedorProduto.opcoesPacotesListaFinal
          .removeWhere((opcao) => opcao.id == 9 || opcao.id == 10);
      _provedorProduto.opcoesPacotesListaFinal.insert(
        0,
        ModeloOpcoesPacotes(
          id: 9,
          titulo: 'Tamanho Pizza',
          obrigatorio: false,
          dados: [
            ModeloDadosOpcoesPacotes(
              id: provedorCardapio.tamanhosPizza!.id,
              nome: provedorCardapio.tamanhosPizza!.nomedotamanho,
              valor: provedorCardapio.calcularPrecoPizza().toStringAsFixed(2),
            )
          ],
        ),
      );

      _provedorProduto.opcoesPacotesListaFinal.insert(
        1,
        ModeloOpcoesPacotes(
            id: 10,
            titulo:
                'Sabores Pizza (${provedorCardapio.saboresPizzaSelecionados.length})',
            obrigatorio: false,
            dados: provedorCardapio.saboresParaCarrinho()),
      );
    }

    itemProduto!.quantidade = _provedorProduto.quantidade.toDouble();
    if (widget.montagemPizza) {
      itemProduto!.limiteSaboresBorda =
          provedorCardapio.limiteSaborBordaSelecionado;
    }
    itemProduto!.valorVenda = _provedorProduto.valorVenda.toStringAsFixed(2);
    itemProduto!.observacao = observacao;

    _provedorProduto.opcoesPacotesListaFinal
        .removeWhere(grupoObservacaoProduto);
    if (observacao.isNotEmpty) {
      _provedorProduto.opcoesPacotesListaFinal.insert(
        _provedorProduto.opcoesPacotesListaFinal.length,
        montarGrupoObservacaoProduto(observacao),
      );
    }

    itemProduto!.opcoesPacotesListaFinal = _provedorProduto.opcoesParaCarrinho(
        catalogo: itemProduto!.opcoesPacotes ?? []);

    if (widget.inserirEmItensRecorrentes != null) {
      widget.inserirEmItensRecorrentes!(itemProduto!);
      Navigator.pop(context);
      return;
    }

    final contexto = _contextoPedido!;
    final mesa = contexto.tipo == 'mesa' ? contexto.idRecurso : '0';
    final comanda = contexto.tipo == 'comanda' ? contexto.idRecurso : '0';
    bool sucesso;

    if (widget.editar) {
      sucesso = await carrinhoProvedor
          .editar(itemProduto!, widget.indexProduto!, contexto: contexto);
    } else {
      sucesso = await carrinhoProvedor.inserir(
        itemProduto!,
        provedorCardapio.tipo.nome,
        mesa,
        comanda,
        itemProduto!.valorVenda,
        '',
        itemProduto!.id,
        itemProduto!.nome,
        itemProduto!.quantidade,
        observacao,
        contextoEsperado: contexto,
      );
    }

    if (!mounted) return;
    if (sucesso) {
      if (widget.montagemPizza) {
        provedorCardapio.limiteSaborBordaSelecionado = -1;
        provedorCardapio.tamanhosPizza = null;
        provedorCardapio.saboresPizzaSelecionados = [];
      }
      _provedorProduto.resetarTudo();
      if (mounted) Navigator.pop(context);
      if (widget.temEtapaBordasAnterior) {
        if (mounted) Navigator.pop(context);
      }
      return;
    }

    log('O carrinho recusou a gravação do produto no atendimento selecionado',
        name: 'carrinho.produto', level: 1000);
    _mostrarFalhaCarrinho(
        'Confira se o atendimento está aberto e tente adicionar o produto novamente.');
  }

  void _mostrarFalhaCarrinho(String mensagem) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(mensagem), showCloseIcon: true));
  }

  bool _idCardapioValido(String? id) {
    final texto = id?.trim() ?? '';
    return texto.isNotEmpty && texto != '0' && texto.toLowerCase() != 'null';
  }

  bool _grupoMontagemCardapio(ModeloOpcoesPacotes opcoesPacote) {
    if (grupoObservacaoProduto(opcoesPacote)) return false;
    if (opcoesPacote.tipo == 8) return true;
    return (opcoesPacote.dados ?? const <ModeloDadosOpcoesPacotes>[]).any(
      (dado) =>
          dado.montagemCardapio != null ||
          _idCardapioValido(dado.idCategoriaCardapio),
    );
  }

  ModeloOpcoesPacotes? get _grupoMontagemSelecionado =>
      _provedorProduto.opcoesPacotesListaFinal
          .where(_grupoMontagemCardapio)
          .firstOrNull;

  bool get _produtoVinculadoCardapio {
    if (_idCardapioValido(itemProduto?.idCategoriaCardapio)) return true;
    return (_grupoMontagemSelecionado?.dados ??
            const <ModeloDadosOpcoesPacotes>[])
        .any((dado) => _idCardapioValido(dado.idCategoriaCardapio));
  }

  bool get _produtoTemMontagemCardapio {
    final grupo = _grupoMontagemSelecionado;
    if (grupo == null) return false;
    return _produtoVinculadoCardapio ||
        grupo.tipo == 8 ||
        (grupo.dados ?? const <ModeloDadosOpcoesPacotes>[]).any((dado) =>
            dado.montagemCardapio != null ||
            _idCardapioValido(dado.idCategoriaCardapio));
  }

  List<ModeloDadosOpcoesPacotes> get _ingredientesMontagemCardapio =>
      _grupoMontagemSelecionado?.dados ?? const <ModeloDadosOpcoesPacotes>[];

  List<ModeloDadosOpcoesPacotes> _adicionaisDisponiveisTrocaCardapio() {
    final opcoes = itemProduto?.opcoesPacotes ?? const <ModeloOpcoesPacotes>[];
    return opcoes
        .where((grupo) => grupo.id == 7 || grupo.tipo == 3)
        .expand((grupo) => grupo.dados ?? const <ModeloDadosOpcoesPacotes>[])
        .map((dado) => ModeloDadosOpcoesPacotes.fromMap(dado.toMap()))
        .toList();
  }

  void _alterarIngredienteCardapio(
    ModeloDadosOpcoesPacotes item,
    AcaoIngredienteCardapio acao,
  ) {
    final grupo = _grupoMontagemSelecionado;
    final dados = grupo?.dados;
    if (dados == null) return;
    final index = dados.indexWhere((dado) => dado.id == item.id);
    if (index < 0) return;

    final atual = dados[index];
    if (!atual.permiteMontagemCardapio(acao)) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(
              'A opção ${acao.rotulo} não está liberada para este ingrediente.'),
        ));
      return;
    }
    final montagemAtual = atual.montagemCardapio ??
        MontagemIngredienteCardapio(nomeOriginal: atual.nome);
    final montagem = montagemAtual.copyWith(
      acao: acao,
      limparDestino: acao != AcaoIngredienteCardapio.trocar,
      separado:
          acao == AcaoIngredienteCardapio.sem ? false : montagemAtual.separado,
      valorEmbalagemSeparada: acao == AcaoIngredienteCardapio.sem
          ? '0.00'
          : montagemAtual.valorEmbalagemSeparada,
    );

    setState(() {
      dados[index] = MontagemCardapio.aplicar(atual, montagem);
      _itemTrocaCardapio = null;
      _destinoTrocaCardapio = null;
      _tipoDestinoTrocaCardapio = null;
      _quantidadeTrocaCardapio = 1;
    });
    _provedorProduto.calcularValorVenda(false, '0');
  }

  Future<void> _separarIngredienteCardapio(
    ModeloDadosOpcoesPacotes item,
    bool separado,
  ) async {
    final produtoVinculadoCardapio = _produtoVinculadoCardapio;

    if (separado && produtoVinculadoCardapio) {
      try {
        await provedorCardapio.garantirConfigBigChef(
          forcarAtualizacao: true,
        );
      } catch (_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(
            content: Text(
              'Não foi possível consultar o valor da embalagem separada.',
            ),
            showCloseIcon: true,
          ));
        return;
      }

      if (!mounted) return;
      if (provedorCardapio.configBigchef == null) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(
            content: Text(
              'Não foi possível consultar o valor da embalagem separada.',
            ),
            showCloseIcon: true,
          ));
        return;
      }
    }

    final dados = _grupoMontagemSelecionado?.dados;
    if (dados == null) return;
    final index = dados.indexWhere((dado) => dado.id == item.id);
    if (index < 0) return;

    final atual = dados[index];
    final montagemAtual = atual.montagemCardapio ??
        MontagemIngredienteCardapio(nomeOriginal: atual.nome);
    if (montagemAtual.acao == AcaoIngredienteCardapio.sem) return;
    final cobrarEmbalagem = separado && produtoVinculadoCardapio;

    setState(() {
      dados[index] = MontagemCardapio.aplicar(
        atual,
        montagemAtual.copyWith(
          separado: separado,
          valorEmbalagemSeparada:
              cobrarEmbalagem ? _valorEmbalagemSeparada : '0.00',
        ),
      );
    });
    _provedorProduto.calcularValorVenda(false, '0');
  }

  void _iniciarTrocaCardapio(ModeloDadosOpcoesPacotes item) {
    if (!item.permiteMontagemCardapio(AcaoIngredienteCardapio.trocar)) {
      return;
    }
    setState(() {
      _itemTrocaCardapio = item;
      _destinoTrocaCardapio = null;
      _tipoDestinoTrocaCardapio = null;
      _quantidadeTrocaCardapio = item.montagemCardapio?.quantidadeTroca ?? 1;
      _pesquisaMontagemController.clear();
    });
  }

  void _selecionarDestinoTrocaCardapio(
    ModeloDadosOpcoesPacotes item,
    String tipo,
  ) {
    setState(() {
      _destinoTrocaCardapio = item;
      _tipoDestinoTrocaCardapio = tipo;
    });
  }

  void _confirmarTrocaCardapio() {
    final origem = _itemTrocaCardapio;
    final destino = _destinoTrocaCardapio;
    final tipo = _tipoDestinoTrocaCardapio;
    final grupo = _grupoMontagemSelecionado;
    final dados = grupo?.dados;
    if (origem == null || destino == null || tipo == null || dados == null) {
      return;
    }

    final erro = MontagemCardapio.validarTroca(
      dados,
      origem.id,
      destino.id,
      tipo,
    );
    if (erro != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(erro)));
      return;
    }

    final index = dados.indexWhere((dado) => dado.id == origem.id);
    if (index < 0) return;
    final atual = dados[index];
    if (!atual.permiteMontagemCardapio(AcaoIngredienteCardapio.trocar)) {
      return;
    }
    final montagemAtual = atual.montagemCardapio ??
        MontagemIngredienteCardapio(nomeOriginal: atual.nome);
    final nomeDestino = destino.montagemCardapio?.nomeOriginal ?? destino.nome;

    setState(() {
      dados[index] = MontagemCardapio.aplicar(
        atual,
        montagemAtual.copyWith(
          acao: AcaoIngredienteCardapio.trocar,
          destinoId: destino.id,
          destinoNome: nomeDestino,
          destinoTipo: tipo,
          quantidadeTroca: _quantidadeTrocaCardapio,
        ),
      );
      _itemTrocaCardapio = null;
      _destinoTrocaCardapio = null;
      _tipoDestinoTrocaCardapio = null;
      _quantidadeTrocaCardapio = 1;
      _pesquisaMontagemController.clear();
    });
    _provedorProduto.calcularValorVenda(false, '0');
  }

  void _restaurarMontagemCardapio() {
    final grupo = _grupoMontagemSelecionado;
    if (grupo == null) return;
    setState(() {
      grupo.dados = MontagemCardapio.iniciar(grupo.dados ?? []);
      _itemTrocaCardapio = null;
      _destinoTrocaCardapio = null;
      _tipoDestinoTrocaCardapio = null;
      _quantidadeTrocaCardapio = 1;
      _pesquisaMontagemController.clear();
    });
    _provedorProduto.calcularValorVenda(false, '0');
  }

  void _confirmarMontagemCardapio() {
    setState(() {
      _montagemConfirmada = true;
      _montagemJaConfirmada = true;
      _itemTrocaCardapio = null;
      _destinoTrocaCardapio = null;
      _tipoDestinoTrocaCardapio = null;
      _quantidadeTrocaCardapio = 1;
      _pesquisaMontagemController.clear();
    });
    final etapas = _etapasProduto;
    if (_indiceEtapa + 1 < etapas.length) _trocarEtapa(_indiceEtapa + 1);
  }

  void _voltarMontagemCardapio() {
    if (_itemTrocaCardapio != null) {
      setState(() {
        _itemTrocaCardapio = null;
        _destinoTrocaCardapio = null;
        _tipoDestinoTrocaCardapio = null;
        _quantidadeTrocaCardapio = 1;
        _pesquisaMontagemController.clear();
      });
      return;
    }
    if (_etapasProduto.isNotEmpty && _indiceEtapa > 0) {
      _trocarEtapa(_indiceEtapa - 1);
      return;
    }
    if (_montagemJaConfirmada && _etapasProduto.isEmpty) {
      setState(() => _montagemConfirmada = true);
      return;
    }
    Navigator.pop(context);
  }

  int get _quantidadeAdicionaisSelecionados {
    return _provedorProduto.retornarDadosPorID([7], false, '0').fold<int>(0,
        (total, adicional) {
      return total + (adicional.quantidade ?? 1);
    });
  }

  bool _grupoComplemento(ModeloOpcoesPacotes opcoesPacote) =>
      !_grupoMontagemCardapio(opcoesPacote) &&
      (opcoesPacote.id == 7 || opcoesPacote.id == 8);

  List<ModeloOpcoesPacotes> get _etapasProduto {
    if (widget.editar) return const [];
    final opcoes = itemProduto?.opcoesPacotes ?? const <ModeloOpcoesPacotes>[];
    final configuraveis = opcoes.where((grupo) => ModeloOpcoesPacotes.idsEtapasVenda.contains(grupo.id));
    final temOrdem = configuraveis.isNotEmpty && configuraveis.every((grupo) => grupo.ordemEtapa != null);
    if (!temOrdem &&
        (widget.montagemPizza ||
            _produtoTemMontagemCardapio ||
            !opcoes.any(
                (grupo) => grupo.id == 4 || grupo.id == 5 || grupo.id == 13 || grupo.ehSabores))) {
      return const [];
    }
    final etapas = opcoes
        .where((grupo) =>
            (grupo.id != 6 || (temOrdem && !widget.temEtapaBordasAnterior)) &&
            !grupoObservacaoProduto(grupo) &&
            (temOrdem || !_grupoMontagemCardapio(grupo)) &&
            ((grupo.ehCategoriaOpcoes && grupo.obrigatorio) ||
                (grupo.dados?.isNotEmpty ?? false) ||
                (grupo.produtos?.isNotEmpty ?? false)))
        .toList();
    if (temOrdem) {
      final ordenadas = etapas
          .where((grupo) => grupo.ordemEtapa != null)
          .toList()
        ..sort((a, b) => a.ordemEtapa!.compareTo(b.ordemEtapa!));
      var indice = 0;
      return [
        for (final grupo in etapas)
          grupo.ordemEtapa == null ? grupo : ordenadas[indice++]
      ];
    }
    const ordem = [4, 11, 1, 2, 5, 13, 7, 8];
    int prioridade(ModeloOpcoesPacotes grupo) {
      if (grupo.ordemEtapa case final ordemEmpresa?) return 4 + ordemEmpresa;
      final index = ordem.indexOf(grupo.id);
      return index < 0 ? ordem.length : index;
    }

    etapas.sort((a, b) => prioridade(a).compareTo(prioridade(b)));
    return etapas.length > 1 ? etapas : const [];
  }

  String _nomeEtapa(ModeloOpcoesPacotes grupo) =>
      grupo.tituloEtapa ??
      switch (grupo.id) {
        4 => 'Tamanho',
        5 => 'Acompanhamentos',
        13 => 'Opções',
        7 => 'Adicionais',
        8 => 'Itens para retirar',
        11 => 'Sabor',
        1 => 'Cortesia',
        2 => 'Combo',
        _ => grupo.titulo,
      };

  bool _validarEtapa(ModeloOpcoesPacotes grupo) {
    if (grupo.id == 6) {
      final bordas =
          _grupoBordasSelecionadas(_provedorProduto.opcoesPacotesListaFinal);
      if (bordas != null &&
          _provedorProduto.bordaPrecisaSelecionarQuantidade(bordas)) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Selecione a quantidade de sabores da borda primeiro.'),
        ));
        return false;
      }
    }
    final erro = grupo.validarSelecao(_provedorProduto.retornarDadosPorID([grupo.id], false, '0'));
    if (erro != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(erro)));
      return false;
    }
    final obrigatorio = grupo.obrigatorio || grupo.id == 4 || grupo.id == 11;
    if (!obrigatorio ||
        (grupo.produtos?.isNotEmpty ?? false) ||
        _provedorProduto
            .retornarDadosPorID([grupo.id], false, '0').isNotEmpty) {
      return true;
    }
    final mensagem = switch (grupo.id) {
      4 => 'Selecione um tamanho antes de continuar.',
      11 => 'Selecione um sabor antes de continuar.',
      _ when grupo.tituloEtapa != null =>
        'Confira a seleção em ${grupo.tituloNaVenda}.',
      _ =>
        'Selecione uma opção de ${_nomeEtapa(grupo).toLowerCase()} antes de continuar.',
    };
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(mensagem),
        showCloseIcon: true,
      ));
    return false;
  }

  Future<void> _trocarEtapa(int indice) async {
    if (_trocandoEtapa || carregando || indice == _indiceEtapa) return;
    FocusManager.instance.primaryFocus?.unfocus();
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    setState(() {
      _indiceEtapa = indice;
      _montagemConfirmada = false;
      _trocandoEtapa = true;
      _filtroComplementos = _FiltroComplementos.todos;
      _pesquisaOpcoesController.clear();
    });
    try {
      await _animacaoEtapa.forward(from: 0).orCancel;
    } on TickerCanceled {
      return;
    } finally {
      if (mounted) setState(() => _trocandoEtapa = false);
    }
  }

  bool _mostrarGrupoOpcoes(ModeloOpcoesPacotes opcoesPacote) {
    if (_grupoMontagemCardapio(opcoesPacote)) return false;
    if (opcoesPacote.id == 6 &&
        (opcoesPacote.ordemEtapa == null || widget.temEtapaBordasAnterior)) {
      return false;
    }
    if (opcoesPacote.id == 2
        ? (opcoesPacote.produtos?.isEmpty ?? true)
        : (opcoesPacote.dados?.isEmpty ?? true)) {
      return false;
    }
    if (!_grupoComplemento(opcoesPacote)) return true;
    return switch (_filtroComplementos) {
      _FiltroComplementos.todos => true,
      _FiltroComplementos.adicionais => opcoesPacote.id == 7,
      _FiltroComplementos.retirada => opcoesPacote.id == 8,
    };
  }

  List<ModeloDadosOpcoesPacotes> _dadosFiltrados(
      ModeloOpcoesPacotes opcoesPacote) {
    final dados = opcoesPacote.dados ?? const <ModeloDadosOpcoesPacotes>[];
    if (!_grupoComplemento(opcoesPacote)) return dados;

    final pesquisa = _normalizarPesquisa(_pesquisaOpcoesController.text);
    if (pesquisa.isEmpty) return dados;

    return dados
        .where((item) => _normalizarPesquisa(item.nome).contains(pesquisa))
        .toList();
  }

  String _normalizarPesquisa(String texto) {
    const acentos = {
      'á': 'a',
      'à': 'a',
      'â': 'a',
      'ã': 'a',
      'ä': 'a',
      'é': 'e',
      'è': 'e',
      'ê': 'e',
      'ë': 'e',
      'í': 'i',
      'ì': 'i',
      'î': 'i',
      'ï': 'i',
      'ó': 'o',
      'ò': 'o',
      'ô': 'o',
      'õ': 'o',
      'ö': 'o',
      'ú': 'u',
      'ù': 'u',
      'û': 'u',
      'ü': 'u',
      'ç': 'c',
    };
    final buffer = StringBuffer();
    for (final codigo in texto.toLowerCase().runes) {
      final char = String.fromCharCode(codigo);
      buffer.write(acentos[char] ?? char);
    }
    return buffer.toString().trim();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final alturaTeclado = MediaQuery.viewInsetsOf(context).bottom;

    if (!_carregamentoInicialConcluido) {
      return Scaffold(
        backgroundColor: VisualAtendimento.fundo(context),
        appBar: AppBar(
          backgroundColor: cs.inversePrimary,
          title: Text(
            widget.produto.nome,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        body: Center(
          child: Column(
            key: const ValueKey('carregando-detalhes-produto'),
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 16),
              Text(
                'Preparando opções do produto...',
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (itemProduto == null) {
      if (carregando == false) {
        return Scaffold(
          appBar: AppBar(backgroundColor: cs.inversePrimary),
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.inventory_2_outlined,
                    size: 64, color: cs.onSurface.withValues(alpha: 0.4)),
                const SizedBox(height: 12),
                Text(erroConsulta ?? 'Produto não existe',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium),
                if (erroConsulta != null) ...[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                      onPressed: listar,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Tentar novamente')),
                ],
              ],
            ),
          ),
        );
      }

      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    return GestureDetector(
      onTap: () {
        FocusScopeNode currentFocus = FocusScope.of(context);
        if (!currentFocus.hasPrimaryFocus) {
          currentFocus.unfocus();
        }
      },
      child: AnimatedBuilder(
        animation: Listenable.merge([_provedorProduto, _focoObservacao]),
        builder: (context, _) {
          final composicao = itemProduto!.opcoesPacotes?.where((grupo) => grupo.fluxoComposicao).firstOrNull;
          if (composicao != null && _provedorProduto.composicao != null) {
            return ComposicaoProduto(
              produto: itemProduto!,
              catalogo: composicao,
              provedor: _provedorProduto,
              observacao: obsController,
              carregando: carregando,
              editando: widget.editar,
              aoConcluir: inserirNoCarrinho,
            );
          }
          final etapas = _etapasProduto;
          final emEtapas = etapas.isNotEmpty;
          final etapaAtual = emEtapas ? etapas[_indiceEtapa] : null;
          final etapaCardapio =
              etapaAtual != null && _grupoMontagemCardapio(etapaAtual);
          if (_produtoTemMontagemCardapio &&
              !_montagemConfirmada &&
              (!emEtapas || etapaCardapio)) {
            final itemTroca = _itemTrocaCardapio;
            final confirmarHabilitado = itemTroca == null
                ? _ingredientesMontagemCardapio.isNotEmpty
                : _destinoTrocaCardapio != null;
            final confirmar = itemTroca == null
                ? _confirmarMontagemCardapio
                : _confirmarTrocaCardapio;
            return PopScope(
                canPop: _itemTrocaCardapio == null && _indiceEtapa == 0,
                onPopInvokedWithResult: (didPop, _) {
                  if (!didPop) _voltarMontagemCardapio();
                },
                child: Scaffold(
                  extendBody: false,
                  backgroundColor: VisualAtendimento.fundo(context),
                  appBar: AppBar(
                    backgroundColor: cs.inversePrimary,
                    elevation: 0,
                    leading: itemTroca != null || _indiceEtapa > 0
                        ? BackButton(onPressed: _voltarMontagemCardapio)
                        : null,
                    title: Text(_grupoMontagemSelecionado?.tituloEtapa ??
                        'Montagem do produto'),
                  ),
                  bottomNavigationBar: SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                      child: BotaoAcaoPedido(
                        rotulo:
                            itemTroca == null ? 'Confirmar' : 'Confirmar troca',
                        total: _provedorProduto.valorVenda.obterReal(),
                        habilitado: confirmarHabilitado && !_trocandoEtapa,
                        onPressed: confirmar,
                      ),
                    ),
                  ),
                  body: SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                      child: itemTroca == null
                          ? EtapaMontagemCardapio(
                              nomeProduto: itemProduto!.nome,
                              foto: _fotoProduto,
                              valor: itemProduto!.valorVenda,
                              descricaoEtapa:
                                  _grupoMontagemSelecionado?.descricaoEtapa,
                              ingredientes: _ingredientesMontagemCardapio,
                              pesquisaController: _pesquisaMontagemController,
                              aoAlterar: _alterarIngredienteCardapio,
                              aoSeparar: _separarIngredienteCardapio,
                              aoTrocar: _iniciarTrocaCardapio,
                              aoRestaurar: _restaurarMontagemCardapio,
                              aoVoltar: _voltarMontagemCardapio,
                              preferenciasTodosDias: widget.modeloRecorrente,
                            )
                          : EtapaTrocaCardapio(
                              item: itemTroca,
                              ingredientes: _ingredientesMontagemCardapio,
                              adicionais: _adicionaisDisponiveisTrocaCardapio(),
                              destinoSelecionado: _destinoTrocaCardapio,
                              tipoSelecionado: _tipoDestinoTrocaCardapio,
                              quantidade: _quantidadeTrocaCardapio,
                              pesquisaController: _pesquisaMontagemController,
                              aoVoltar: _voltarMontagemCardapio,
                              aoSelecionar: _selecionarDestinoTrocaCardapio,
                              aoAlterarQuantidade: (quantidade) => setState(
                                  () => _quantidadeTrocaCardapio = quantidade),
                            ),
                    ),
                  ),
                ));
          }

          final opcoesProduto = itemProduto!.opcoesPacotes ?? [];
          final faixaPreco = (_provedorProduto
                  .retornarDadosPorID([4], false, '0').isEmpty &&
              _provedorProduto
                      .retornarDadosPorID([4], false, '0').firstOrNull ==
                  null &&
              opcoesProduto.where((element) => element.id == 4).firstOrNull !=
                  null);
          final precoExibido = faixaPreco
              ? "${double.parse(opcoesProduto.where((element) => element.id == 4).first.dados!.first.valor ?? '0').obterReal()} à ${double.parse(opcoesProduto.where((element) => element.id == 4).first.dados!.last.valor ?? '0').obterReal()}"
              : (_provedorProduto.valorVenda).obterReal();
          final total =
              (_provedorProduto.valorVenda * _provedorProduto.quantidade)
                  .obterReal();
          final quantidadeAdicionaisSelecionados =
              _quantidadeAdicionaisSelecionados;
          final temAdicionais = opcoesProduto.any(
              (opcao) => opcao.id == 7 && (opcao.dados?.isNotEmpty ?? false));
          final temRetirada = opcoesProduto.any((opcao) =>
              !_grupoMontagemCardapio(opcao) &&
              opcao.id == 8 &&
              (opcao.dados?.isNotEmpty ?? false));
          final ultimaEtapa = !emEtapas || _indiceEtapa == etapas.length - 1;
          final opcoesPagina = emEtapas ? [etapaAtual!] : opcoesProduto;
          final mostrarAdicionais =
              temAdicionais && (!emEtapas || etapaAtual?.id == 7);
          final mostrarRetirada =
              temRetirada && (!emEtapas || etapaAtual?.id == 8);

          return PopScope(
            canPop: !emEtapas || _indiceEtapa == 0,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop && emEtapas && _indiceEtapa > 0) {
                _trocarEtapa(_indiceEtapa - 1);
              }
            },
            child: Scaffold(
              extendBody: !emEtapas && alturaTeclado == 0,
              backgroundColor: VisualAtendimento.fundo(context),
              appBar: AppBar(
                backgroundColor: cs.inversePrimary,
                elevation: 0,
                leading: emEtapas && _indiceEtapa > 0
                    ? BackButton(
                        onPressed: () => _trocarEtapa(_indiceEtapa - 1),
                      )
                    : null,
                bottom: emEtapas
                    ? PreferredSize(
                        preferredSize: Size.fromHeight(
                          MediaQuery.textScalerOf(context).scale(20) + 16,
                        ),
                        child: Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      _nomeEtapa(etapaAtual!),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Text(
                                      '${_indiceEtapa + 1} de ${etapas.length}'),
                                ],
                              ),
                            ),
                            LinearProgressIndicator(
                              value: (_indiceEtapa + 1) / etapas.length,
                              minHeight: 3,
                              backgroundColor:
                                  cs.primary.withValues(alpha: 0.12),
                            ),
                          ],
                        ),
                      )
                    : null,
                title: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: cs.primaryContainer,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(Icons.fastfood_outlined,
                          size: 18, color: cs.onPrimaryContainer),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        "${itemProduto!.nome}${itemProduto!.tamanho.isNotEmpty ? ' ${itemProduto!.tamanho}' : ''}",
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w600),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              bottomNavigationBar: SafeArea(
                top: false,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(14, 8, 14, 12 + alturaTeclado),
                  child: TextFieldTapRegion(
                      child: BotaoAcaoPedido(
                    key: Key(ultimaEtapa
                        ? 'adicionar_produto_carrinho'
                        : 'avancar_etapa_produto'),
                    rotulo: !ultimaEtapa
                        ? 'Continuar'
                        : quantidadeAdicionaisSelecionados > 0
                            ? 'Adicionar ao ($quantidadeAdicionaisSelecionados)'
                            : 'Adicionar ao',
                    iconeRotulo:
                        ultimaEtapa ? Icons.shopping_cart_outlined : null,
                    rotuloSemantico: ultimaEtapa
                        ? 'Adicionar ao carrinho'
                        : 'Continuar para ${_nomeEtapa(etapas[_indiceEtapa + 1])}',
                    carregando: carregando,
                    habilitado: !_trocandoEtapa,
                    quantidade: _provedorProduto.quantidade,
                    total: total,
                    onPressed: () {
                      if (emEtapas && !_validarEtapa(etapaAtual!)) return;
                      if (ultimaEtapa) {
                        inserirNoCarrinho();
                      } else {
                        _trocarEtapa(_indiceEtapa + 1);
                      }
                    },
                  )),
                ),
              ),
              body: FadeTransition(
                opacity: _animacaoEtapa,
                child: SingleChildScrollView(
                  key: PageStorageKey(
                      'produto_${itemProduto!.id}_etapa_${etapaAtual?.id ?? 0}'),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.only(
                    bottom: emEtapas || alturaTeclado > 0
                        ? 16
                        : MediaQuery.paddingOf(context).bottom +
                            MediaQuery.textScalerOf(context).scale(88),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _ResumoProduto(
                        foto: _fotoProduto,
                        descricao: itemProduto!.descricao,
                        quantidade: _provedorProduto.quantidade,
                        precoExibido: precoExibido,
                        total: total,
                        onDiminuir: _provedorProduto.aoDiminuirQuantidade,
                        onAumentar: _provedorProduto.aoAumentarQuantidade,
                      ),
                      if (opcoesProduto.isNotEmpty) ...[
                        if (mostrarAdicionais || mostrarRetirada)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
                            child: _FiltroComplementosProduto(
                              controller: _pesquisaOpcoesController,
                              filtro: _filtroComplementos,
                              temAdicionais: mostrarAdicionais,
                              temRetirada: mostrarRetirada,
                              onFiltroAlterado: (filtro) =>
                                  setState(() => _filtroComplementos = filtro),
                            ),
                          ),
                        if (opcoesPagina.any((grupo) =>
                            grupo.id == 6 && _mostrarGrupoOpcoes(grupo))) ...[
                          const ListaBordas(),
                          const ControleMeiaBorda(),
                        ],
                        ...opcoesPagina
                            .where(_mostrarGrupoOpcoes)
                            .map((opcoesPacote) {
                          final dados = _dadosFiltrados(opcoesPacote);
                          final count = opcoesPacote.id == 2
                              ? opcoesPacote.produtos!.length
                              : dados.length;

                          return Padding(
                            padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
                            child: _SecaoProduto(
                              icon: _iconePorTipo(opcoesPacote.id),
                              titulo: opcoesPacote.tituloNaVenda,
                              regra: opcoesPacote.ehSabores && opcoesPacote.maximoSabores > 1
                                  ? opcoesPacote.regraSabores
                                  : opcoesPacote.ehCategoriaOpcoes
                                  ? (opcoesPacote.limiteOpcoes == 0 ? 'Seleção livre' : 'Escolha até ${opcoesPacote.limiteOpcoes}')
                                  : opcoesPacote.id == 1 && opcoesPacote.tituloEtapa != null
                                      ? 'Escolha até ${opcoesPacote.limiteCortesias}'
                                      : null,
                              descricao: opcoesPacote.descricaoEtapa,
                              contagem: count,
                              obrigatorio: opcoesPacote.obrigatorio || opcoesPacote.exigeAdicional,
                              child: count == 0 &&
                                      _grupoComplemento(opcoesPacote) &&
                                      _pesquisaOpcoesController.text
                                          .trim()
                                          .isNotEmpty
                                  ? const _EstadoOpcoesVazio()
                                  : ListView.builder(
                                      shrinkWrap: true,
                                      physics:
                                          const NeverScrollableScrollPhysics(),
                                      itemCount: count,
                                      padding: const EdgeInsets.only(bottom: 8),
                                      itemBuilder: (context, index) {
                                        if (opcoesPacote.id == 2) {
                                          return CardKit(
                                              item: opcoesPacote
                                                  .produtos![index]);
                                        }
                                        return CardOpcoesPacotes(
                                          opcoesPacote: opcoesPacote,
                                          item: dados[index],
                                          kit: false,
                                          idProduto: '0',
                                          aoSelecionarSaborUnico: emEtapas && !ultimaEtapa
                                              ? () {
                                                  if (_validarEtapa(opcoesPacote)) _trocarEtapa(_indiceEtapa + 1);
                                                }
                                              : null,
                                        );
                                      },
                                    ),
                            ),
                          );
                        }),
                      ],
                      if (etapaCardapio && _montagemConfirmada)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: TextButton.icon(
                            onPressed: () =>
                                setState(() => _montagemConfirmada = false),
                            icon: const Icon(Icons.edit_outlined),
                            label: const Text('Editar ingredientes'),
                          ),
                        ),
                      if (ultimaEtapa)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
                          child: _SecaoProduto(
                            icon: Icons.edit_note_rounded,
                            titulo: 'Observação do Produto',
                            contagem: null,
                            obrigatorio: false,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                TextField(
                                  key: const Key(
                                      'observacao_adicionais_produto'),
                                  controller: obsController,
                                  focusNode: _focoObservacao,
                                  minLines: 2,
                                  maxLines: 4,
                                  textCapitalization:
                                      TextCapitalization.sentences,
                                  keyboardType: TextInputType.multiline,
                                  textInputAction: TextInputAction.done,
                                  onSubmitted: (_) => _focoObservacao.unfocus(),
                                  onTapUpOutside: (_) =>
                                      _focoObservacao.unfocus(),
                                  scrollPadding:
                                      const EdgeInsets.fromLTRB(20, 20, 20, 64),
                                  decoration: InputDecoration(
                                    suffixIcon: _focoObservacao.hasFocus
                                        ? IconButton(
                                            tooltip: 'Ocultar teclado',
                                            onPressed: _focoObservacao.unfocus,
                                            icon: const Icon(
                                                Icons.keyboard_hide_outlined),
                                          )
                                        : null,
                                    alignLabelWithHint: true,
                                    hintText:
                                        "Ex.: Sem cebola, ponto da carne...",
                                    hintStyle: TextStyle(
                                      fontWeight: FontWeight.w300,
                                      color:
                                          cs.onSurface.withValues(alpha: 0.5),
                                    ),
                                    filled: true,
                                    fillColor: isDark
                                        ? Colors.white.withValues(alpha: 0.04)
                                        : cs.surface,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(12),
                                      borderSide: BorderSide(
                                        color:
                                            cs.outline.withValues(alpha: 0.3),
                                      ),
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(12),
                                      borderSide: BorderSide(
                                        color:
                                            cs.outline.withValues(alpha: 0.25),
                                      ),
                                    ),
                                    focusedBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(12),
                                      borderSide: BorderSide(
                                          color: cs.primary, width: 1.4),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                SugestoesObservacao(controller: obsController),
                                const SizedBox(height: 12),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  IconData _iconePorTipo(int? id) {
    switch (id) {
      case 1:
        return Icons.card_giftcard_rounded; // cortesia
      case 2:
        return Icons.inventory_2_outlined; // kits/combos
      case 4:
        return Icons.straighten_rounded; // tamanho
      case 5:
        return Icons.restaurant_menu_rounded; // acompanhamentos
      case 7:
        return Icons.add_circle_outline_rounded; // adicionais
      case 8:
        return Icons.remove_circle_outline_rounded; // itens para retirar
      case 11:
        return Icons.local_pizza_rounded; // sabor
      default:
        return Icons.tune_rounded;
    }
  }
}

class _FiltroComplementosProduto extends StatelessWidget {
  final TextEditingController controller;
  final _FiltroComplementos filtro;
  final bool temAdicionais;
  final bool temRetirada;
  final ValueChanged<_FiltroComplementos> onFiltroAlterado;

  const _FiltroComplementosProduto({
    required this.controller,
    required this.filtro,
    required this.temAdicionais,
    required this.temRetirada,
    required this.onFiltroAlterado,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      TextField(
        key: const ValueKey('pesquisa_opcoes_produto'),
        controller: controller,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.search_rounded),
          suffixIcon: controller.text.isEmpty
              ? null
              : IconButton(
                  key: const ValueKey('limpar_pesquisa_opcoes_produto'),
                  tooltip: 'Limpar pesquisa',
                  onPressed: controller.clear,
                  icon: const Icon(Icons.close_rounded),
                ),
          hintText: temRetirada
              ? 'Pesquisar adicional ou item'
              : 'Pesquisar adicional',
          filled: true,
          fillColor: VisualAtendimento.superficie(context),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(color: cs.outline.withValues(alpha: 0.35)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide:
                BorderSide(color: cs.outlineVariant.withValues(alpha: 0.8)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(color: cs.primary, width: 1.4),
          ),
        ),
      ),
      if (temAdicionais && temRetirada) ...[
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SegmentedButton<_FiltroComplementos>(
            showSelectedIcon: false,
            selected: {filtro},
            onSelectionChanged: (selecionado) =>
                onFiltroAlterado(selecionado.single),
            segments: const [
              ButtonSegment(
                value: _FiltroComplementos.todos,
                icon: Icon(Icons.layers_outlined),
                label: Text('Todos'),
              ),
              ButtonSegment(
                value: _FiltroComplementos.adicionais,
                icon: Icon(Icons.add_circle_outline_rounded),
                label: Text(
                  'Adicionais',
                  key: ValueKey('filtro_adicionais_produto'),
                ),
              ),
              ButtonSegment(
                value: _FiltroComplementos.retirada,
                icon: Icon(Icons.remove_circle_outline_rounded),
                label: Text(
                  'Retirada',
                  key: ValueKey('filtro_itens_retirar_produto'),
                ),
              ),
            ],
          ),
        ),
      ],
    ]);
  }
}

class _EstadoOpcoesVazio extends StatelessWidget {
  const _EstadoOpcoesVazio();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(children: [
        Icon(Icons.search_off_rounded, size: 20, color: cs.onSurfaceVariant),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'Nenhum item encontrado',
            style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
          ),
        ),
      ]),
    );
  }
}

class _ResumoProduto extends StatelessWidget {
  final String foto;
  final String descricao;
  final int quantidade;
  final String precoExibido;
  final String total;
  final VoidCallback onDiminuir;
  final VoidCallback onAumentar;

  const _ResumoProduto({
    required this.foto,
    required this.descricao,
    required this.quantidade,
    required this.precoExibido,
    required this.total,
    required this.onDiminuir,
    required this.onAumentar,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final largura = MediaQuery.sizeOf(context).width;
    final compacto = largura < 360 ||
        (largura < 520 && MediaQuery.textScalerOf(context).scale(14) > 18);
    final miniatura = FotoProduto(
      foto: foto,
      lado: compacto ? 80 : 104,
      icone: Icons.fastfood_rounded,
    );
    final contador = DecoratedBox(
      decoration: BoxDecoration(
        color: cs.primary.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(12),
      ),
      child: _StepperQuantidade(
        quantidade: quantidade,
        onDiminuir: onDiminuir,
        onAumentar: onAumentar,
      ),
    );

    Widget preco(String rotulo, String valor, Color cor) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(rotulo,
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
          Text(valor,
              style: TextStyle(
                  fontSize: 18, fontWeight: FontWeight.w700, color: cor)),
        ],
      );
    }

    final unitario = preco('Preço unit.', precoExibido, cs.onSurface);
    final subtotal = preco('Total', total, VisualAtendimento.verde(context));
    return Card(
      elevation: 0,
      color: VisualAtendimento.superficie(context),
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      shape: RoundedRectangleBorder(
        side: BorderSide(color: cs.outlineVariant, width: 0.65),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            Row(
              spacing: 14,
              children: [
                miniatura,
                if (compacto)
                  Expanded(child: unitario)
                else if (largura >= 520)
                  Expanded(
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 14,
                      runSpacing: 6,
                      children: [unitario, contador, subtotal],
                    ),
                  )
                else
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 10,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          spacing: 12,
                          runSpacing: 6,
                          children: [unitario, subtotal],
                        ),
                        contador,
                      ],
                    ),
                  ),
              ],
            ),
            if (compacto)
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 14,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [contador, subtotal],
              ),
            if (descricao.trim().isNotEmpty)
              Text(descricao.trim(),
                  style: TextStyle(
                      fontSize: 13, height: 1.4, color: cs.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}

class _StepperQuantidade extends StatelessWidget {
  final int quantidade;
  final VoidCallback onDiminuir;
  final VoidCallback onAumentar;

  const _StepperQuantidade({
    required this.quantidade,
    required this.onDiminuir,
    required this.onAumentar,
  });

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 144,
        height: 48,
        child: Row(children: [
          IconButton(
            tooltip: 'Diminuir quantidade do produto',
            onPressed: quantidade > 1 ? onDiminuir : null,
            icon: const Icon(Icons.remove_circle_outline),
          ),
          Expanded(
              child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('$quantidade',
                      style: const TextStyle(
                          fontSize: 18, fontWeight: FontWeight.w600)))),
          IconButton(
            tooltip: 'Aumentar quantidade do produto',
            onPressed: onAumentar,
            icon: Icon(Icons.add_circle_outline,
                color: VisualAtendimento.verde(context)),
          ),
        ]),
      );
}

class _SecaoProduto extends StatelessWidget {
  final IconData icon;
  final String titulo;
  final String? descricao;
  final int? contagem;
  final String? regra;
  final bool obrigatorio;
  final Widget child;

  const _SecaoProduto({
    this.regra,
    required this.icon,
    required this.titulo,
    this.descricao,
    required this.contagem,
    required this.obrigatorio,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cs = tema.colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 20, color: cs.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(titulo,
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w700)),
                if (regra case final texto?)
                  Text(texto, style: tema.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                if (obrigatorio)
                  Text('Obrigatório',
                      style: TextStyle(fontSize: 12, color: cs.error)),
              ])),
          if (contagem != null)
            Text('$contagem',
                style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
        ]),
      ),
      if (descricao case final texto?)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: DescricaoEtapa(texto: texto),
        ),
      child,
    ]);
  }
}
