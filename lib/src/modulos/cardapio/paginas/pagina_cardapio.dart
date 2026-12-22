// ignore_for_file: public_member_api_docs, sort_constructors_first
import 'package:app/src/essencial/diagnosticos/registrador_diagnostico.dart';
import 'package:app/src/essencial/widgets/visual_atendimento.dart';
import 'dart:convert';
import 'dart:async';
import 'package:app/src/essencial/api/socket/monitor_atualizacao_tela.dart';
import 'package:app/src/essencial/api/socket/eventos_catalogo.dart';
import 'package:app/src/modulos/voz/fluxo_comanda_voz.dart';
import 'package:app/src/modulos/voz/configuracao_voz.dart';

import 'package:app/src/modulos/cardapio/provedores/favoritos_produtos.dart';
import 'package:app/src/modulos/cardapio/modelos/ordenacao_produtos.dart';
import 'package:app/src/modulos/cardapio/paginas/widgets/menu_ordenacao_produtos.dart';
import 'package:app/src/essencial/sincronizacao/sincronizador.dart';
import 'package:app/src/essencial/sincronizacao/atendimentos_locais.dart';

import 'package:app/src/modulos/cardapio/modelos/modelo_categoria.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_produto.dart';
import 'package:app/src/modulos/cardapio/paginas/pagina_carrinho.dart';
import 'package:app/src/modulos/cardapio/paginas/widgets/botao_carrinho.dart';
import 'package:app/src/modulos/cardapio/paginas/widgets/tab_custom.dart';
import 'package:app/src/modulos/cardapio/provedores/provedor_cardapio.dart';
import 'package:app/src/modulos/cardapio/provedores/provedor_produtos.dart';
import 'package:app/src/modulos/cardapio/provedores/provedor_carrinho.dart';
import 'package:app/src/modulos/cardapio/servicos/servico_cardapio.dart';
import 'package:app/src/modulos/produto/paginas/pagina_produto.dart';
import 'package:app/src/modulos/produto/paginas/pagina_sabor_bordas.dart';
import 'package:app/src/modulos/produto/paginas/widgets/botao_acao_pedido.dart';
import 'package:app/src/modulos/produto/provedores/provedor_produto.dart';
import 'package:app/src/modulos/produto/servicos/servico_produto.dart';
import 'package:brasil_fields/brasil_fields.dart';

import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';

enum TipoCardapio {
  comanda,
  mesa,
  delivery,
  balcao;

  String get nome {
    switch (this) {
      case TipoCardapio.comanda:
        return 'Comanda';
      case TipoCardapio.mesa:
        return 'Mesa';
      case TipoCardapio.delivery:
        return 'Delivery';
      case TipoCardapio.balcao:
        return 'Balcão';
    }
  }

  String get nomeSimplificado {
    switch (this) {
      case TipoCardapio.comanda:
        return 'comandas';
      case TipoCardapio.mesa:
        return 'mesas';
      case TipoCardapio.delivery:
        return 'delivery';
      case TipoCardapio.balcao:
        return 'balcao';
    }
  }
}

class PaginaCardapio extends StatefulWidget {
  final TipoCardapio tipo;
  final String? id;
  final String? idComanda;
  final String? idMesa;
  final String? idCliente;
  final String? tipodeentrega;
  final String? nomeAtendimento;
  final bool retornarParaFinalizacao;
  final VoidCallback? aoConfirmarAdicao;
  final bool modeloRecorrente;
  final bool deliveryDireto;

  const PaginaCardapio({
    super.key,
    required this.tipo,
    this.id,
    this.idComanda,
    this.idMesa,
    this.idCliente,
    this.tipodeentrega,
    this.nomeAtendimento,
    this.retornarParaFinalizacao = false,
    this.aoConfirmarAdicao,
    this.modeloRecorrente = false,
    this.deliveryDireto = false,
  });

  @override
  State<PaginaCardapio> createState() => _PaginaCardapioState();
}

class _PaginaCardapioState extends State<PaginaCardapio>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  final ProvedorCardapio provedor = Modular.get<ProvedorCardapio>();
  final ProvedorCarrinho carrinhoProvedor = Modular.get<ProvedorCarrinho>();
  final ProvedorProdutos _produtosIniciais = Modular.get<ProvedorProdutos>();
  bool _iniciouProdutos = false;
  List<Modelowordprodutos>? _produtosTodos;
  Map<String, List<Modelowordprodutos>> _previasLocais = {};
  int _leituraPrevias = 0;

  TabController? _tabController;
  List<ModeloCategoria> _categorias = [];
  int indexTabBar = 0;
  bool finalizar = false;
  bool _carregandoDados = false;
  bool _abrindoPizza = false;
  bool _atualizandoCategorias = false;
  MonitorAtualizacaoTela? _monitorCatalogo;
  void _aoAlterarCatalogo() => _monitorCatalogo?.solicitar();
  bool _vozAberta = false;
  bool _gravandoVoz = false;
  Completer<void>? _paradaManualVoz;
  bool _vozDisponivel = false;
  String? _termoPesquisaVoz;
  String? _categoriaPesquisaVoz;
  int _versaoPesquisaVoz = 0;
  String? _erroCarregamento;
  final _sincronizador = Sincronizador.instancia;
  StreamSubscription<String>? _aberturas;
  List<Modelowordprodutos> _brindes = const [];
  int _leituraBrindes = 0;
  late final _favoritos = FavoritosProdutos(provedor.usuarioProvedor);
  OrdenacaoProdutos _ordem = OrdenacaoProdutos.sequencia;
  late final Future<void> _ordemInicial;

  Future<void> _carregarOrdem() async {
    final empresa = provedor.usuarioProvedor.usuario?.empresa ?? '';
    try {
      final ordem = await OrdenacaoProdutos.carregar(empresa);
      if (mounted && ordem != _ordem) setState(() => _ordem = ordem);
    } catch (erro) {
      log('Falha ao ler a ordenação do cardápio', error: erro);
    }
  }

  Future<void> _alterarOrdem(OrdenacaoProdutos ordem) async {
    await _ordemInicial;
    if (!mounted || ordem == _ordem) return;
    setState(() => _ordem = ordem);
    try {
      final empresa = provedor.usuarioProvedor.usuario?.empresa ?? '';
      if (await ordem.salvar(empresa)) return;
    } catch (erro) {
      log('Falha ao salvar a ordenação do cardápio', error: erro);
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Não foi possível salvar a ordenação para a próxima abertura.'),
      ));
    }
  }

  String? get _subtituloCabecalho {
    final nome = widget.nomeAtendimento?.trim();
    final identificadorLocal =
        widget.id?.startsWith('delivery-local:') == true ||
            nome?.toLowerCase().contains('delivery-local:') == true;
    if (widget.tipo == TipoCardapio.delivery && identificadorLocal) {
      return null;
    }
    return nome?.isNotEmpty == true ? nome : widget.tipo.nome;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ordemInicial = _carregarOrdem();
    _favoritos.carregar();
    unawaited(_carregarDisponibilidadeVoz());
    _produtosIniciais.addListener(_produtosTodosAtualizados);
    _sincronizador?.revisaoCatalogo.addListener(_catalogoSincronizado);
    if (AtendimentosLocais.local(widget.id ?? '')) {
      _aberturas = _sincronizador?.aberturasConfirmadas.listen((id) {
        if (id == widget.id) unawaited(_atualizarBrindes());
      });
    }
    EventosCatalogo.produtos.addListener(_aoAlterarCatalogo);
    _monitorCatalogo = MonitorAtualizacaoTela(
      intervalo: const Duration(seconds: 5),
      estaAtiva: () =>
          mounted &&
          // Compatibilidade com o Flutter 3.44 usado na distribuicao.
          // ignore: deprecated_member_use
          TickerMode.getNotifier(context).value &&
          ModalRoute.of(context)?.isCurrent != false,
      atualizar: _atualizarCategorias,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      listarDados();
    });
  }

  @override
  void dispose() {
    _aberturas?.cancel();
    EventosCatalogo.produtos.removeListener(_aoAlterarCatalogo);
    _monitorCatalogo?.dispose();
    final paradaVoz = _paradaManualVoz;
    if (paradaVoz != null && !paradaVoz.isCompleted) paradaVoz.complete();
    WidgetsBinding.instance.removeObserver(this);
    _favoritos.dispose();
    _sincronizador?.revisaoCatalogo.removeListener(_catalogoSincronizado);
    _tabController?.removeListener(_aoTrocarCategoria);
    _tabController?.dispose();
    _produtosIniciais.removeListener(_produtosTodosAtualizados);
    _produtosIniciais.dispose();
    if (widget.retornarParaFinalizacao) {
      carrinhoProvedor.restringirAtendimentoBloqueado();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _favoritos.carregar();
      unawaited(_carregarDisponibilidadeVoz(forcar: true));
    }
  }

  Future<void> _carregarDisponibilidadeVoz({bool forcar = false}) async {
    if (widget.modeloRecorrente) return;
    final disponivel = await ConfiguracaoVoz.carregar(provedor.usuarioProvedor,
        forcar: forcar);
    if (mounted && disponivel != _vozDisponivel) {
      setState(() => _vozDisponivel = disponivel);
    }
  }

  void _produtosTodosAtualizados() {
    final produtos = _produtosIniciais.produtosDaCategoria('0');
    if (mounted && !identical(produtos, _produtosTodos)) {
      setState(() => _produtosTodos = produtos);
    }
  }

  void _catalogoSincronizado() {
    unawaited(_carregarPreviasLocais());
    unawaited(_atualizarCategorias());
  }

  Future<void> _carregarPreviasLocais() async {
    final ids = _categorias
        .map((categoria) => categoria.id)
        .where((id) => id != '0')
        .toList();
    if (ids.isEmpty) return;
    final leitura = ++_leituraPrevias;
    try {
      final previas = await _produtosIniciais.lerPrimeirasPaginasEmCache(ids);
      if (mounted && leitura == _leituraPrevias) {
        setState(() => _previasLocais = previas);
      }
    } catch (erro, stack) {
      log('Falha ao ler produtos do cache do cardápio',
          error: erro, stackTrace: stack);
    }
  }

  List<Modelowordprodutos> _previaCategoria(ModeloCategoria categoria) {
    if (categoria.id == '0') return const [];
    final somentePersonalizados = provedor.usuarioProvedor.configbigchef
            ?.mostrarApenasProdutosAtivoVendaHabilitado ==
        true;
    bool permitido(Modelowordprodutos produto) =>
        !somentePersonalizados ||
        produto.ativarProdutoPersonalizadoNoCardapio.trim().toLowerCase() ==
            'sim';
    final locais = _previasLocais[categoria.id]?.where(permitido).toList();
    if (locais != null && locais.isNotEmpty) return locais;
    return (_produtosTodos ?? const <Modelowordprodutos>[])
        .where((produto) =>
            (categoria.produtosPromocao?.contains(produto.id) ??
                produto.categoria == categoria.id) &&
            permitido(produto))
        .take(15)
        .toList();
  }

  Future<void> _atualizarCategorias() async {
    if (!mounted || _carregandoDados || _atualizandoCategorias) return;
    _atualizandoCategorias = true;
    try {
      final novas = List<ModeloCategoria>.of(await provedor.listarCategorias());
      if (!mounted ||
          jsonEncode(novas.map((e) => e.toMap()).toList()) ==
              jsonEncode(_categorias.map((e) => e.toMap()).toList())) {
        return;
      }
      final idAtual = _categorias.isEmpty ? null : _categorias[indexTabBar].id;
      final index = novas.indexWhere((e) => e.id == idAtual);
      final anterior = _tabController;
      anterior?.removeListener(_aoTrocarCategoria);
      setState(() {
        _categorias = novas;
        indexTabBar = index < 0 ? 0 : index;
        _tabController = novas.isEmpty
            ? null
            : (TabController(
                length: novas.length, initialIndex: indexTabBar, vsync: this)
              ..addListener(_aoTrocarCategoria));
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => anterior?.dispose());
      unawaited(_carregarPreviasLocais());
    } catch (_) {
      // Preserva as categorias e a selecao em andamento durante a reconexao.
    } finally {
      _atualizandoCategorias = false;
    }
  }

  void _aoTrocarCategoria() {
    final controller = _tabController;
    if (!mounted || controller == null || indexTabBar == controller.index) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => indexTabBar = controller.index);
    final categoria = _categorias[indexTabBar];
    if ((categoria.tamanhosPizza?.isEmpty ?? true) &&
        provedor.tamanhosPizza != null) {
      provedor.tamanhosPizza = null;
    }
  }

  Future<void> _atualizarBrindes() async {
    final id = widget.id;
    if (id == null || id.isEmpty || id == '0' ||
        (widget.tipo != TipoCardapio.comanda && widget.tipo != TipoCardapio.mesa)) {
      return;
    }
    final servico = Modular.tryGet<ServicoCardapio>();
    if (servico == null) return;
    final leitura = ++_leituraBrindes;
    try {
      final dados = await servico.listarPorId(id, widget.tipo, 'Não',
          sincronizarCarrinho: false);
      if (!mounted || leitura != _leituraBrindes || dados.id != widget.id) {
        return;
      }
      final recurso =
          widget.tipo == TipoCardapio.mesa ? dados.idMesa : dados.idComanda;
      final esperado =
          widget.tipo == TipoCardapio.mesa ? widget.idMesa : widget.idComanda;
      if (esperado != null && esperado.isNotEmpty && recurso != esperado) return;
      setState(() => _brindes = dados.brindesPendentes);
    } catch (erro, stack) {
      log('Falha ao consultar brindes na abertura', error: erro, stackTrace: stack);
    }
  }

  Future<void> listarDados() async {
    if (!mounted || _carregandoDados) return;
    setState(() {
      _carregandoDados = true;
      _erroCarregamento = null;
    });
    setarCampos();
    unawaited(_atualizarBrindes());

    final selecionarCarrinho = carrinhoProvedor.selecionarAtendimento(
      tipo: widget.tipo.name,
      idAtendimento: widget.id ?? '0',
      idRecurso: widget.tipo == TipoCardapio.mesa
          ? widget.idMesa ?? ''
          : widget.idComanda ?? '',
      permitirBloqueado: widget.retornarParaFinalizacao,
    );
    if (widget.retornarParaFinalizacao) {
      // Nesta entrada o usuario pode tocar em um produto assim que o catalogo
      // aparece. Aguarda a troca de contexto para o item nunca cair no carrinho
      // anterior (ou resultar no aviso generico "Ocorreu um erro").
      try {
        await selecionarCarrinho;
      } catch (erro, stack) {
        log('Falha ao carregar o carrinho do atendimento',
            error: erro, stackTrace: stack);
        if (mounted) {
          setState(() {
            _erroCarregamento =
                'Não foi possível preparar o carrinho deste atendimento.';
            _carregandoDados = false;
          });
        }
        return;
      }
    } else {
      // Na abertura normal, o armazenamento local continua em paralelo para
      // preservar a primeira exibicao rapida do catalogo.
      unawaited(selecionarCarrinho.catchError((Object erro, StackTrace stack) {
        log('Falha ao carregar o carrinho do atendimento',
            error: erro, stackTrace: stack);
      }));
    }

    // Associa o cache a empresa e ao usuario antes das primeiras consultas.
    // Logo apos o login, uma oscilacao de rede podia acontecer enquanto esse
    // escopo ainda era configurado e impedir o fallback para os dados locais.
    try {
      await _sincronizador?.configurar();
    } catch (erro, stack) {
      log('Falha ao preparar o cache do cardapio',
          error: erro, stackTrace: stack);
    }
    if (!mounted) return;

    // "Todos" existe no contrato do catalogo. Sua primeira pagina independe
    // da resposta de categorias: inicia as duas consultas juntas e entrega o
    // mesmo provedor para a aba, sem repetir a requisicao.
    if (!_iniciouProdutos ||
        (_tabController == null && !_produtosIniciais.carregando)) {
      _iniciouProdutos = true;
      unawaited(_ordemInicial.then<void>((_) async {
        if (!mounted) return;
        if (_ordem == OrdenacaoProdutos.sequencia) {
          await _produtosIniciais.listarProdutosPorCategoria('0', cachePrimeiro: true);
        } else {
          await _produtosIniciais.listarProdutosPorNome('', '0', '0');
        }
      }));
    }

    // Preserva a abertura rapida: a configuracao continua em paralelo. Se
    // esta for a primeira leitura da sessao e o filtro vier habilitado, as
    // abas atualizam o catalogo imediatamente com a nova regra.
    final filtroPersonalizadosAntes = provedor.usuarioProvedor.configbigchef
            ?.mostrarApenasProdutosAtivoVendaHabilitado ==
        true;
    unawaited(provedor.listarConfigBigChef().then((_) {
      final filtroPersonalizadosAgora = provedor.usuarioProvedor.configbigchef
              ?.mostrarApenasProdutosAtivoVendaHabilitado ==
          true;
      if (filtroPersonalizadosAntes != filtroPersonalizadosAgora) {
        unawaited(_carregarPreviasLocais());
      }
      if (!filtroPersonalizadosAntes && filtroPersonalizadosAgora) {
        EventosCatalogo.notificar('config_bigchef');
      }
    }).catchError(
      (Object erro, StackTrace stack) {
        log('Falha ao atualizar a configuracao do cardapio',
            error: erro, stackTrace: stack);
      },
    ));

    try {
      if (_tabController == null) {
        final categorias = await provedor.listarCategorias(cachePrimeiro: true);
        if (!mounted) return;
        setState(() {
          _categorias = List.of(categorias);
          if (_categorias.isNotEmpty) {
            _tabController =
                TabController(length: _categorias.length, vsync: this)
                  ..addListener(_aoTrocarCategoria);
          }
        });
        unawaited(_carregarPreviasLocais());
      }
    } catch (erro, stack) {
      log('Falha ao carregar o cardapio', error: erro, stackTrace: stack);
      if (mounted) {
        setState(() => _erroCarregamento =
            'Não foi possível carregar o cardápio. Confira a conexão e tente novamente.');
      }
    } finally {
      if (mounted) setState(() => _carregandoDados = false);
    }
  }

  void setarCampos() {
    provedor.tamanhosPizza = null;
    provedor.tipo = widget.tipo;
    provedor.idComanda = widget.idComanda ?? '0';
    provedor.idMesa = widget.idMesa ?? '0';
    provedor.idCliente = widget.idCliente ?? '0';
    provedor.id = widget.id ?? '0';
    provedor.tipodeentrega = widget.tipodeentrega ?? '0';
  }

  Future<void> _avancarPizza() async {
    if (_abrindoPizza || provedor.saboresPizzaSelecionados.isEmpty) return;
    final tamanho = provedor.tamanhosPizza;
    if (tamanho == null) return;
    final sabor = provedor.saboresPizzaSelecionados.first;
    setState(() => _abrindoPizza = true);
    try {
      final servico = Modular.get<ServicoProduto>();
      servico.anteciparDetalhesPorId(sabor.id, tamanho.id,
          modeloRecorrente: widget.modeloRecorrente);
      final produto = await servico.listarPorId(sabor.id, tamanho.id,
          modeloRecorrente: widget.modeloRecorrente);
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      if (produto == null) throw StateError('Produto não encontrado.');
      if (provedor.tamanhosPizza?.id != tamanho.id ||
          provedor.saboresPizzaSelecionados.firstOrNull?.id != sabor.id) {
        return;
      }
      final temBordas = produto.opcoesPacotes?.any((grupo) =>
          grupo.id == 6 && grupo.ordemEtapa == null && (grupo.dados?.isNotEmpty ?? false)) ?? false;
      final valor = provedor.calcularPrecoPizza();
      Modular.get<ProvedorProduto>().resetarTudo();
      provedor.limiteSaborBordaSelecionado = -1;
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => temBordas
            ? PaginaSaborBordas(
                produto: produto,
                valorVenda: valor,
                detalhesJaCarregados: true,
                modeloRecorrente: widget.modeloRecorrente,
              )
            : PaginaProduto(
                produto: produto,
                valorVenda: valor,
                montagemPizza: true,
                detalhesJaCarregados: true,
                modeloRecorrente: widget.modeloRecorrente,
              ),
      ));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(
            content: Text('Não foi possível carregar as opções da pizza. '
                'Tente novamente.'),
          ));
      }
    } finally {
      if (mounted) setState(() => _abrindoPizza = false);
    }
  }

  Future<void> _pedidoVoz() async {
    if (!_vozDisponivel || _vozAberta) return;
    final paradaManual = Completer<void>();
    _paradaManualVoz = paradaManual;
    setState(() {
      _vozAberta = true;
      _gravandoVoz = false;
    });
    try {
      final termo = await abrirComandaVoz(
        context,
        atendimento: widget.nomeAtendimento ?? widget.tipo.nome,
        carrinho: carrinhoProvedor,
        cardapio: provedor,
        usuario: provedor.usuarioProvedor,
        pararSolicitado: paradaManual.future,
        aoParar: _pararGravacaoVoz,
        aoIniciarGravacao: () {
          if (mounted) setState(() => _gravandoVoz = true);
        },
        aoEncerrarGravacao: () {
          if (mounted && _gravandoVoz) {
            setState(() => _gravandoVoz = false);
          }
        },
      );
      if (!mounted || termo == null || termo.trim().isEmpty) return;
      final indiceTodos = _categorias.indexWhere((item) => item.id == '0');
      final indice = indiceTodos >= 0 ? indiceTodos : indexTabBar;
      setState(() {
        _termoPesquisaVoz = termo.trim();
        _categoriaPesquisaVoz = _categorias[indice].id;
        _versaoPesquisaVoz++;
      });
      _tabController?.animateTo(indice);
    } finally {
      _paradaManualVoz = null;
      if (mounted) {
        setState(() {
          _vozAberta = false;
          _gravandoVoz = false;
        });
      }
    }
  }

  void _pararGravacaoVoz() {
    final parada = _paradaManualVoz;
    if (!_gravandoVoz || parada == null || parada.isCompleted) return;
    parada.complete();
    if (mounted) setState(() => _gravandoVoz = false);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return AnimatedBuilder(
      animation: provedor,
      builder: (context, _) {
        final temCategorias = _tabController != null && _categorias.isNotEmpty;
        final subtituloCabecalho = _subtituloCabecalho;
        return Scaffold(
          extendBody: true,
          backgroundColor: VisualAtendimento.fundo(context),
          appBar: AppBar(
            backgroundColor: cs.inversePrimary,
            elevation: 0,
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                      color: cs.primaryContainer,
                      borderRadius: BorderRadius.circular(10)),
                  child: Icon(Icons.restaurant_menu_rounded,
                      color: cs.onPrimaryContainer, size: 18),
                ),
                const SizedBox(width: 10),
                Expanded(
                    child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Cardápio',
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0)),
                    if (subtituloCabecalho != null)
                      Text(subtituloCabecalho,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: cs.onSurfaceVariant)),
                  ],
                )),
              ],
            ),
            actions: [
              MenuOrdenacaoProdutos(atual: _ordem, aoSelecionar: _alterarOrdem),
            ],
            bottom: !temCategorias
                ? PreferredSize(
                    preferredSize: Size.fromHeight(48),
                    child: SizedBox(
                        height: 48,
                        child: _carregandoDados
                            ? const Align(
                                alignment: Alignment.bottomCenter,
                                child: LinearProgressIndicator())
                            : null),
                  )
                : TabBar(
                    controller: _tabController,
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    tabs: [
                      ..._categorias.map((e) => Tab(text: e.nomeCategoria)),
                    ],
                  ),
          ),
          bottomNavigationBar: AnimatedBuilder(
            animation: Listenable.merge([provedor, carrinhoProvedor]),
            builder: (context, _) {
              final temPizza = provedor.tamanhosPizza != null &&
                  provedor.saboresPizzaSelecionados.isNotEmpty;
              final quantidadeSabores =
                  provedor.saboresPizzaSelecionados.length;
              final mostrarTotal = _brindes.isNotEmpty ||
                  carrinhoProvedor.itensCarrinho.quantidadeTotal > 0;
              final fundo = mostrarTotal && !temPizza
                  ? BoxDecoration(
                      color: VisualAtendimento.superficie(context),
                      border: Border.all(color: cs.outlineVariant, width: 0.65),
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: cs.shadow.withValues(alpha: 0.09),
                          blurRadius: 14,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    )
                  : null;
              return SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                  child: Stack(
                    children: [
                      if (fundo != null)
                        Positioned.fill(child: DecoratedBox(decoration: fundo)),
                      Padding(
                        padding: const EdgeInsets.all(8),
                        child: Row(
                          children: [
                            if (temPizza) ...[
                              Expanded(
                                child: BotaoAcaoPedido(
                                  rotulo: 'Avançar ($quantidadeSabores)',
                                  total:
                                      provedor.calcularPrecoPizza().obterReal(),
                                  carregando: _abrindoPizza,
                                  onPressed: _avancarPizza,
                                ),
                              ),
                              const SizedBox(width: 12),
                            ] else if (mostrarTotal) ...[
                              Expanded(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                        _brindes.isEmpty
                                            ? 'Novos itens'
                                            : _brindes
                                                .map((b) => b.nome)
                                                .join(', '),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            fontSize: 12,
                                            color: cs.onSurfaceVariant)),
                                    Text(
                                        carrinhoProvedor
                                            .itensCarrinho.precoTotal
                                            .obterReal(),
                                        style: const TextStyle(
                                            fontSize: 18,
                                            fontWeight: FontWeight.w700)),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                            ] else
                              const Spacer(),
                            BotaoCarrinho(
                              key: const ValueKey('carrinho_cardapio'),
                              quantidade:
                                  carrinhoProvedor.quantidadeExibidaCarrinho +
                                      _brindes.length,
                              numeroAdicoes: carrinhoProvedor.numeroAdicoes,
                              expandido: !temPizza,
                              onPressed: () async {
                                if (_carregandoDados) return;
                                final retorno = await Navigator.of(context)
                                    .push<RetornoCarrinhoVoz>(MaterialPageRoute(
                                  builder: (context) => PaginaCarrinho(
                                    aoConfirmarAdicao: widget.aoConfirmarAdicao,
                                    retornarParaFinalizacao:
                                        widget.retornarParaFinalizacao,
                                    modeloRecorrente: widget.modeloRecorrente,
                                    deliveryDireto: widget.deliveryDireto,
                                  ),
                                ));
                                if (retorno == RetornoCarrinhoVoz.iniciar &&
                                    mounted) {
                                  await _pedidoVoz();
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          body: Column(
            children: [
              if (_erroCarregamento != null && temCategorias)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: _estadoCarregamento(),
                ),
              Expanded(
                child: !temCategorias
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: _estadoCarregamento(),
                        ),
                      )
                    : TabBarView(
                        controller: _tabController,
                        children: [
                          for (final categoria in _categorias)
                            TabCustom(
                              key: ValueKey(categoria.id),
                              ativa:
                                  categoria.id == _categorias[indexTabBar].id,
                              provedorInicial: categoria.id == '0'
                                  ? _produtosIniciais
                                  : null,
                              produtosDisponiveis: _previaCategoria(categoria),
                              onProdutosAtualizados:
                                  provedor.atualizarSaboresDoCatalogo,
                              category: categoria.id,
                              categoria: categoria,
                              finalizar: finalizar,
                              favoritos: _favoritos,
                              ordem: _ordem,
                              cardapio: provedor,
                              onPedidoVoz:
                                  widget.modeloRecorrente || !_vozDisponivel
                                      ? null
                                      : _pedidoVoz,
                              onPararVoz: _pararGravacaoVoz,
                              vozOcupada: _vozAberta,
                              vozGravando: _gravandoVoz,
                              pesquisaVoz: categoria.id == _categoriaPesquisaVoz
                                  ? _termoPesquisaVoz
                                  : null,
                              pesquisaVozVersao: _versaoPesquisaVoz,
                              modeloRecorrente: widget.modeloRecorrente,
                            ),
                        ],
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _estadoCarregamento() {
    if (_carregandoDados) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          _erroCarregamento ?? 'Nenhuma categoria encontrada',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: listarDados,
          icon: const Icon(Icons.refresh),
          label: Text(
              _erroCarregamento == null ? 'Atualizar' : 'Tentar novamente'),
        ),
      ],
    );
  }
}
