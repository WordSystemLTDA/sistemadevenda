import 'dart:async';
import 'dart:convert';
import 'package:app/src/modulos/voz/configuracao_voz.dart';
import 'package:app/src/modulos/voz/fluxo_comanda_voz.dart';
import 'package:app/src/essencial/diagnosticos/registrador_diagnostico.dart' as developer;
import 'package:app/src/modulos/delivery/modelos/modelo_delivery.dart';
import 'package:app/src/modulos/delivery/servicos/servico_delivery.dart';
import 'package:app/src/essencial/api/conexao.dart';
import 'package:app/src/essencial/sincronizacao/sincronizador.dart';
import 'package:app/src/essencial/sincronizacao/atendimentos_locais.dart';

import 'package:app/src/essencial/utils/finalizacao_com_preparo.dart';
import 'package:app/src/essencial/utils/feedback_usuario.dart';

import 'package:app/src/essencial/api/socket/server.dart';
import 'package:app/src/essencial/provedores/usuario/usuario_provedor.dart';
import 'package:app/src/essencial/servicos/servico_config_bigchef.dart';
import 'package:app/src/essencial/utils/impressao.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_dados_cardapio.dart';
import 'package:app/src/modulos/cardapio/modelos/contexto_carrinho.dart';
import 'package:app/src/modulos/cardapio/modelos/itens_comanda_modelo.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_produto.dart';
import 'package:app/src/modulos/cardapio/paginas/pagina_cardapio.dart';
import 'package:app/src/modulos/cardapio/paginas/widgets/card_carrinho.dart';
import 'package:app/src/modulos/cardapio/provedores/provedor_cardapio.dart';
import 'package:app/src/modulos/cardapio/provedores/provedor_carrinho.dart';
import 'package:app/src/modulos/cardapio/servicos/servico_cardapio.dart';
import 'package:app/src/modulos/balcao/provedores/provedor_balcao.dart';
import 'package:app/src/modulos/comandas/provedores/provedor_comandas.dart';
import 'package:app/src/modulos/finalizar_pagamento/paginas/pagina_finalizar_acrescimo.dart';
import 'package:app/src/modulos/finalizar_pagamento/paginas/pagina_finalizar_conta_atendimento.dart';
import 'package:app/src/modulos/finalizar_pagamento/provedores/provedor_finalizar_pagamento.dart';
import 'package:app/src/modulos/mesas/provedores/provedor_mesas.dart';
import 'package:app/src/modulos/produto/paginas/pagina_produto.dart';
import 'package:brasil_fields/brasil_fields.dart';
import 'package:flutter/material.dart';
import 'package:app/src/essencial/widgets/visual_atendimento.dart';
import 'package:app/src/essencial/utils/nome_cliente_atendimento.dart';
import 'package:app/src/modulos/produto/paginas/widgets/botao_acao_pedido.dart';
import 'package:flutter_modular/flutter_modular.dart';

PedidoDelivery montarConfirmacaoPedidoCarrinho({
  required PedidoDelivery pedido,
  required List<Modelowordprodutos> novosItens,
  required double valorNovosItens,
  required bool pedidoRegistrado,
}) {
  final produtos = pedidoRegistrado
      ? pedido.produtos
      : <Modelowordprodutos>[...pedido.produtos, ...novosItens];
  if (produtos.isEmpty) {
    throw StateError('O pedido não tem produtos para enviar.');
  }
  final total =
      pedidoRegistrado ? pedido.total : pedido.total + valorNovosItens;
  return PedidoDelivery.fromMap({
    ...pedido.dados,
    'produtos': produtos.map((produto) => produto.toMap()).toList(),
    'quantidadeprodutos': produtos.length.toString(),
    'valorVenda': total.toStringAsFixed(2),
    if (!pedidoRegistrado && novosItens.isNotEmpty) 'previaItens': true,
  });
}

class PaginaCarrinho extends StatefulWidget {
  final ContextoCarrinho? contextoVoz;
  final String? assinaturaVoz, servidorVoz, usuarioVoz;
  final bool retornarParaFinalizacao;
  final VoidCallback? aoConfirmarAdicao;
  final bool modeloRecorrente;
  final bool deliveryDireto;
  const PaginaCarrinho(
      {super.key,
      this.contextoVoz,
      this.assinaturaVoz,
      this.servidorVoz,
      this.usuarioVoz,
      this.retornarParaFinalizacao = false,
      this.aoConfirmarAdicao,
      this.modeloRecorrente = false,
      this.deliveryDireto = false});

  @override
  State<PaginaCarrinho> createState() => _PaginaCarrinhoState();
}

class _PaginaCarrinhoState extends State<PaginaCarrinho>
    with TickerProviderStateMixin {
  final ProvedorCarrinho carrinhoProvedor = Modular.get<ProvedorCarrinho>();
  final ProvedorCardapio provedorCardapio = Modular.get<ProvedorCardapio>();
  final ServicoCardapio servicoCardapio = Modular.get<ServicoCardapio>();
  final ProvedorComanda provedorComanda = Modular.get<ProvedorComanda>();
  final ProvedorMesas provedorMesas = Modular.get<ProvedorMesas>();
  final UsuarioProvedor usuarioProvedor = Modular.get<UsuarioProvedor>();
  final ProvedorFinalizarPagamento provedorFinalizarPagamento =
      Modular.get<ProvedorFinalizarPagamento>();
  final Server server = Modular.get<Server>();
  late final ContextoCarrinho? _contextoCarrinho;
  late final TipoCardapio _tipo;
  late final String _tipoDeEntrega;

  String get _idMesa =>
      dados?.idMesa ??
      (_tipo == TipoCardapio.mesa ? _contextoCarrinho?.idRecurso : null) ??
      '0';
  String get _idComanda =>
      dados?.idComanda ??
      (_tipo == TipoCardapio.comanda ? _contextoCarrinho?.idRecurso : null) ??
      '0';

  bool isLoading = false;
  bool _enviandoPedidoWhats = false;
  final _finalizacao = FinalizacaoComPreparo();
  ItensModeloComandao? _resumoDelivery;
  double? _saldoDelivery;
  Modeloworddadoscardapio? dados;
  bool carregando = true;
  bool _tentouEnvioVoz = false;
  StreamSubscription<String>? _aberturas;
  int _consulta = 0;
  List<Modelowordprodutos> get _brindes =>
      _tipo == TipoCardapio.mesa || _tipo == TipoCardapio.comanda
          ? dados?.brindesPendentes ?? const []
          : const [];
  bool _vozDisponivel = false;
  String? _idBalcaoPreparado;
  String? _numeroPedidoBalcaoPreparado;

  bool get _ocupado => isLoading || _enviandoPedidoWhats;

  Future<void> _abrirNovoCombo(Modelowordprodutos item) async {
    if (_contextoCarrinho == null ||
        _ocupado ||
        _finalizacao.pedidoRegistrado ||
        !identical(_contextoCarrinho, carrinhoProvedor.contexto)) {
      return;
    }
    final produto = Modelowordprodutos.fromMap({
      ...item.toMap(),
      'iditensvenda': null,
      'quantidade': 1,
      'observacao': '',
      'opcoesPacotes': [],
      'opcoesPacotesListaFinal': [],
    });
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => PaginaProduto(
        produto: produto,
        modeloRecorrente: widget.modeloRecorrente,
      ),
    ));
  }

  Future<void> _carregarDisponibilidadeVoz() async {
    if (widget.modeloRecorrente) return;
    final disponivel = await ConfiguracaoVoz.carregar(usuarioProvedor);
    if (mounted && disponivel != _vozDisponivel) {
      setState(() => _vozDisponivel = disponivel);
    }
  }

  Future<void> _pedidoVoz() async {
    if (!_vozDisponivel ||
        _ocupado ||
        carregando ||
        _finalizacao.pedidoRegistrado) {
      return;
    }
    Navigator.of(context).pop(RetornoCarrinhoVoz.iniciar);
  }

  @override
  void initState() {
    super.initState();
    _contextoCarrinho = carrinhoProvedor.contexto;
    _tipo = _contextoCarrinho == null
        ? provedorCardapio.tipo
        : TipoCardapio.values.byName(_contextoCarrinho!.tipo);
    _tipoDeEntrega = provedorCardapio.tipodeentrega;
    if (AtendimentosLocais.local(_contextoCarrinho?.idAtendimento ?? '')) {
      _aberturas = Sincronizador.instancia?.aberturasConfirmadas.listen((id) {
        if (mounted && !_ocupado && id == _contextoCarrinho?.idAtendimento) {
          unawaited(listar());
        }
      });
    }
    unawaited(_carregarConfiguracao());
    unawaited(_carregarDisponibilidadeVoz());
    listar();
  }

  @override
  void dispose() {
    _aberturas?.cancel();
    super.dispose();
  }

  Future<void> _carregarConfiguracao() async {
    final servico = Modular.tryGet<ServicoConfigBigchef>();
    if (servico == null) return;
    try {
      if (usuarioProvedor.configbigchef == null) {
        await Future.sync(servico.listarSalva)
            .onError((Object _, StackTrace __) => null);
      }
      await servico.listar(forcarAtualizacao: true);
    } catch (erro, stack) {
      developer.log('Falha ao atualizar a configuração do carrinho',
          name: 'PaginaCarrinho', error: erro, stackTrace: stack);
    }
  }

  Future<void> listar() async {
    final consulta = ++_consulta;
    final contextoCarrinho = _contextoCarrinho;
    try {
      if (contextoCarrinho == null || !contextoCarrinho.valido) {
        throw StateError('Carrinho sem atendimento.');
      }
      await carrinhoProvedor.listarComandasPedidos();
      final resposta = await servicoCardapio.listarPorId(
          contextoCarrinho.idAtendimento, _tipo, "Não");
      if (_tipo == TipoCardapio.comanda || _tipo == TipoCardapio.mesa) {
        final recurso = _tipo == TipoCardapio.comanda
            ? resposta.idComanda
            : resposta.idMesa;
        if (resposta.id != contextoCarrinho.idAtendimento ||
            (contextoCarrinho.idRecurso.isNotEmpty &&
                recurso != contextoCarrinho.idRecurso)) {
          throw StateError(
              'Os dados nao pertencem ao atendimento do carrinho.');
        }
      }
      if (mounted && consulta == _consulta) dados = resposta;
    } catch (erro, stack) {
      // O carrinho e o envio duravel continuam disponiveis com o ultimo
      // retrato valido. A sincronizacao tenta novamente em segundo plano sem
      // interromper o atendimento com um alerta de conectividade local.
      developer.log('Falha ao atualizar dados do atendimento no carrinho',
          name: 'PaginaCarrinho', error: erro, stackTrace: stack);
    } finally {
      if (mounted && consulta == _consulta) setState(() => carregando = false);
    }
    if (mounted &&
        consulta == _consulta &&
        dados != null &&
        widget.contextoVoz != null &&
        !_tentouEnvioVoz) {
      _tentouEnvioVoz = true;
      await WidgetsBinding.instance.endOfFrame;
      if (mounted &&
          ModalRoute.of(context)?.isCurrent == true &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        await _finalizar(voz: true);
      }
    }
  }

  Future<void> removerTodosItensCarrinho() async {
    final sucesso = await carrinhoProvedor.removerComandasPedidos(
        contexto: _contextoCarrinho);

    if (!sucesso) {
      if (mounted) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Ocorreu um erro'),
            showCloseIcon: true,
            backgroundColor: Theme.of(context).colorScheme.error,
            behavior: SnackBarBehavior.floating,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
        );
      }
      return;
    }

    await carrinhoProvedor.listarComandasPedidos();
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _confirmarLimpar() async {
    final cs = Theme.of(context).colorScheme;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        backgroundColor: cs.surfaceContainerHigh,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: cs.errorContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(Icons.delete_sweep_outlined,
                        color: cs.onErrorContainer, size: 22),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text('Esvaziar carrinho',
                        style: TextStyle(
                            fontSize: 17, fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                'Deseja realmente excluir todos os produtos do carrinho?',
                style: TextStyle(fontSize: 14, color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 22),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 18, vertical: 12),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8)),
                    ),
                    child: const Text('Cancelar'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: () => Navigator.pop(ctx, true),
                    icon: const Icon(Icons.delete_outline_rounded, size: 18),
                    label: const Text('Excluir'),
                    style: FilledButton.styleFrom(
                      backgroundColor: cs.error,
                      foregroundColor: cs.onError,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 12),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (ok == true) removerTodosItensCarrinho();
  }

  Future<void> _finalizar({bool voz = false}) async {
    if (_ocupado ||
        _contextoCarrinho == null ||
        carrinhoProvedor.contexto?.chave != _contextoCarrinho?.chave ||
        (carrinhoProvedor.itensCarrinho.listaComandosPedidos.isEmpty &&
            _brindes.isEmpty &&
            !_finalizacao.pedidoRegistrado)) {
      return;
    }
    if (dados == null) {
      if (carregando) return;
      setState(() => carregando = true);
      await listar();
      if (!mounted ||
          _ocupado ||
          carrinhoProvedor.contexto?.chave != _contextoCarrinho?.chave ||
          dados == null) {
        return;
      }
    }
    provedorFinalizarPagamento.idVenda = _contextoCarrinho!.idAtendimento;
    provedorFinalizarPagamento.valor =
        carrinhoProvedor.itensCarrinho.precoTotal;
    provedorFinalizarPagamento.definirContextoDelivery(
      recorrenteVinculado: widget.deliveryDireto ? false : null,
    );
    if (_tipo == TipoCardapio.balcao) {
      final sincronizador = Sincronizador.instancia;
      final vendaLocal =
          _contextoCarrinho!.idAtendimento.startsWith('venda-local:');
      if (vendaLocal || sincronizador?.api.cache?.servidorDisponivel == false) {
        Navigator.push(
          context,
          MaterialPageRoute(
            settings: const RouteSettings(name: 'PaginaFinalizarAcrescimo'),
            builder: (_) => const PaginaFinalizarAcrescimo(),
          ),
        );
        return;
      }
      await _finalizarBalcao();
      return;
    }
    if (_tipo == TipoCardapio.delivery) {
      await _finalizarDelivery();
      return;
    }
    setState(() => isLoading = true);
    final tipo = _tipo;
    final contextoCarrinho = _contextoCarrinho!;
    final dadosPedido = dados!;
    final idMesa = _idMesa;
    final idComanda = _idComanda;
    final idCliente = dadosPedido.idCliente ?? '0';
    try {
      final itens =
          await carrinhoProvedor.obterItensParaFinalizar(contextoCarrinho);
      if (voz &&
          (!identical(widget.contextoVoz, contextoCarrinho) ||
              widget.usuarioVoz != usuarioProvedor.usuario?.id ||
              widget.servidorVoz != (await Apis().getConexao()).servidor ||
              itens.length != 1 ||
              jsonEncode(itens.map((i) => i.toMap()).toList()) !=
                  widget.assinaturaVoz ||
              Sincronizador.instancia == null)) {
        throw StateError(
            'O pedido mudou depois da gravação. Confira o carrinho antes de finalizar.');
      }
      final brindes = _brindes;
      if (itens.isEmpty && brindes.isEmpty && !_finalizacao.pedidoRegistrado) {
        throw StateError('O carrinho nao tem produtos pendentes.');
      }
      // O carrinho local contém somente novas inclusões. O brinde já lançado
      // pela promoção vai na mesma via, sem passar pela inclusão de produtos.
      final preparos = Impressao.prepararComprovanteDePedido(
        produtos: [...itens, ...brindes],
        tipoTela: tipo,
        tipodeentrega: _tipoDeEntrega,
        comanda: dadosPedido.nome ?? '',
        numeroPedido: dadosPedido.numeroPedido ?? '',
        nomeCliente: nomeClienteAtendimento(
            dadosPedido.nomeCliente, dadosPedido.observacaoDoPedido,
            vazio: ''),
        nomeEmpresa: dadosPedido.nomeEmpresa ?? '',
        local: dadosPedido.nomeMesa ?? '',
      );
      if (itens.isEmpty && preparos.isEmpty && !_finalizacao.pedidoRegistrado) {
        throw StateError('Confira a impressora de preparo do brinde.');
      }
      final filaNaApi = brindes.isNotEmpty && preparos.isNotEmpty;
      final sucesso = await _finalizacao.executar(
        registrarPedidoDuravel: Sincronizador.instancia == null
            ? null
            : (mensagens) => Sincronizador.instancia!.guardarPedido(
                contexto: contextoCarrinho,
                itens: itens,
                idMesa: idMesa,
                idComanda: idComanda,
                idCliente: idCliente,
                impressoes: mensagens),
        prepararImpressao: () => preparos,
        registrarPedido: () async {
          final resposta = tipo == TipoCardapio.mesa
              ? await servicoCardapio.inserirProdutosMesa(
                  itens, idMesa, contextoCarrinho.idAtendimento, idCliente,
                  impressoes: filaNaApi ? preparos : const [])
              : await servicoCardapio.inserirProdutosComanda(itens, idMesa,
                  contextoCarrinho.idAtendimento, idComanda, idCliente,
                  impressoes: filaNaApi ? preparos : const []);
          return resposta.$1;
        },
        enviarImpressao: filaNaApi
            ? (_) async {
                server.write(jsonEncode({'tipo': 'PreparoPendente'}));
              }
            : server.enviarImpressoes,
        aoFalharImpressao: server.avisarFalhaImpressao,
        salvarImpressaoAntesDoPedido:
            filaNaApi ? null : server.prepararImpressoes,
        cancelarImpressaoPreparada:
            filaNaApi ? null : server.filaImpressao.cancelarPreparacao,
        limparCarrinho: () async {
          if (!await carrinhoProvedor.removerComandasPedidos(
              contexto: contextoCarrinho)) {
            throw StateError('Nao foi possivel limpar o carrinho finalizado.');
          }
          await carrinhoProvedor.listarComandasPedidos();
        },
      );
      if (!sucesso) {
        throw StateError('Pedido nao registrado.');
      }
      final valorLancado = itens.fold<double>(
        0,
        (total, item) =>
            total +
            (double.tryParse(item.valorVenda.replaceAll(',', '.')) ?? 0) *
                (item.quantidade ?? 1),
      );
      FeedbackUsuario.pedidoFinalizado();
      if (tipo == TipoCardapio.mesa) {
        provedorMesas.registrarPedidoLancado(
          contextoCarrinho.idAtendimento,
          idRecurso: idMesa,
          valorAdicionado: valorLancado,
        );
      } else {
        provedorComanda.registrarPedidoLancado(
          contextoCarrinho.idAtendimento,
          idRecurso: idComanda,
          valorAdicionado: valorLancado,
        );
      }
      server.write(jsonEncode({
        'tipo': tipo.nome,
        'nomeConexao': usuarioProvedor.usuario?.nome ?? ''
      }));
      if (mounted) {
        setState(() => isLoading = false);
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted) return;
        if (widget.retornarParaFinalizacao) {
          _voltarParaCobranca();
        } else {
          Navigator.popUntil(
              context,
              ModalRoute.withName(tipo == TipoCardapio.mesa
                  ? 'PaginaMesas'
                  : 'PaginaComandas'));
        }
      }
    } catch (erro) {
      if (mounted) {
        setState(() => isLoading = false);
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            scrollable: true,
            title: Text(_finalizacao.pedidoRegistrado
                ? 'Pedido ja registrado'
                : 'Nao foi possivel finalizar'),
            content: Text(_finalizacao.pedidoRegistrado
                ? 'A finalizacao ficou pendente. Confira com a cozinha. Toque em Finalizar novamente para concluir a impressao e limpar o carrinho, sem lancar os produtos outra vez.'
                : erro is StateError
                    ? erro.message.toString()
                    : 'Confira a conexao e consulte os itens do pedido antes de tentar novamente.'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Entendi'))
            ],
          ),
        );
      }
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }

  void _voltarParaCobranca() {
    widget.aoConfirmarAdicao?.call();
    Navigator.popUntil(
      context,
      (route) =>
          route.settings.name == 'PaginaFinalizarContaAtendimento' ||
          route.isFirst,
    );
  }

  Future<void> _finalizarBalcao() async {
    final contexto = _contextoCarrinho;
    final dadosPedido = dados;
    if (contexto == null || dadosPedido == null || isLoading) return;

    setState(() => isLoading = true);
    String mensagemFalha = 'Não foi possível preparar a venda de Balcão.';
    try {
      final itens = await carrinhoProvedor.obterItensParaFinalizar(contexto);
      if (itens.isEmpty && !_finalizacao.pedidoRegistrado) {
        throw StateError('O carrinho nao tem produtos pendentes.');
      }
      final idAtual = _idBalcaoPreparado ??
          (int.tryParse(contexto.idAtendimento) != null
              ? contexto.idAtendimento
              : '0');
      final sucesso = await _finalizacao.executar(
        prepararImpressao: () => Impressao.prepararComprovanteDePedido(
          produtos: itens,
          tipoTela: TipoCardapio.balcao,
          tipodeentrega: _tipoDeEntrega,
          comanda: 'Balcão',
          numeroPedido: _numeroPedidoBalcaoPreparado ?? '',
          nomeCliente: nomeClienteAtendimento(
            dadosPedido.nomeCliente,
            dadosPedido.observacaoDoPedido,
            vazio: '',
          ),
          nomeEmpresa: dadosPedido.nomeEmpresa ?? '',
        ),
        registrarPedido: () async {
          final resposta = await servicoCardapio.prepararFinalizacaoBalcao(
            idVenda: idAtual,
            cliente: dadosPedido.idCliente ?? provedorCardapio.idCliente,
            observacao: dadosPedido.observacaoDoPedido ??
                Modular.get<ProvedorBalcao>().observacaoDoPedido,
            tipoDeEntrega: _tipoDeEntrega,
            produtos: itens,
          );
          mensagemFalha = resposta.mensagem;
          if (resposta.sucesso) {
            _idBalcaoPreparado = resposta.idVenda;
            _numeroPedidoBalcaoPreparado = resposta.numeroPedido;
          }
          return resposta.sucesso;
        },
        enviarImpressao: server.enviarImpressoes,
        aoFalharImpressao: server.avisarFalhaImpressao,
        salvarImpressaoAntesDoPedido: server.prepararImpressoes,
        cancelarImpressaoPreparada: server.filaImpressao.cancelarPreparacao,
        limparCarrinho: () async {
          if (!await carrinhoProvedor.removerComandasPedidos(
              contexto: contexto)) {
            throw StateError('Nao foi possivel limpar o carrinho finalizado.');
          }
          await carrinhoProvedor.listarComandasPedidos();
        },
      );
      if (!sucesso || (_idBalcaoPreparado ?? '').isEmpty) {
        throw StateError(mensagemFalha);
      }

      FeedbackUsuario.pedidoFinalizado();
      server.write(jsonEncode({
        'tipo': TipoCardapio.balcao.nome,
        'nomeConexao': usuarioProvedor.usuario?.nome ?? '',
      }));
      if (!mounted) return;
      setState(() => isLoading = false);
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;

      if (widget.retornarParaFinalizacao) {
        _voltarParaCobranca();
        return;
      }

      await Navigator.of(context).push<bool>(MaterialPageRoute(
        settings: const RouteSettings(name: 'PaginaFinalizarContaAtendimento'),
        builder: (_) => PaginaFinalizarContaAtendimento(
          idAtendimento: _idBalcaoPreparado!,
          idComanda: '0',
          idMesa: '0',
          tipo: TipoCardapio.balcao,
        ),
      ));
      if (mounted) {
        Navigator.popUntil(context, ModalRoute.withName('PaginaBalcao'));
      }
    } catch (erro) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(_finalizacao.pedidoRegistrado
              ? 'Venda salva. Toque em Finalizar para concluir a impressão e abrir o recebimento.'
              : erro is StateError
                  ? erro.message.toString()
                  : mensagemFalha),
          backgroundColor: Theme.of(context).colorScheme.error,
          behavior: SnackBarBehavior.floating,
        ));
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }

  Future<void> _finalizarDelivery() async {
    setState(() => isLoading = true);
    try {
      final contexto = _contextoCarrinho!;
      final itens = await carrinhoProvedor.obterItensParaFinalizar(contexto);
      final servicoDelivery = Modular.get<ServicoDelivery>();
      if (!_finalizacao.pedidoRegistrado) {
        _resumoDelivery = carrinhoProvedor.itensCarrinho;
      }
      final sucesso = await _finalizacao.executar(
        prepararImpressao: () => [],
        registrarPedido: () async {
          await servicoDelivery.inserirProdutos(contexto.idAtendimento, itens);
          return true;
        },
        enviarImpressao: (_) async {},
        limparCarrinho: () async {
          if (contexto.idAtendimento.startsWith('delivery-local:')) {
            // A transferencia ao rascunho Delivery ja limpou o snapshot na
            // mesma transacao. Nao apague itens adicionados depois dela.
            await carrinhoProvedor.listarComandasPedidos();
            return;
          }
          // Os itens enviados deixam o rascunho persistido. O resumo permanece
          // visivel se a consulta do pagamento falhar, sem permitir reenvio.
          if (!await carrinhoProvedor.removerComandasPedidos(
              contexto: contexto)) {
            throw StateError(
                'Pedido salvo. Não foi possível limpar o carrinho.');
          }
        },
      );
      if (!sucesso) {
        throw StateError('Não foi possível salvar o pedido.');
      }
      if (widget.modeloRecorrente) {
        FeedbackUsuario.pedidoFinalizado();
        if (!mounted) return;
        setState(() => isLoading = false);
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted) return;
        Navigator.of(context, rootNavigator: true).popUntil((route) =>
            route.settings.name == 'PaginaRecorrentes' || route.isFirst);
        return;
      }
      if (!mounted) return;
      final pedido = await servicoDelivery.pedido(contexto.idAtendimento);
      if (!mounted) return;
      // A lista de Delivery fica atrás desta rota. Publica o pedido já
      // confirmado para ele aparecer imediatamente, mesmo que a listagem
      // geral do servidor ainda leve alguns segundos para incluí-lo.
      servicoDelivery.notificarPedidoAtualizado(pedido);
      if (widget.retornarParaFinalizacao) {
        _voltarParaCobranca();
        return;
      }
      _saldoDelivery = pedido.restante;
      provedorFinalizarPagamento.idVenda = contexto.idAtendimento;
      provedorFinalizarPagamento.valor = _saldoDelivery!;
      provedorFinalizarPagamento.definirContextoDelivery(
        recorrenteVinculado: pedido.recorrenteVinculado ??
            (widget.deliveryDireto ? false : null),
        pagamentoParcial: pedido.possuiPagamentoRegistrado,
        pedido: pedido,
      );
      setState(() => isLoading = false);
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      Navigator.push(
          context,
          MaterialPageRoute(
            settings: const RouteSettings(name: 'PaginaFinalizarAcrescimo'),
            builder: (_) => const PaginaFinalizarAcrescimo(),
          ));
    } catch (e, stack) {
      developer.log('Falha ao abrir pagamento do Delivery',
          name: 'PaginaCarrinho', error: e, stackTrace: stack);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(_finalizacao.pedidoRegistrado
                ? 'Pedido salvo. Não foi possível abrir o pagamento. Toque em Finalizar para tentar novamente, sem reenviar os itens.'
                : e is StateError
                    ? e.message.toString()
                    : 'Não foi possível confirmar o pedido. Confira o Delivery antes de tentar novamente.')));
      }
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }

  Future<void> _enviarPedidoPeloWhats(ItensModeloComandao resumo) async {
    final contexto = _contextoCarrinho;
    if (_ocupado ||
        _tipo != TipoCardapio.delivery ||
        widget.modeloRecorrente ||
        contexto == null) {
      return;
    }

    setState(() => _enviandoPedidoWhats = true);
    try {
      final servico = Modular.get<ServicoDelivery>();
      final pedido = await servico.pedido(contexto.idAtendimento);
      final novosItens = _finalizacao.pedidoRegistrado
          ? const <Modelowordprodutos>[]
          : await carrinhoProvedor.obterItensParaFinalizar(contexto);
      final pedidoParaMensagem = montarConfirmacaoPedidoCarrinho(
        pedido: pedido,
        novosItens: novosItens,
        valorNovosItens: resumo.precoTotal,
        pedidoRegistrado: _finalizacao.pedidoRegistrado,
      );
      final resposta =
          await servico.notificarConfirmacaoPedido(pedidoParaMensagem);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text((resposta['mensagem'] ??
                  'Pedido enviado pelo WhatsApp com sucesso.')
              .toString()),
          backgroundColor: Theme.of(context).colorScheme.primary,
          behavior: SnackBarBehavior.floating,
        ));
    } catch (erro, pilha) {
      developer.log('Falha ao enviar pedido pelo WhatsApp',
          name: 'PaginaCarrinho', error: erro, stackTrace: pilha);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(erro is StateError
              ? erro.message.toString()
              : 'Não foi possível enviar o pedido pelo WhatsApp.'),
          backgroundColor: Theme.of(context).colorScheme.error,
          behavior: SnackBarBehavior.floating,
        ));
    } finally {
      if (mounted) setState(() => _enviandoPedidoWhats = false);
    }
  }

  void _erroSnack() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Ocorreu um erro'),
        showCloseIcon: true,
        backgroundColor: Theme.of(context).colorScheme.error,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AnimatedBuilder(
      animation: carrinhoProvedor,
      builder: (context, _) {
        final resumo =
            _tipo == TipoCardapio.delivery && _finalizacao.pedidoRegistrado
                ? _resumoDelivery ?? carrinhoProvedor.itensCarrinho
                : carrinhoProvedor.itensCarrinho;
        final brindes = _brindes;
        final itens = [...resumo.listaComandosPedidos, ...brindes];
        final possuiCelularCliente =
            celularDeliveryValido(dados?.celularCliente);
        return PopScope(
          canPop: !_ocupado &&
              (!_finalizacao.pedidoRegistrado || _finalizacao.concluido),
          onPopInvokedWithResult: (saiu, _) {
            if (!saiu && !_ocupado) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                content: Text(
                    'Conclua a finalizacao pendente antes de sair do carrinho.'),
              ));
            }
          },
          child: Scaffold(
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
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.shopping_cart_outlined,
                        color: cs.onPrimaryContainer, size: 18),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                      child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('Carrinho',
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0)),
                      Text(
                        '${itens.length} ${itens.length == 1 ? "item" : "itens"}',
                        style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: cs.onSurfaceVariant),
                      ),
                    ],
                  )),
                ],
              ),
              actions: [
                if (!widget.modeloRecorrente && _vozDisponivel)
                  IconButton(
                      tooltip: 'Pedido por voz',
                      onPressed: _ocupado ||
                              carregando ||
                              _finalizacao.pedidoRegistrado
                          ? null
                          : _pedidoVoz,
                      icon: const Icon(Icons.mic_rounded)),
                if (carrinhoProvedor
                    .itensCarrinho.listaComandosPedidos.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: IconButton(
                      tooltip: 'Esvaziar',
                      onPressed: carregando ||
                              _ocupado ||
                              _finalizacao.pedidoRegistrado
                          ? null
                          : _confirmarLimpar,
                      icon: Icon(Icons.delete_sweep_outlined, color: cs.error),
                    ),
                  ),
              ],
            ),
            bottomNavigationBar: (carregando ||
                    (itens.isEmpty && !_finalizacao.pedidoRegistrado))
                ? null
                : SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_tipo == TipoCardapio.delivery &&
                              !widget.modeloRecorrente &&
                              possuiCelularCliente) ...[
                            SizedBox(
                              width: double.infinity,
                              height: 50,
                              child: OutlinedButton.icon(
                                key: const ValueKey(
                                    'enviar-pedido-whats-delivery'),
                                onPressed: _ocupado
                                    ? null
                                    : () => _enviarPedidoPeloWhats(resumo),
                                icon: _enviandoPedidoWhats
                                    ? const SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2.2),
                                      )
                                    : const Icon(Icons.chat_outlined),
                                label: Text(_enviandoPedidoWhats
                                    ? 'Enviando pedido...'
                                    : 'Enviar pedido pelo Whats'),
                                style: OutlinedButton.styleFrom(
                                  side: BorderSide(color: cs.primary),
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8)),
                                  textStyle: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14),
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                          ],
                          BotaoAcaoPedido(
                            carregando: isLoading,
                            habilitado: !_enviandoPedidoWhats,
                            rotulo: widget.modeloRecorrente
                                ? 'Salvar modelo'
                                : brindes.isNotEmpty
                                    ? 'Enviar'
                                    : 'Finalizar',
                            iconeRotulo: Icons.check_circle_outline_rounded,
                            total: (_tipo == TipoCardapio.delivery
                                    ? _saldoDelivery ?? resumo.precoTotal
                                    : carrinhoProvedor.itensCarrinho.precoTotal)
                                .obterReal(),
                            onPressed: _finalizar,
                          ),
                        ],
                      ),
                    )),
            body: IgnorePointer(
              // O Delivery já registrado permanece disponível para
              // conferência. As ações de edição são bloqueadas pelo card.
              ignoring: _ocupado,
              child: carregando && itens.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : itens.isEmpty
                      ? _EstadoVazio(cs: cs)
                      : ListView.builder(
                          itemCount: itens.length + 1,
                          padding: EdgeInsets.fromLTRB(
                            14,
                            16,
                            14,
                            MediaQuery.paddingOf(context).bottom +
                                MediaQuery.textScalerOf(context).scale(
                                    _tipo == TipoCardapio.delivery &&
                                            !widget.modeloRecorrente &&
                                            possuiCelularCliente
                                        ? 160
                                        : 96),
                          ),
                          itemBuilder: (context, posicao) {
                            if (posicao == 0) {
                              return Padding(
                                padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (carregando)
                                      const Padding(
                                        padding: EdgeInsets.only(bottom: 8),
                                        child: LinearProgressIndicator(
                                            minHeight: 2),
                                      ),
                                    Text(
                                        dados?.nome?.trim().isNotEmpty == true
                                            ? dados!.nome!
                                            : _tipo.nome,
                                        key: const ValueKey('destino_carrinho'),
                                        style: const TextStyle(
                                            fontSize: 17,
                                            fontWeight: FontWeight.w700)),
                                    const SizedBox(height: 4),
                                    Text(
                                        brindes.isNotEmpty
                                            ? 'O brinde já está na conta. Toque em Enviar para pedir o preparo.'
                                            : 'Novos itens - ${itens.where((item) => item.conferidoNoCarrinho).length}/${itens.length} conferidos',
                                        style: TextStyle(
                                            color: cs.onSurfaceVariant,
                                            fontSize: 13)),
                                  ],
                                ),
                              );
                            }
                            final index = posicao - 1;
                            final item = itens[index];
                            return CardCarrinho(
                              item: item,
                              idComanda: _idComanda,
                              idMesa: _idMesa,
                              index: index,
                              value: resumo,
                              somenteLeitura: carregando ||
                                  _finalizacao.pedidoRegistrado ||
                                  item.brindePendentePreparo,
                              aoPersonalizarNovoCombo: () =>
                                  _abrirNovoCombo(item),
                              aoExcluirItem: () => setState(() {}),
                              setarQuantidade: (increase) async {
                                final quantidadeAnterior = item.quantidade ?? 1;
                                final novaQuantidade =
                                    quantidadeAnterior + (increase ? 1 : -1);
                                if (novaQuantidade < 1) return false;

                                if (item.ehComboVenda) {
                                  final contexto = _contextoCarrinho;
                                  if (contexto == null ||
                                      !identical(
                                          contexto, carrinhoProvedor.contexto)) {
                                    return false;
                                  }
                                  final atualizado = Modelowordprodutos.fromMap({
                                    ...item.toMap(),
                                    'quantidade': novaQuantidade,
                                  });
                                  return carrinhoProvedor.editar(
                                    atualizado,
                                    index,
                                    contexto: contexto,
                                    original: item,
                                  );
                                }

                                item.quantidade = novaQuantidade;
                                if (mounted) setState(() {});

                                final sucesso =
                                    await carrinhoProvedor.editar(item, index);
                                if (!sucesso) {
                                  item.quantidade = quantidadeAnterior;
                                  if (mounted) setState(() {});
                                  _erroSnack();
                                }
                                return sucesso;
                              },
                            );
                          },
                        ),
            ),
          ),
        );
      },
    );
  }
}

class _EstadoVazio extends StatelessWidget {
  final ColorScheme cs;
  const _EstadoVazio({required this.cs});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHigh,
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.shopping_cart_outlined,
                size: 48, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          Text(
            'Seu carrinho está vazio',
            style: TextStyle(
                fontSize: 16, fontWeight: FontWeight.w700, color: cs.onSurface),
          ),
          const SizedBox(height: 4),
          Text(
            'Adicione itens pelo cardápio',
            style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
