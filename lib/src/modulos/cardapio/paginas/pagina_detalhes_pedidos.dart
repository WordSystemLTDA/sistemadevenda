import 'dart:async';
import 'dart:convert';
import 'package:app/src/essencial/sincronizacao/recebimentos_atendimento.dart';
import 'package:app/src/essencial/sincronizacao/cache_consultas.dart';
import 'package:dio/dio.dart';
import 'package:app/src/modulos/transferencias/servico_transferencias.dart';
import 'package:app/src/modulos/transferencias/transferencia_atendimento.dart';
import 'package:app/src/essencial/widgets/visual_atendimento.dart';
import 'package:app/src/essencial/utils/nome_cliente_atendimento.dart';

import 'package:app/src/app_widget.dart';
import 'package:app/src/essencial/api/socket/atualizacao_agrupada.dart';
import 'package:app/src/essencial/api/socket/server.dart';
import 'package:app/src/essencial/config_sistema.dart';
import 'package:app/src/essencial/utils/impressao.dart';
import 'package:app/src/essencial/widgets/badge_valor_oculto.dart';
import 'package:app/src/essencial/widgets/tempo_aberto.dart';
import 'package:app/src/essencial/servicos/servico_config_bigchef.dart';
import 'package:app/src/essencial/sincronizacao/atendimentos_locais.dart';
import 'package:app/src/essencial/sincronizacao/sincronizador.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_dados_cardapio.dart';
import 'package:app/src/modulos/cardapio/paginas/pagina_acompanhar_pedido.dart';
import 'package:app/src/modulos/cardapio/paginas/pagina_cardapio.dart';
import 'package:app/src/modulos/cardapio/servicos/servico_cardapio.dart';
import 'package:app/src/modulos/comandas/paginas/pagina_comanda_desocupada.dart';
import 'package:app/src/modulos/comandas/provedores/provedor_comandas.dart';
import 'package:app/src/modulos/itens_recorrentes/paginas/pagina_itens_recorrentes.dart';
import 'package:app/src/modulos/mesas/provedores/provedor_mesas.dart';
import 'package:app/src/modulos/finalizar_pagamento/paginas/pagina_finalizar_conta_atendimento.dart';
import 'package:brasil_fields/brasil_fields.dart';
import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';

const Color _corAndamento = Color(0xFF22C55E);
const Color _corFechamento = Color(0xFFF59E0B);

class PaginaDetalhesPedido extends StatefulWidget {
  final String? codigoQrcode;
  final String? idComanda;
  final String? idComandaPedido;
  final String? idMesa;
  final bool? abrirModalFecharDireto;
  final TipoCardapio tipo;
  final Future<Modeloworddadoscardapio>? consultaInicialTag;

  const PaginaDetalhesPedido({
    super.key,
    this.codigoQrcode,
    this.idComanda,
    this.idComandaPedido,
    this.idMesa,
    this.abrirModalFecharDireto,
    this.consultaInicialTag,
    required this.tipo,
  });

  @override
  State<PaginaDetalhesPedido> createState() => _PaginaDetalhesPedidoState();
}

class _PaginaDetalhesPedidoState extends State<PaginaDetalhesPedido>
    with WidgetsBindingObserver {
  final ServicoCardapio servicoCardapio = Modular.get<ServicoCardapio>();
  final ProvedorComanda provedorComanda = Modular.get<ProvedorComanda>();
  final ProvedorMesas provedorMesas = Modular.get<ProvedorMesas>();
  final Server _server = Modular.get<Server>();
  final _atualizacaoDetalhes = AtualizacaoAgrupada(
      intervaloMinimo: const Duration(milliseconds: 750));

  Modeloworddadoscardapio? dados;
  bool carregando = false;
  bool _confirmandoFechamento = false;
  bool _fechandoConta = false;
  bool _reimprimindoComprovante = false;
  bool _preparandoFinalizacao = false;
  String? erroConsulta;
  bool _recuperandoDadosLocais = false;
  Timer? _novaTentativa;
  int _tentativasAutomaticas = 0;
  bool _fechamentoDiretoExibido = false;
  bool _permiteFinalizarConta = false;
  late var _consultaInicialTag = widget.consultaInicialTag;
  String idComanda = '0';
  String idComandaPedido = '0';
  String idMesa = '0';
  String idCliente = '0';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _server.addListener(_aoReceberEventoSocket);
    idComanda = widget.idComanda ?? '0';
    idComandaPedido = widget.idComandaPedido ?? '0';
    idMesa = widget.idMesa ?? '0';
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      listarComandasPedidos();
      _carregarPermissaoFinalizacao();
    });
  }

  @override
  void dispose() {
    _novaTentativa?.cancel();
    _atualizacaoDetalhes.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _server.removeListener(_aoReceberEventoSocket);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed && mounted) {
      listarComandasPedidos();
      unawaited(_carregarPermissaoFinalizacao());
    }
  }

  void _aoReceberEventoSocket() {
    if (!mounted || _reimprimindoComprovante || _fechandoConta) {
      return;
    }
    listarComandasPedidos();
  }

  Future<void> _carregarPermissaoFinalizacao() async {
    try {
      final config = await Modular.get<ServicoConfigBigchef>()
          .listar(forcarAtualizacao: true);
      final permite = widget.tipo == TipoCardapio.mesa
          ? config?.permiteFinalizarMesa == true
          : config?.permiteFinalizarComanda == true;
      if (mounted && permite != _permiteFinalizarConta) {
        setState(() => _permiteFinalizarConta = permite);
      }
    } catch (_) {
      // Na ausência da configuração, a opção permanece segura e desabilitada.
    }
  }

  Future<void> _abrirFinalizacaoConta() async {
    if (!_permiteFinalizarConta ||
        carregando ||
        _preparandoFinalizacao ||
        dados == null) {
      return;
    }

    setState(() => _preparandoFinalizacao = true);
    bool offline = false;
    String idServidor = idComandaPedido;
    String comandaServidor = idComanda;
    String mesaServidor = idMesa;
    try {
      final sincronizador = Sincronizador.instancia;
      Future<Modeloworddadoscardapio> prepararLocal() async {
        if (sincronizador == null) {
          throw StateError('Atualize a conta antes de receber.');
        }
        offline = true;
        idServidor = idComandaPedido;
        return RecebimentosAtendimento(
                sincronizador.banco, sincronizador.escopo)
            .preparar(idComandaPedido, widget.tipo.name);
      }

      Modeloworddadoscardapio atendimentoServidor;
      if (sincronizador != null) {
        await sincronizador.configurar();
        final pendentes = await sincronizador.banco.db.query('operacoes',
            where:
                "escopo = ? AND atendimento = ? AND estado NOT IN ('concluido', 'arquivado', 'registrado')",
            whereArgs: [sincronizador.escopo, idComandaPedido]);
        if (pendentes.any((op) => op['estado'] == 'conflito')) {
          throw StateError(
              'Existe uma alteração com conflito nesta conta. Confira as pendências antes de receber.');
        }
        final recebimento = await RecebimentosAtendimento(
                sincronizador.banco, sincronizador.escopo)
            .detalhePendente(idComandaPedido);
        if (pendentes.isNotEmpty || recebimento != null) {
          atendimentoServidor = await prepararLocal();
        } else {
          idServidor = await AtendimentosLocais(
                  sincronizador.banco, sincronizador.escopo)
              .idServidorParaRecebimento(idComandaPedido);
          try {
            atendimentoServidor = await servicoCardapio
                .listarPorId(idServidor, widget.tipo, 'Não', semCache: true);
          } on DioException catch (erro) {
            if (!CacheConsultas.falhaDeConexao(erro)) rethrow;
            atendimentoServidor = await prepararLocal();
          }
        }
      } else {
        if (AtendimentosLocais.local(idComandaPedido)) {
          throw StateError('A abertura original não foi encontrada.');
        }
        atendimentoServidor =
            await servicoCardapio.listarPorId(idServidor, widget.tipo, 'Não');
      }
      if (atendimentoServidor.id != idServidor ||
          !['Andamento', 'Fechamento'].contains(atendimentoServidor.status)) {
        throw StateError(
            'Esta conta não está mais aberta para recebimento. Atualize a tela.');
      }
      comandaServidor = atendimentoServidor.idComanda ?? comandaServidor;
      mesaServidor = atendimentoServidor.idMesa ?? mesaServidor;
    } on StateError catch (erro) {
      if (mounted) _mostrarErroFinalizacao(erro.message.toString());
      return;
    } catch (_) {
      if (mounted) {
        _mostrarErroFinalizacao(
          'Não foi possível conferir a conta no servidor. '
          'Nenhum pagamento foi realizado. Verifique a conexão e tente novamente.',
        );
      }
      return;
    } finally {
      if (mounted) setState(() => _preparandoFinalizacao = false);
    }

    if (!mounted) return;
    final finalizou = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        settings: const RouteSettings(name: 'PaginaFinalizarContaAtendimento'),
        builder: (_) => PaginaFinalizarContaAtendimento(
          idAtendimento: idServidor,
          offline: offline,
          idComanda: comandaServidor,
          idMesa: mesaServidor,
          tipo: widget.tipo,
        ),
      ),
    );
    if (!mounted || finalizou != true) return;
    if (widget.tipo == TipoCardapio.mesa) {
      provedorMesas.marcarAtendimentoFinalizado(
        idServidor,
        idRecurso: mesaServidor,
      );
    } else {
      provedorComanda.marcarAtendimentoFinalizado(
        idServidor,
        idRecurso: comandaServidor,
      );
    }
    Navigator.pop(context, true);
    _server.write(jsonEncode({'tipo': widget.tipo.nome}));
  }

  void _mostrarErroFinalizacao(String mensagem) {
    final cs = Theme.of(context).colorScheme;
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(mensagem),
        backgroundColor: cs.error,
        behavior: SnackBarBehavior.floating,
      ));
  }

  Future<void> listarComandasPedidos() =>
      _atualizacaoDetalhes.executar(_consultarDetalhes);

  Future<void> _consultarDetalhes() async {
    if (!mounted || carregando || _fechandoConta) return;
    final primeiraCarga = dados == null;
    setState(() => carregando = true);
    try {
      final consultaTag = _consultaInicialTag;
      _consultaInicialTag = null;
      final value = await (consultaTag ??
          servicoCardapio.listarPorId(
              widget.idComandaPedido ?? '0', widget.tipo, 'Não',
              codigoQrcode: widget.codigoQrcode, cachePrimeiro: primeiraCarga));
      if (!mounted) return;
      if (widget.consultaInicialTag != null &&
          (value.id != widget.idComandaPedido ||
              (widget.tipo == TipoCardapio.mesa
                  ? value.idMesa != widget.idMesa
                  : value.idComanda != widget.idComanda))) {
        throw StateError('O atendimento da tag mudou.');
      }
      erroConsulta = null;
      _recuperandoDadosLocais = false;
      _tentativasAutomaticas = 0;
      _novaTentativa?.cancel();
      dados = value;
      idComanda = value.idComanda ?? '0';
      idComandaPedido = value.id ?? '0';
      idMesa = value.idMesa ?? '0';
      idCliente = value.idCliente ?? '0';
    } catch (erro) {
      if (!mounted) return;
      // Atualizações automáticas não interrompem o trabalho. Se o atendimento
      // já foi carregado, os dados locais permanecem na tela e uma nova
      // tentativa acontecerá pelas atualizações seguintes. Na primeira carga,
      // uma queda de conexão aguarda o retrato local sem oferecer uma ação que
      // o usuário não precisa executar.
      final falhaDeConexao =
          erro is DioException && CacheConsultas.falhaDeConexao(erro);
      final atendimentoOffline = Sincronizador.instancia != null &&
          const [TipoCardapio.mesa, TipoCardapio.comanda]
              .contains(widget.tipo) &&
          falhaDeConexao;
      if (dados == null && atendimentoOffline) {
        erroConsulta = null;
        _recuperandoDadosLocais = true;
        _agendarTentativaAutomatica();
      } else {
        _recuperandoDadosLocais = false;
        erroConsulta = dados == null
            ? 'Não foi possível carregar os dados deste atendimento.'
            : null;
      }
    } finally {
      if (mounted) setState(() => carregando = false);
    }
    if (!mounted) return;
    if (erroConsulta == null &&
        dados?.id != null &&
        widget.abrirModalFecharDireto == true &&
        !_fechamentoDiretoExibido) {
      _fechamentoDiretoExibido = true;
      fechar();
    }
  }

  void _agendarTentativaAutomatica() {
    if (_novaTentativa?.isActive == true || _tentativasAutomaticas >= 3) {
      return;
    }
    _tentativasAutomaticas++;
    final espera = Duration(milliseconds: 250 * _tentativasAutomaticas);
    _novaTentativa = Timer(espera, () {
      if (mounted && dados == null && !carregando) {
        listarComandasPedidos();
      }
    });
  }

  Future<bool?> _confirmar({
    required String titulo,
    required String mensagem,
    required Color corAcao,
    required IconData iconeAcao,
    required String labelAcao,
  }) {
    var respondeu = false;
    void responder(BuildContext ctx, bool resposta) {
      if (respondeu) return;
      respondeu = true;
      Navigator.pop(ctx, resposta);
    }

    return showDialog<bool>(
      context: context,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        return Dialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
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
                        color: corAcao.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(iconeAcao, color: corAcao, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(titulo,
                          style: const TextStyle(
                              fontSize: 17, fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(mensagem,
                    style: TextStyle(fontSize: 14, color: cs.onSurfaceVariant)),
                const SizedBox(height: 22),
                Align(
                  alignment: Alignment.centerRight,
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      TextButton(
                        onPressed: () => responder(ctx, false),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 18, vertical: 12),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8)),
                        ),
                        child: const Text('Cancelar'),
                      ),
                      FilledButton.icon(
                        onPressed: () => responder(ctx, true),
                        icon: Icon(iconeAcao, size: 18),
                        label: Text(labelAcao),
                        style: FilledButton.styleFrom(
                          backgroundColor: corAcao,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 20, vertical: 12),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> fechar() async {
    if (_confirmandoFechamento ||
        _fechandoConta ||
        carregando ||
        dados?.status != 'Andamento') {
      return;
    }
    _confirmandoFechamento = true;
    var fechamentoConfirmado = false;
    try {
      final ok = await _confirmar(
        titulo: 'Fechar ${widget.tipo.nome.toLowerCase()}',
        mensagem:
            'Deseja realmente fechar essa ${widget.tipo.nome.toLowerCase()}? O comprovante de consumo será impresso em seguida.',
        corAcao: Theme.of(context).colorScheme.error,
        iconeAcao: Icons.print_outlined,
        labelAcao: 'Fechar',
      );
      if (ok != true || !mounted) return;
      setState(() {
        _confirmandoFechamento = false;
        _fechandoConta = true;
      });

      final atendimento = await servicoCardapio.listarPorId(
        idComandaPedido,
        widget.tipo,
        'Sim',
        codigoQrcode: widget.codigoQrcode,
        semCache: true,
      );
      if (!mounted) return;
      if (atendimento.id != idComandaPedido ||
          atendimento.status != 'Andamento') {
        _mostrarErroFinalizacao(
            'Não foi possível confirmar a conta aberta. Atualize a tela antes de fechar.');
        return;
      }
      final produtos = atendimento.produtos ?? const [];
      final total = double.tryParse(
              (atendimento.valorTotal ?? '0').replaceAll(',', '.')) ??
          0;
      if (produtos.isEmpty && total > 0) {
        _mostrarErroFinalizacao(
            'Não foi possível carregar os itens da conta para impressão. Tente novamente.');
        return;
      }
      final mensagens = _prepararComprovanteDeConsumo(atendimento);
      final resultado = await servicoCardapio.fecharAbrirComanda(
          idComandaPedido, 'Fechamento');
      if (!resultado.sucesso) {
        if (mounted) _mostrarErroFinalizacao(resultado.mensagem);
        return;
      }
      fechamentoConfirmado = true;
      atendimento.status = 'Fechamento';
      if (mounted) setState(() => dados = atendimento);

      var impressaoSalva = false;
      try {
        await _server.enviarImpressoes(mensagens);
        impressaoSalva = true;
      } catch (_) {
        // O fechamento ja foi confirmado; uma falha de impressao nao o desfaz.
      }
      _server.write(jsonEncode({'tipo': widget.tipo.nome}));
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..removeCurrentSnackBar()
          ..showSnackBar(SnackBar(
            content: Text(impressaoSalva
                ? resultado.mensagem
                : 'Conta fechada, mas não foi possível salvar o comprovante de consumo para impressão no caixa.'),
            backgroundColor: impressaoSalva
                ? _corAndamento
                : Theme.of(context).colorScheme.error,
            behavior: SnackBarBehavior.floating,
            showCloseIcon: true,
          ));
      }
    } catch (_) {
      if (mounted) {
        _mostrarErroFinalizacao(fechamentoConfirmado
            ? 'Conta fechada. Não foi possível atualizar a tela; confira as impressões pendentes.'
            : 'Não foi possível fechar a conta. Verifique a conexão e tente novamente.');
      }
    } finally {
      _confirmandoFechamento = false;
      _fechandoConta = false;
      if (mounted) setState(() {});
    }
    if (!mounted || !fechamentoConfirmado) return;
    try {
      if (widget.tipo == TipoCardapio.mesa) {
        await provedorMesas.listarMesas('');
      } else if (widget.tipo == TipoCardapio.comanda) {
        await provedorComanda.listarComandas('');
      }
      await listarComandasPedidos();
    } catch (_) {
      // Mantem os dados do fechamento confirmado ate a proxima atualizacao.
    }
  }

  void abrir() async {
    if (dados!.status == 'Andamento') return;
    final ok = await _confirmar(
      titulo: 'Reabrir ${widget.tipo.nome.toLowerCase()}',
      mensagem:
          'Deseja realmente reabrir essa ${widget.tipo.nome.toLowerCase()}?',
      corAcao: _corAndamento,
      iconeAcao: Icons.lock_open_rounded,
      labelAcao: 'Reabrir',
    );
    if (ok != true || !mounted) return;

    servicoCardapio
        .fecharAbrirComanda(idComandaPedido, 'Andamento')
        .then((value) {
      if (!mounted) return;
      if (value.sucesso) {
        Modular.get<Server>().write(jsonEncode({'tipo': widget.tipo.nome}));
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(value.mensagem),
          backgroundColor: value.sucesso
              ? _corAndamento
              : Theme.of(context).colorScheme.error,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      );
      if (widget.tipo == TipoCardapio.mesa) {
        provedorMesas.listarMesas('');
      } else if (widget.tipo == TipoCardapio.comanda) {
        provedorComanda.listarComandas('');
      }
      listarComandasPedidos();
    });
  }

  void _avisoFechamento() {
    ScaffoldMessenger.of(context).removeCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Comanda está em status de Fechamento'),
        backgroundColor: Theme.of(context).colorScheme.error,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
  }

  List<String> _prepararComprovanteDeConsumo(
      Modeloworddadoscardapio atendimento) {
    final abertura = DateTime.tryParse(atendimento.dataAbertura ?? '');
    final permanencia = abertura == null
        ? ''
        : ConfigSistema.formatarHora(DateTime.now().difference(abertura));
    return Impressao.prepararComprovanteDeConsumo(
      tipoTela: widget.tipo,
      agruparPorDestino: false,
      produtos: atendimento.produtos ?? const [],
      nomelancamento: atendimento.nomelancamento ?? const [],
      somaValorHistorico: atendimento.somaValorHistorico ?? '0',
      celularEmpresa: atendimento.celularEmpresa ?? '',
      cnpjEmpresa: atendimento.cnpjEmpresa ?? '',
      enderecoEmpresa: atendimento.enderecoEmpresa ?? '',
      nomeEmpresa: atendimento.nomeEmpresa ?? '',
      numeroPedido: atendimento.numeroPedido ?? '',
      total: atendimento.valorTotal ?? '0',
      local: widget.tipo == TipoCardapio.mesa
          ? (atendimento.nomeMesa ?? atendimento.nome ?? '')
          : (atendimento.nome ?? ''),
      permanencia: permanencia,
      valorentrega: atendimento.valorentrega ?? '0',
      valortaxadeservico: atendimento.valorTaxaServico ?? '0',
      valordesconto: atendimento.valorDesconto ?? '0',
      codigoCupom: atendimento.codigoCupom,
      descontoCupom: atendimento.descontoCupom,
      valoracrescimo: atendimento.valorAcrescimo ?? '0',
      tipodeentrega: atendimento.tipodeentrega ?? '',
      observacaoDoPedido: atendimento.observacaoDoPedido ?? '',
      comanda: atendimento.nome ?? '',
      nomeCliente: nomeClienteAtendimento(
        atendimento.nomeCliente,
        atendimento.observacaoDoPedido,
      ),
    );
  }

  Future<void> _imprimirComprovanteConsumacao() async {
    if (_reimprimindoComprovante ||
        carregando ||
        _confirmandoFechamento ||
        _fechandoConta ||
        _preparandoFinalizacao) {
      return;
    }
    setState(() => _reimprimindoComprovante = true);
    final id = idComandaPedido;
    try {
      final atendimento = await servicoCardapio.listarPorId(
        id,
        widget.tipo,
        'Sim',
        codigoQrcode: widget.codigoQrcode,
        semCache: true,
        sincronizarCarrinho: false,
      );
      if (!mounted) return;
      if (atendimento.id != id ||
          !['Andamento', 'Fechamento'].contains(atendimento.status)) {
        _mostrarResultadoReimpressao(
            'Esta conta não está mais aberta. Atualize a tela.');
        return;
      }
      final mensagens = _prepararComprovanteDeConsumo(atendimento);
      if (mensagens.isEmpty) {
        _mostrarResultadoReimpressao(
            'Não há itens para imprimir neste atendimento.');
        return;
      }
      await _server.enviarImpressoes(mensagens);
      _mostrarResultadoReimpressao(
          'Impressão do comprovante de consumação solicitada.',
          sucesso: true);
    } catch (_) {
      _mostrarResultadoReimpressao(
          'Não foi possível solicitar a impressão do comprovante de consumação.');
    } finally {
      if (mounted) setState(() => _reimprimindoComprovante = false);
    }
  }

  Future<void> _reimprimirComprovantePreparo() async {
    if (_reimprimindoComprovante || carregando) return;

    final nomeTipo = widget.tipo.nome.toLowerCase();
    final ok = await _confirmar(
      titulo: 'Reimprimir comprovante de preparo',
      mensagem:
          'Todos os itens atuais da $nomeTipo serão enviados novamente para preparo. Deseja continuar?',
      corAcao: Theme.of(context).colorScheme.primary,
      iconeAcao: Icons.print_outlined,
      labelAcao: 'Reimprimir',
    );
    if (ok != true || !mounted || _reimprimindoComprovante) return;

    setState(() => _reimprimindoComprovante = true);
    var mensagem = 'Não foi possível reimprimir o comprovante de preparo.';
    var sucesso = false;
    try {
      final atendimento = await servicoCardapio.listarPorId(
        idComandaPedido,
        widget.tipo,
        'Sim',
        codigoQrcode: widget.codigoQrcode,
      );
      final produtos = atendimento.produtos ?? [];
      if (atendimento.id == null || atendimento.id != idComandaPedido) {
        mensagem = 'Não foi possível confirmar os dados deste atendimento.';
      } else if (produtos.isEmpty) {
        mensagem = 'Não há itens para reimprimir neste atendimento.';
      } else {
        final impressoes = Impressao.prepararComprovanteDePedido(
          produtos: produtos,
          tipoTela: widget.tipo,
          tipodeentrega: atendimento.tipodeentrega ?? '',
          comanda:
              'REIMPRESSÃO - ${atendimento.nome ?? dados!.nome ?? widget.tipo.nome}',
          numeroPedido: atendimento.numeroPedido ?? dados!.numeroPedido ?? '',
          nomeCliente: nomeClienteAtendimento(
            atendimento.nomeCliente,
            atendimento.observacaoDoPedido,
            vazio: '',
          ),
          nomeEmpresa: atendimento.nomeEmpresa ?? dados!.nomeEmpresa ?? '',
          local: atendimento.nomeMesa ?? dados!.nomeMesa ?? '',
        );
        if (impressoes.isEmpty) {
          mensagem =
              'Nenhum item possui uma impressora de preparo configurada.';
        } else {
          await _server.enviarImpressoes(impressoes);
          mensagem = 'Reimpressão do comprovante de preparo solicitada.';
          sucesso = true;
        }
      }
    } catch (_) {
      mensagem = 'Não foi possível reimprimir o comprovante de preparo.';
    } finally {
      if (mounted) setState(() => _reimprimindoComprovante = false);
    }

    _mostrarResultadoReimpressao(mensagem, sucesso: sucesso);
  }

  void _mostrarResultadoReimpressao(String mensagem, {bool sucesso = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(mensagem),
        backgroundColor:
            sucesso ? _corAndamento : Theme.of(context).colorScheme.error,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final nomeTipo = widget.tipo.nome;

    if (dados == null) {
      return Scaffold(
        backgroundColor: VisualAtendimento.superficie(context),
        appBar: AppBar(
          backgroundColor: cs.inversePrimary,
          title: Text('Detalhes da $nomeTipo',
              style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
        body: Center(
            child: _recuperandoDadosLocais
                ? Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const CircularProgressIndicator(),
                      const SizedBox(height: 20),
                      const Text('Abrindo os dados salvos no aparelho…',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 8),
                      Text(
                        'A tela será atualizada automaticamente.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: cs.onSurfaceVariant),
                      ),
                    ]),
                  )
                : erroConsulta == null || carregando
                    ? const CircularProgressIndicator()
                    : Padding(
                        padding: const EdgeInsets.all(24),
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                          Text(erroConsulta!, textAlign: TextAlign.center),
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                              onPressed: listarComandasPedidos,
                              icon: const Icon(Icons.refresh),
                              label: const Text('Tentar novamente')),
                        ]))),
      );
    }

    if (dados!.id == null) {
      return Scaffold(
        backgroundColor: VisualAtendimento.superficie(context),
        appBar: AppBar(
          backgroundColor: cs.inversePrimary,
          title: Text('Detalhes da $nomeTipo',
              style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.not_listed_location_outlined,
                  size: 56, color: cs.onSurfaceVariant),
              const SizedBox(height: 14),
              Text(
                'Não foi possível encontrar essa $nomeTipo',
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      );
    }

    if (dados!.status == 'Transferida') {
      final alvo = AlvoTransferencia(
          id: widget.tipo == TipoCardapio.mesa ? idMesa : idComanda,
          atendimento: idComandaPedido,
          nome: dados!.nome ?? nomeTipo,
          tipo: widget.tipo == TipoCardapio.mesa ? 'mesa' : 'comanda');
      return Scaffold(
        backgroundColor: VisualAtendimento.superficie(context),
        appBar: AppBar(
            backgroundColor: cs.inversePrimary,
            title: Text('Detalhes da $nomeTipo')),
        body: ListView(padding: const EdgeInsets.all(24), children: [
          Icon(Icons.drive_file_move_outline,
              size: 40, color: VisualAtendimento.azul(context)),
          const SizedBox(height: 16),
          const Text('Atendimento transferido',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          const Text(
              'Os pedidos foram movidos para outro atendimento. Esta origem não recebe novos itens.',
              textAlign: TextAlign.center),
          const SizedBox(height: 20),
          OutlinedButton.icon(
              onPressed: () => abrirHistoricoTransferencias(context, alvo),
              icon: const Icon(Icons.history),
              label: const Text('Histórico de transferências')),
        ]),
      );
    }

    final emFechamento = dados!.status == 'Fechamento';
    final corStatus =
        emFechamento ? _corFechamento : VisualAtendimento.verde(context);
    final labelStatus = emFechamento ? 'Em fechamento' : 'Em andamento';

    return Scaffold(
      backgroundColor: VisualAtendimento.superficie(context),
      appBar: AppBar(
        backgroundColor: cs.inversePrimary,
        title: Text('Detalhes da $nomeTipo',
            style: const TextStyle(fontWeight: FontWeight.w600)),
        elevation: 0,
      ),
      body: Stack(
        children: [
          ListView(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 20),
            children: [
              _CabecalhoComanda(
                nome: dados!.nome ?? '',
                cliente: _resolverCliente(),
                statusLabel: labelStatus,
                corStatus: corStatus,
                numeroPedido: dados!.numeroPedido,
                dataAbertura: dados!.dataAbertura,
              ),
              const SizedBox(height: 14),
              _AcoesGrid(
                tipo: widget.tipo,
                onAdicionar: () {
                  if (emFechamento) {
                    _avisoFechamento();
                    return;
                  }
                  if (widget.tipo == TipoCardapio.comanda) {
                    Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => PaginaCardapio(
                            nomeAtendimento: dados!.nome,
                            tipo: TipoCardapio.comanda,
                            idComanda: dados!.idComanda,
                            idMesa: '0',
                            idCliente: dados!.idCliente ?? '0',
                            id: idComandaPedido,
                          ),
                        ));
                  } else {
                    Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => PaginaCardapio(
                            nomeAtendimento: dados!.nome,
                            tipo: TipoCardapio.mesa,
                            idComanda: '0',
                            idMesa: idMesa,
                            idCliente: dados!.idCliente ?? '0',
                            id: idComandaPedido,
                          ),
                        ));
                  }
                },
                onItensRecorrentes: () async {
                  await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => PaginaItensRecorrentes(
                          nomeAtendimento: dados!.nome,
                          identificacaoCliente: _resolverCliente(),
                          idComanda: idComanda,
                          idComandaPedido: idComandaPedido,
                          idMesa: idMesa,
                          tipo: widget.tipo,
                          idCliente: idCliente,
                        ),
                      ));
                  if (context.mounted && ModalRoute.of(context)?.isCurrent == true) {
                    await listarComandasPedidos();
                  }
                },
                onPedidos: () async {
                  await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => PaginaAcompanharPedido(
                          identificacaoCliente: _resolverCliente(),
                          idComanda: idComanda,
                          idComandaPedido: idComandaPedido,
                          idMesa: idMesa,
                          tipo: widget.tipo,
                        ),
                      ));
                  if (context.mounted && ModalRoute.of(context)?.isCurrent == true) {
                    await listarComandasPedidos();
                  }
                },
                onReimprimirPreparo: _reimprimirComprovantePreparo,
                onImprimirConsumacao: _imprimirComprovanteConsumacao,
                onEditar: () {
                  if (emFechamento) {
                    _avisoFechamento();
                    return;
                  }
                  final idRecurso =
                      widget.tipo == TipoCardapio.mesa ? idMesa : idComanda;
                  if (idRecurso != '0') {
                    Navigator.of(context)
                        .push(MaterialPageRoute(
                      builder: (context) => PaginaComandaDesocupada(
                        id: idRecurso,
                        idComandaPedido: idComandaPedido,
                        nome: dados!.nome!,
                        tipo: widget.tipo,
                      ),
                    ))
                        .then((_) {
                      if (mounted) listarComandasPedidos();
                    });
                  }
                },
              ),
              const SizedBox(height: 14),
              _PainelConta(
                emFechamento: emFechamento,
                total: dados!.valorTotal ?? '0',
                onFechar: fechar,
                onAbrir: abrir,
                permitirFinalizar: _permiteFinalizarConta,
                preparandoFinalizacao: _preparandoFinalizacao,
                onFinalizar: _abrirFinalizacaoConta,
              ),
            ],
          ),
          if ((carregando && dados == null) ||
              _fechandoConta ||
              _reimprimindoComprovante ||
              _preparandoFinalizacao)
            Positioned.fill(
              child: ColoredBox(
                color: cs.scrim.withValues(alpha: 0.4),
                child: const Center(child: CircularProgressIndicator()),
              ),
            ),
        ],
      ),
    );
  }

  String _resolverCliente() =>
      nomeClienteAtendimento(dados!.nomeCliente, dados!.observacaoDoPedido);
}

class _CabecalhoComanda extends StatelessWidget {
  final String nome;
  final String cliente;
  final String statusLabel;
  final Color corStatus;
  final String? numeroPedido;
  final String? dataAbertura;

  const _CabecalhoComanda({
    required this.nome,
    required this.cliente,
    required this.statusLabel,
    required this.corStatus,
    this.numeroPedido,
    this.dataAbertura,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 6, 2, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              StatusAtendimento(texto: statusLabel, cor: corStatus),
              if (numeroPedido?.isNotEmpty == true)
                Text('#$numeroPedido',
                    style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
            ]),
        const SizedBox(height: 16),
        Text(nome,
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.person_outline_rounded,
              size: 20, color: cs.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(child: Text(cliente, style: const TextStyle(fontSize: 15))),
        ]),
        const SizedBox(height: 12),
        Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Icon(Icons.schedule_rounded,
                  size: 18, color: cs.onSurfaceVariant),
              Text('Tempo aberta:',
                  style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
              TempoAberto(
                  dataAbertura: dataAbertura,
                  textStyle: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w600)),
            ]),
      ]),
    );
  }
}

class _AcoesGrid extends StatelessWidget {
  final TipoCardapio tipo;
  final VoidCallback onAdicionar;
  final VoidCallback onItensRecorrentes;
  final VoidCallback onPedidos;
  final VoidCallback onReimprimirPreparo;
  final VoidCallback onImprimirConsumacao;
  final VoidCallback onEditar;

  const _AcoesGrid(
      {required this.tipo,
      required this.onAdicionar,
      required this.onItensRecorrentes,
      required this.onPedidos,
      required this.onReimprimirPreparo,
      required this.onImprimirConsumacao,
      required this.onEditar});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FilledButton.icon(
        onPressed: onAdicionar,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Adicionar Produtos'),
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 54),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          textStyle: Theme.of(context)
              .textTheme
              .labelLarge
              ?.copyWith(fontSize: 16, fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
      const SizedBox(height: 12),
      for (final acao in [
        (Icons.history_rounded, 'Itens Recorrentes', onItensRecorrentes),
        (Icons.receipt_long_outlined, 'Pedidos', onPedidos),
        (
          Icons.print_outlined,
          'Reimprimir comprovante de preparo',
          onReimprimirPreparo
        ),
        (
          Icons.receipt_outlined,
          'Imprimir comprovante de consumação',
          onImprimirConsumacao
        ),
        (Icons.edit_outlined, 'Editar ${tipo.nome}', onEditar),
      ]) ...[
        ListTile(
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
          minLeadingWidth: 28,
          leading: Icon(acao.$1, color: cs.primary),
          title: Text(acao.$2,
              style:
                  const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
          trailing:
              Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant),
          onTap: acao.$3,
        ),
        const Divider(height: 1),
      ],
    ]);
  }
}

class _PainelConta extends StatelessWidget {
  final bool emFechamento;
  final String total;
  final VoidCallback onFechar;
  final VoidCallback onAbrir;
  final bool permitirFinalizar;
  final bool preparandoFinalizacao;
  final VoidCallback onFinalizar;

  const _PainelConta(
      {required this.emFechamento,
      required this.total,
      required this.onFechar,
      required this.onAbrir,
      required this.permitirFinalizar,
      required this.preparandoFinalizacao,
      required this.onFinalizar});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 2),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Conta',
            style: TextStyle(fontSize: 14, color: cs.onSurfaceVariant)),
        const SizedBox(height: 6),
        if (usuarioProvedor
                .usuario?.configuracoes?.habilitarVerValorTotalNoApp ==
            'Sim')
          Text((double.tryParse(total) ?? 0).obterReal(),
              style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                  color: VisualAtendimento.verde(context)))
        else
          const BadgeValorOculto(compact: false, label: 'Valor total oculto'),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          key: const ValueKey('acao_conta'),
          onPressed: emFechamento ? onAbrir : onFechar,
          icon: Icon(
              emFechamento ? Icons.lock_open_rounded : Icons.print_outlined),
          label: Text(emFechamento ? 'Reabrir' : 'Fechar conta'),
          style: OutlinedButton.styleFrom(
            foregroundColor:
                emFechamento ? VisualAtendimento.verde(context) : cs.primary,
            minimumSize: const Size(0, 52),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
        ),
        if (permitirFinalizar) ...[
          const SizedBox(height: 10),
          FilledButton.icon(
            key: const ValueKey('finalizar_conta'),
            onPressed: preparandoFinalizacao ? null : onFinalizar,
            icon: preparandoFinalizacao
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.point_of_sale_rounded),
            label: Text(preparandoFinalizacao
                ? 'Conferindo conta...'
                : 'Finalizar Conta'),
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 54),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
              textStyle:
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Receba por pessoa, por produto ou em várias formas.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
          ),
        ],
      ]),
    );
  }
}
