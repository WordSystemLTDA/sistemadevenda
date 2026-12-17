import 'package:app/src/essencial/api/socket/atualizacao_agrupada.dart';
import 'package:app/src/essencial/api/socket/server.dart';
import 'package:app/src/essencial/provedores/usuario/usuario_provedor.dart';
import 'package:app/src/essencial/servicos/modelos/modelo_config_bigchef.dart';
import 'package:app/src/essencial/servicos/servico_config_bigchef.dart';
import 'package:app/src/essencial/sincronizacao/sincronizador.dart';
import 'package:app/src/essencial/utils/impressao.dart';
import 'package:app/src/essencial/utils/nome_cliente_atendimento.dart';
import 'package:app/src/essencial/widgets/visual_atendimento.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_dados_cardapio.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_produto.dart';
import 'package:app/src/modulos/cardapio/paginas/pagina_cardapio.dart';
import 'package:app/src/modulos/cardapio/paginas/widgets/card_produto_acompanhar.dart';
import 'package:app/src/modulos/cardapio/paginas/widgets/dialogo_senha_cancelamento.dart';
import 'package:app/src/modulos/cardapio/servicos/servico_cardapio.dart';
import 'package:app/src/modulos/cardapio/servicos/servicos_categoria.dart';
import 'package:app/src/modulos/cardapio/uteis/agrupamento_itens_pedido.dart';
import 'package:app/src/modulos/cardapio/uteis/produto_vendido_por_peso.dart';
import 'package:app/src/modulos/finalizar_pagamento/uteis/calculo_finalizacao_atendimento.dart';
import 'package:app/src/modulos/produto/paginas/pagina_editar_produto_carrinho.dart';
import 'package:app/src/modulos/produto/provedores/edicao_produto_carrinho.dart';
import 'package:app/src/modulos/produto/servicos/servico_produto.dart';
import 'package:brasil_fields/brasil_fields.dart';
import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';

typedef _VersaoItem = (String?, double?, String);

_VersaoItem _versaoItem(Modelowordprodutos item) =>
    (item.versaoEdicao, item.quantidade, chaveProdutoPedido(item));

class PaginaAcompanharPedido extends StatefulWidget {
  final TipoCardapio tipo;
  final String? idComanda;
  final String? idComandaPedido;
  final String? idMesa;
  final String? identificacaoCliente;

  const PaginaAcompanharPedido({
    super.key,
    this.idComanda,
    this.idComandaPedido,
    this.idMesa,
    this.identificacaoCliente,
    required this.tipo,
  });

  @override
  State<PaginaAcompanharPedido> createState() => _PaginaAcompanharPedidoState();
}

class _PaginaAcompanharPedidoState extends State<PaginaAcompanharPedido>
    with WidgetsBindingObserver {
  final ServicoCardapio servicoCardapio = Modular.get<ServicoCardapio>();
  final ServicoConfigBigchef servicoConfigBigchef =
      Modular.get<ServicoConfigBigchef>();
  final Server _server = Modular.get<Server>();
  final UsuarioProvedor _usuario = Modular.get<UsuarioProvedor>();

  Modeloworddadoscardapio? dados;
  ModeloConfigBigchef? _configBigchef;
  final _atualizacao = AtualizacaoAgrupada();
  bool _falhaInicial = false;
  bool _abrindoEdicao = false;
  bool _cancelandoItem = false;
  bool _agruparItensIguais = false;
  bool _salvandoPreferencia = false;
  bool _preferenciaAgrupamentoAlterada = false;
  final _edicoesLocais =
      <String, ({Modelowordprodutos produto, Set<_VersaoItem> anteriores})>{};
  final Set<String> _cancelados = {};
  final PreferenciaAgrupamentoItensPedido _preferenciaAgrupamento =
      PreferenciaAgrupamentoItensPedido();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _server.addListener(_aoReceberEventoSocket);
    listarComandasPedidos();
    _carregarConfiguracao();
    _carregarPreferenciaAgrupamento();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _server.removeListener(_aoReceberEventoSocket);
    _atualizacao.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed && mounted) {
      listarComandasPedidos();
      _carregarConfiguracao();
    }
  }

  void _aoReceberEventoSocket() {
    if (!mounted) return;
    listarComandasPedidos();
  }

  Future<void> listarComandasPedidos() =>
      _atualizacao.executar(_consultarPedido);

  Future<void> _consultarPedido() async {
    if (!mounted) return;
    if (_falhaInicial) setState(() => _falhaInicial = false);
    try {
      final value = await servicoCardapio.listarPorId(
          widget.idComandaPedido ?? '0', widget.tipo, 'Sim');
      if (!mounted) return;
      setState(() {
        dados = _aplicarEdicoesLocais(value, novaConsulta: true);
      });
    } catch (_) {
      if (!mounted) return;
      if (dados == null) {
        setState(() => _falhaInicial = true);
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Não foi possível atualizar os itens do pedido.')));
    }
  }

  Future<void> _carregarConfiguracao() async {
    try {
      final config = await servicoConfigBigchef.listar(forcarAtualizacao: true);
      if (mounted) setState(() => _configBigchef = config);
    } catch (_) {
      // Preserva a configuração da sessão se a atualização falhar.
    }
  }

  Future<void> _carregarPreferenciaAgrupamento() async {
    try {
      final agrupar = await _preferenciaAgrupamento.carregar();
      if (!mounted || _preferenciaAgrupamentoAlterada) return;
      setState(() => _agruparItensIguais = agrupar);
    } catch (_) {
      // Mantém o padrão desagrupado quando a preferência local não está
      // disponível.
    }
  }

  Future<void> _alternarAgrupamento() async {
    if (_salvandoPreferencia) return;
    _salvandoPreferencia = true;
    final valorAnterior = _agruparItensIguais;
    final novoValor = !valorAnterior;
    _preferenciaAgrupamentoAlterada = true;
    setState(() => _agruparItensIguais = novoValor);

    var salvou = false;
    try {
      salvou = await _preferenciaAgrupamento.salvar(novoValor);
    } catch (_) {
      salvou = false;
    } finally {
      _salvandoPreferencia = false;
    }
    if (salvou || !mounted) return;

    setState(() => _agruparItensIguais = valorAnterior);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content:
            Text('Não foi possível salvar a preferência neste aparelho.')));
  }

  String get _nomeTipo => widget.tipo.nome;

  String get _cliente =>
      nomeClienteAtendimento(dados?.nomeCliente, dados?.observacaoDoPedido,
          vazio: widget.identificacaoCliente ?? 'Sem cliente');

  IconData get _iconeTipo {
    if (widget.tipo == TipoCardapio.mesa) return Icons.table_restaurant_rounded;
    return Icons.receipt_long_rounded;
  }

  int _totalItens(List<Modelowordprodutos> produtos) {
    var total = 0.0;
    for (final p in produtos) {
      total += produtoVendidoPorPeso(p) ? 1 : (p.quantidade ?? 1);
    }
    return total.toInt();
  }

  double _valorTotal(List<Modelowordprodutos> produtos) {
    var total = 0.0;
    for (final p in produtos) {
      total += numeroMonetario(p.valorVenda) * (p.quantidade ?? 1);
    }
    return total;
  }

  Modeloworddadoscardapio _aplicarEdicoesLocais(
      Modeloworddadoscardapio atendimento,
      {bool novaConsulta = false}) {
    final produtos = atendimento.produtos;
    if ((_edicoesLocais.isEmpty && _cancelados.isEmpty) ||
        produtos == null ||
        produtos.isEmpty) {
      return atendimento;
    }
    final copia = Modeloworddadoscardapio.fromMap(atendimento.toMap());
    final atualizados = copia.produtos ?? <Modelowordprodutos>[];
    atualizados.removeWhere((item) => _cancelados.contains(item.iditensvenda));
    var alterou = atualizados.length != produtos.length;
    for (var i = 0; i < atualizados.length; i++) {
      final idItem = atualizados[i].iditensvenda ?? '';
      final editado = _edicoesLocais[idItem];
      if (idItem.isEmpty || editado == null) continue;
      // Protege a edição enquanto a consulta ainda devolve o valor antigo.
      // Depois da confirmação, outras alterações (inclusive pagamentos)
      // feitas em outro aparelho precisam voltar a aparecer.
      if (novaConsulta &&
          !editado.anteriores.contains(_versaoItem(atualizados[i]))) {
        _edicoesLocais.remove(idItem);
        continue;
      }
      atualizados[i] = Modelowordprodutos.fromMap(editado.produto.toMap());
      alterou = true;
    }
    if (alterou) {
      copia.valorTotal = _valorTotal(atualizados).toStringAsFixed(2);
    }
    return copia;
  }

  void _registrarEdicaoLocal(
      Modelowordprodutos anterior, Modelowordprodutos produto) {
    final idItem = produto.iditensvenda ?? '';
    if (idItem.isEmpty || dados == null) return;
    _edicoesLocais[idItem] = (
      produto: Modelowordprodutos.fromMap(produto.toMap()),
      anteriores: {
        ...?_edicoesLocais[idItem]?.anteriores,
        _versaoItem(anterior)
      },
    );
    if (mounted) {
      setState(() => dados = _aplicarEdicoesLocais(dados!));
    }
  }

  bool _mesmoLancamento(Modelowordprodutos item) {
    final atuais = dados?.produtos
        ?.where((p) => p.iditensvenda == item.iditensvenda)
        .toList();
    if (atuais == null || atuais.length != 1) return false;
    return _versaoItem(atuais.single) == _versaoItem(item);
  }

  bool _podeAlterar(Modelowordprodutos item) =>
      (widget.tipo == TipoCardapio.comanda ||
          widget.tipo == TipoCardapio.mesa) &&
      dados?.status == 'Andamento' &&
      itemPedidoConfirmado(item);

  bool _ehPizza(Modelowordprodutos item) => (item.opcoesPacotesListaFinal ?? [])
      .any((opcao) => opcao.id == 9 || opcao.id == 10);

  bool _podeEditarProduto(Modelowordprodutos item,
      [ModeloConfigBigchef? configuracao]) {
    final config = configuracao ?? _configBigchef ?? _usuario.configbigchef;
    if (config == null || !_podeAlterar(item)) return false;
    if (_ehPizza(item)) {
      return config.permiteEditarQuantidadeAposFinalizar ||
          config.permiteEditarObservacaoAposFinalizar ||
          config.permiteEditarSaborPizzaAposFinalizar ||
          config.permiteEditarBordaAposFinalizar ||
          config.permiteEditarAdicionalAposFinalizar;
    }
    return config.permiteEditarQuantidadeAposFinalizar ||
        config.permiteEditarObservacaoAposFinalizar;
  }

  bool _podeExcluirProduto(Modelowordprodutos item) {
    return _podeAlterar(item) && centavosMonetarios(item.valorPago) <= 0;
  }

  Future<void> _abrirEdicaoProduto(Modelowordprodutos item) async {
    if (_abrindoEdicao || _cancelandoItem || dados == null) return;
    setState(() => _abrindoEdicao = true);
    try {
      final config = _configBigchef ??
          _usuario.configbigchef ??
          await servicoConfigBigchef.listar();
      if (!mounted) return;
      if (config == null || !_podeEditarProduto(item, config)) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content:
                Text('Edição bloqueada pela configuração do App Garçom.')));
        return;
      }
      final original = Modelowordprodutos.fromMap(item.toMap());
      final edicao = EdicaoProdutoCarrinho(
        item: original,
        servico: Modular.get<ServicoProduto>(),
        categorias: Modular.get<ServicosCategoria>(),
        usuario: _usuario,
      );
      final idMesa = widget.idMesa ?? dados!.idMesa ?? '0';
      final idComanda = widget.idComanda ?? dados!.idComanda ?? '0';
      final idCliente = dados!.idCliente ?? '0';
      var falhaImpressao = false;
      final salvo = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => PaginaEditarProdutoCarrinho(
          edicao: edicao,
          edicaoAposFinalizar: true,
          mostrarControleQuantidade:
              config.permiteEditarQuantidadeAposFinalizar,
          carregarConfiguracao: () async => config,
          aoSalvar: (produto) async {
            if (!mounted ||
                !_mesmoLancamento(item) ||
                !_podeEditarProduto(item) ||
                produto.iditensvenda != item.iditensvenda) {
              throw StateError(
                  'O item ou a conta mudou. Volte e confira o pedido.');
            }
            final mensagens = Impressao.prepararComprovanteDePedido(
              produtos: [produto],
              comanda: dados!.nome ?? widget.tipo.nome,
              numeroPedido: dados!.numeroPedido ?? '0',
              nomeCliente: _cliente,
              nomeEmpresa:
                  dados!.nomeEmpresa ?? _usuario.usuario?.nomeEmpresa ?? '',
              tipodeentrega: dados!.tipodeentrega ?? '',
              local: widget.tipo == TipoCardapio.mesa ||
                      widget.tipo == TipoCardapio.comanda
                  ? (dados!.nomeMesa ?? '')
                  : (dados!.nome ?? ''),
              tipoTela: widget.tipo,
            );
            final resposta = await servicoCardapio.editarProdutoFinalizado(
              tipo: widget.tipo,
              atendimento: dados!,
              produto: produto,
              idMesa: idMesa,
              idComanda: idComanda,
              idCliente: idCliente,
              impressoes: mensagens,
            );
            if (!resposta.$1) {
              throw StateError(resposta.$2.isEmpty
                  ? 'Não foi possível editar o produto.'
                  : resposta.$2);
            }
            _registrarEdicaoLocal(item, produto);
            if (Sincronizador.instancia == null && mensagens.isNotEmpty) {
              try {
                await _server.enviarImpressoes(mensagens);
              } catch (_) {
                falhaImpressao = true;
              }
            }
            return true;
          },
        ),
      ));
      if (!mounted || salvo != true) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(falhaImpressao
              ? 'Produto atualizado, mas não foi possível salvar a impressão.'
              : 'Produto atualizado e enviado para conferência.')));
      await listarComandasPedidos();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Não foi possível editar este produto.')));
      }
    } finally {
      if (mounted) setState(() => _abrindoEdicao = false);
    }
  }

  bool _temDestinoConfigurado(Modelowordprodutos item) {
    final destino = item.destinoDeImpressao;
    if (destino == null) return false;
    return destino.nomedopc?.trim().isNotEmpty == true ||
        destino.nomeDaImpressora.trim().isNotEmpty ||
        destino.nome.trim().isNotEmpty;
  }

  String _nomeDestinoCancelamento(Modelowordprodutos item) {
    final destino = item.destinoDeImpressao;
    if (_temDestinoConfigurado(item) && destino != null) {
      final nome = destino.nomeDaImpressora.trim().isNotEmpty
          ? destino.nomeDaImpressora.trim()
          : destino.nome.trim();
      return nome.isEmpty ? 'destino do produto' : nome;
    }
    return 'Impressora do Caixa';
  }

  Future<String?> _pedirSenhaCancelamento(Modelowordprodutos item) {
    return pedirSenhaCancelamentoItem(
      context: context,
      nomeItem: item.nome,
      nomeDestino: _nomeDestinoCancelamento(item),
    );
  }

  Future<void> _cancelarItemFinalizado(Modelowordprodutos item) async {
    if (_cancelandoItem || _abrindoEdicao || dados == null) return;
    if (!_podeExcluirProduto(item)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Este item não pode ser cancelado agora.')));
      return;
    }

    setState(() => _cancelandoItem = true);
    try {
      final senha = await _pedirSenhaCancelamento(item);
      if (!mounted || senha == null) return;
      if (!_podeExcluirProduto(item) || !_mesmoLancamento(item)) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'O item ou a conta mudou. Confira o pedido antes de excluir.')));
        return;
      }
      final idMesa = widget.idMesa ?? dados!.idMesa ?? '0';
      final idComanda = widget.idComanda ?? dados!.idComanda ?? '0';
      final resposta = await servicoCardapio.cancelarItemFinalizado(
        tipo: widget.tipo,
        atendimento: dados!,
        produto: item,
        idMesa: idMesa,
        idComanda: idComanda,
        senhaAdmin: senha,
      );

      if (!mounted) return;
      if (!resposta.sucesso) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(resposta.mensagem)));
        return;
      }

      // A confirmação do servidor é definitiva, mesmo se o cache ainda tiver o item.
      final id = item.iditensvenda!;
      _edicoesLocais.remove(id);
      _cancelados.add(id);
      setState(() => dados = _aplicarEdicoesLocais(dados!));
      var impressaoEnviada = true;
      try {
        final mensagens = Impressao.prepararCancelamentoDeItem(
          produto: item,
          destinoCaixa: resposta.destinoCaixa,
          comanda: dados!.nome ?? widget.tipo.nome,
          numeroPedido: dados!.numeroPedido ?? '0',
          nomeCliente: _cliente,
          nomeEmpresa:
              dados!.nomeEmpresa ?? _usuario.usuario?.nomeEmpresa ?? '',
          tipodeentrega: dados!.tipodeentrega ?? '',
          local: widget.tipo == TipoCardapio.mesa ||
                  widget.tipo == TipoCardapio.comanda
              ? (dados!.nomeMesa ?? '')
              : (dados!.nome ?? ''),
          tipoTela: widget.tipo,
        );
        if (mensagens.isNotEmpty) {
          await _server.enviarImpressoes(mensagens);
        }
      } catch (_) {
        impressaoEnviada = false;
      }

      if (!mounted) return;
      await listarComandasPedidos();
      if (!mounted) return;
      final mensagem = impressaoEnviada
          ? (resposta.mensagem.isEmpty ? 'Item cancelado.' : resposta.mensagem)
          : 'Item cancelado, mas não foi possível salvar a impressão.';
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(mensagem)));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Não foi possível cancelar este item.')));
    } finally {
      if (mounted) setState(() => _cancelandoItem = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    if (dados == null) {
      return Scaffold(
        backgroundColor: cs.surface,
        appBar: _construirAppBar(cs),
        body: Center(
            child: _falhaInicial
                ? FilledButton.tonalIcon(
                    onPressed: listarComandasPedidos,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Tentar novamente'))
                : const CircularProgressIndicator()),
      );
    }

    final produtos = dados!.produtos ?? <Modelowordprodutos>[];
    final gruposProdutos = organizarItensPedido(
      produtos,
      agrupar: _agruparItensIguais,
    );
    final ids = <String>{};
    final repetidos = <String>{};
    for (final item in produtos) {
      final id = item.iditensvenda ?? '';
      if (!ids.add(id)) repetidos.add(id);
    }
    final mostrarValor =
        _usuario.usuario?.configuracoes?.habilitarVerValorTotalNoApp == 'Sim';

    final titulo = dados!.nome?.trim() ?? '';
    return Scaffold(
      backgroundColor: VisualAtendimento.fundo(context),
      appBar: _construirAppBar(cs),
      body: RefreshIndicator(
        onRefresh: listarComandasPedidos,
        child: produtos.isEmpty
            ? _EstadoVazio(cs: cs)
            : ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                itemCount: gruposProdutos.length + 1,
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _CabecalhoPedido(
                            icone: _iconeTipo,
                            titulo: titulo.isEmpty ? _nomeTipo : titulo,
                            cliente: _cliente,
                            numeroPedido: dados!.numeroPedido,
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            children: [
                              Text('Itens do pedido',
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w700)),
                              FilterChip(
                                key: const ValueKey('agrupar_itens_iguais'),
                                selected: _agruparItensIguais,
                                showCheckmark: false,
                                selectedColor: cs.primaryContainer,
                                backgroundColor:
                                    VisualAtendimento.superficie(context),
                                side: BorderSide(
                                    color: _agruparItensIguais
                                        ? cs.primary
                                        : cs.outlineVariant),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10)),
                                avatar: Icon(
                                    _agruparItensIguais
                                        ? Icons.layers_clear_outlined
                                        : Icons.layers_outlined,
                                    size: 18,
                                    color: cs.primary),
                                label: Text(
                                    _agruparItensIguais
                                        ? 'Desagrupar iguais'
                                        : 'Agrupar iguais',
                                    style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: cs.primary)),
                                onSelected: (_) => _alternarAgrupamento(),
                              ),
                            ],
                          ),
                          if (_agruparItensIguais &&
                              gruposProdutos
                                  .any((g) => g.possuiMaisDeUmLancamento))
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Text(
                                  'Desagrupe para editar ou excluir um lançamento.',
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(color: cs.onSurfaceVariant)),
                            ),
                          const SizedBox(height: 6),
                        ]);
                  }
                  final grupo = gruposProdutos[index - 1];
                  final item = grupo.produto;
                  final agrupado = grupo.possuiMaisDeUmLancamento;
                  final confirmado = itemPedidoConfirmado(item) &&
                      !repetidos.contains(item.iditensvenda);
                  final individual = confirmado && !agrupado;
                  final id = confirmado
                      ? item.iditensvenda
                      : 'pendente-$index-${item.id}';
                  return CardProdutoAcompanhar(
                    key: ValueKey(
                        'item-pedido-$id-${agrupado ? 'agrupado' : 'individual'}'),
                    item: item,
                    dados: dados,
                    idComanda: widget.idComanda ?? '0',
                    idComandaPedido: widget.idComandaPedido ?? '0',
                    idMesa: widget.idMesa ?? '0',
                    setarQuantidade: (_) {},
                    value: '',
                    tipo: widget.tipo,
                    configuracao: _configBigchef ?? _usuario.configbigchef,
                    lancamentos: grupo.itensOriginais.length,
                    aguardandoEnvio: !confirmado,
                    ocupado: _abrindoEdicao || _cancelandoItem,
                    podeEditar: individual && _podeEditarProduto(item),
                    onEditar:
                        individual ? () => _abrirEdicaoProduto(item) : null,
                    podeExcluir: individual && _podeExcluirProduto(item),
                    onExcluir:
                        individual ? () => _cancelarItemFinalizado(item) : null,
                  );
                },
              ),
      ),
      bottomNavigationBar: produtos.isEmpty
          ? null
          : _RodapeTotal(
              valorTotal: mostrarValor ? _valorTotal(produtos) : null,
              totalItens: _totalItens(produtos)),
    );
  }

  PreferredSizeWidget _construirAppBar(ColorScheme cs) {
    return AppBar(
      backgroundColor: cs.inversePrimary,
      elevation: 0,
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: cs.primaryContainer,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(_iconeTipo, color: cs.onPrimaryContainer, size: 18),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Detalhes da $_nomeTipo',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.1),
                ),
                Text(
                  'Acompanhamento do pedido',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        IconButton(
          tooltip: 'Atualizar',
          onPressed: listarComandasPedidos,
          icon: const Icon(Icons.refresh_rounded),
        ),
        const SizedBox(width: 4),
      ],
    );
  }
}

class _CabecalhoPedido extends StatelessWidget {
  final IconData icone;
  final String titulo;
  final String cliente;
  final String? numeroPedido;

  const _CabecalhoPedido(
      {required this.icone,
      required this.titulo,
      required this.cliente,
      this.numeroPedido});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final texto = Theme.of(context).textTheme;
    final numero = numeroPedido?.trim() ?? '';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Color.alphaBlend(cs.primary.withValues(alpha: .085),
            VisualAtendimento.superficie(context)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(spacing: 12, children: [
        Container(
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            color: VisualAtendimento.superficie(context),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icone, color: cs.primary),
        ),
        Expanded(
            child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 3,
          children: [
            Wrap(
                spacing: 10,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(titulo,
                      style: texto.titleLarge?.copyWith(
                          fontSize: 19, fontWeight: FontWeight.w700)),
                  if (numero.isNotEmpty && numero != '0')
                    Text('#$numero',
                        style: texto.labelLarge?.copyWith(color: cs.primary)),
                ]),
            Row(spacing: 5, children: [
              Icon(Icons.person_outline_rounded,
                  size: 17, color: cs.onSurfaceVariant),
              Expanded(
                  child: Text(cliente,
                      style: texto.bodyMedium
                          ?.copyWith(color: cs.onSurfaceVariant))),
            ]),
          ],
        )),
      ]),
    );
  }
}

class _RodapeTotal extends StatelessWidget {
  final double? valorTotal;
  final int totalItens;
  const _RodapeTotal({required this.valorTotal, required this.totalItens});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final texto = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: VisualAtendimento.superficie(context),
        border: Border(top: BorderSide(color: cs.outlineVariant, width: .7)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 4,
            children: [
              Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: [
                Icon(Icons.shopping_bag_outlined, color: cs.primary, size: 20),
                Flexible(
                    child: Text(
                        '$totalItens ${totalItens == 1 ? 'item' : 'itens'}',
                        style: texto.titleSmall)),
              ]),
              if (valorTotal != null)
                Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('Total parcial',
                          style: texto.labelMedium
                              ?.copyWith(color: cs.onSurfaceVariant)),
                      Text(valorTotal!.obterReal(),
                          style: texto.titleLarge?.copyWith(
                              color: VisualAtendimento.verde(context),
                              fontWeight: FontWeight.w700)),
                    ])
              else
                Text('Valor total oculto', style: texto.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}

class _EstadoVazio extends StatelessWidget {
  final ColorScheme cs;
  const _EstadoVazio({required this.cs});

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        const SizedBox(height: 80),
        Center(
          child: Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHigh,
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.receipt_long_outlined,
                size: 52, color: cs.onSurfaceVariant),
          ),
        ),
        const SizedBox(height: 16),
        Center(
          child: Text(
            'Nenhum item lançado',
            style: TextStyle(
                fontSize: 16, fontWeight: FontWeight.w700, color: cs.onSurface),
          ),
        ),
        const SizedBox(height: 4),
        Center(
          child: Text(
            'Os itens aparecerão aqui assim que forem lançados.',
            style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}
