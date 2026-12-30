import 'dart:async';
import 'package:app/src/modulos/delivery/servicos/pix_delivery.dart';

import 'package:app/src/essencial/api/dio_cliente.dart';
import 'package:app/src/essencial/provedores/usuario/usuario_provedor.dart';
import 'package:app/src/essencial/widgets/visual_atendimento.dart';
import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../modelos/banco_pix_modelo.dart';
import '../../servicos/servico_c6.dart';
import 'cartao_mercado_pago.dart';
import 'codigo_pagamento.dart';
import 'envio_pix_whatsapp.dart';
import 'painel_pagamento.dart';
import 'parcelas_c6.dart';

/// Uma referência por tentativa. Reabrir ou repetir após falha de rede
/// consulta a mesma cobrança até o banco confirmar a troca.
class RecebimentoC6 {
  static const avisoBaixa =
      'O banco aprovou o pagamento. Confira o lançamento no caixa antes de cobrar novamente.';
  ServicoC6? _atual;
  static final _avulsas = Expando<ServicoC6>();
  bool adiouPix = false;
  DateTime? _impressao, _envio;
  bool _aberto = false;

  Future<Map<String, String>?> receber(
    BuildContext context, {
    required DioCliente dio,
    required UsuarioProvedor sessao,
    required BancoPixModelo forma,
    required String titulo,
    required String origem,
    required String pedido,
    required int centavos,
    String cliente = '',
    bool offline = false,
    Object? rascunho,
    Map<String,dynamic>? ajustesDelivery,
  }) async {
    if (_aberto) return null;
    adiouPix = false;
    final id = pedido.isEmpty ? 0 : int.tryParse(pedido);
    if (!forma.exigeCobranca ||
        forma.idCadastro <= 0 ||
        offline ||
        id == null ||
        id < 0 ||
        (id == 0 && origem != 'balcao') ||
        centavos <= 0 ||
        sessao.tokenC6.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(sessao.tokenC6.isEmpty
              ? 'Entre novamente com conexão para receber pelo banco.'
              : 'Confira o valor e sincronize o pedido antes de cobrar.')));
      return null;
    }
    final pix = forma.mercadoPagoPix || forma.tipoBancoPix == 7;
    final avulsa = id == 0 && rascunho != null && pix;
    final anterior = _atual ?? (avulsa ? _avulsas[rascunho] : null);
    if (anterior != null && anterior.pix && pix && anterior.sessaoAtiva &&
        anterior.origem == origem && anterior.pedido == id &&
        anterior.forma.id == forma.id && anterior.centavos != centavos) {
      _atual = null;
      _impressao = _envio = null;
    } else if (avulsa && anterior != null && anterior.sessaoAtiva) {
      _atual = anterior;
    }
    final cobranca = _atual ??= ServicoC6(
        anteriorPix: avulsa && anterior?.sessaoAtiva == true ? anterior!.referencia : null,
        dio: dio,
        sessao: sessao,
        forma: forma,
        titulo: titulo,
        centavos: centavos,
        origem: origem,
        pedido: id,
        cliente: cliente);
    if (cobranca.centavos != centavos ||
        cobranca.forma.id != forma.id ||
        cobranca.origem != origem ||
        cobranca.pedido != id ||
        !cobranca.sessaoAtiva) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Confira a cobrança anterior antes de continuar.')));
      return null;
    }
    if (avulsa) _avulsas[rascunho] = cobranca;
    _aberto = true;
    try {
      final aprovou = forma.mercadoPagoCartao
          ? await CartaoMercadoPago.abrir(context, centavos, cobranca.consultarCartao,
              titulo: cobranca.titulo)
          : await Navigator.of(context).push<bool>(MaterialPageRoute(
              builder: (_) => PaginaCobrancaC6(cobranca: cobranca, historico: this,
                adiar: origem == 'delivery' && pix && ajustesDelivery != null ? () async {
                  if (!cobranca.sessaoAtiva) throw StateError('Entre novamente e confira o pedido.');
                  await PixDelivery(dio,sessao,pedido,cobranca.referencia).aguardar(ajustesDelivery);
                  adiouPix = true;
                } : null)));
      if (avulsa && aprovou != null) _avulsas[rascunho] = null;
      if (aprovou == false) {
        _atual = null;
        _impressao = null;
        _envio = null;
      }
      if (aprovou != true || !cobranca.sessaoAtiva) return null;
      return {forma.idCadastro.toString(): cobranca.referencia};
    } finally {
      _aberto = false;
    }
  }
}

class PaginaCobrancaC6 extends StatefulWidget {
  final ServicoC6 cobranca;
  final RecebimentoC6 historico;
  final Future<void> Function()? adiar;
  const PaginaCobrancaC6({super.key, required this.cobranca, required this.historico, this.adiar});
  @override
  State<PaginaCobrancaC6> createState() => _PaginaCobrancaC6State();
}

class _PaginaCobrancaC6State extends State<PaginaCobrancaC6> {
  Timer? _consulta, _relogio;
  final _contagem = ValueNotifier('');
  DialogRoute<bool>? _dialogo;
  bool _consultando = false, _trocando = false, _imprimindo = false, _encerrada = false;
  bool _sandbox = false, _estimado = false, _parou = false;
  bool _recusado = false;
  bool _adiando = false;

  void _voltar() {
    if (_adiando) return;
    if (_c.pix) {
      _concluir(_recusado ? false : null);
    } else {
      _trocar();
    }
  }

  Future<void> _outraVenda() async {
    if (!_ativa || _adiando || _imprimindo || widget.adiar == null) return;
    setState(() => _adiando = true);
    _consulta?.cancel();
    try {
      await widget.adiar!();
      _concluir(null);
    } catch (e) {
      if (!mounted || _encerrada) return;
      setState(() {
        _adiando = false;
        _aviso = e is StateError ? e.message : 'Confira a conexão e tente novamente.';
      });
      unawaited(_acompanhar());
    }
  }
  String get _banco => _c.forma.mercadoPagoPix ? 'Mercado Pago' : 'C6';
  int _parcelas = 0, _maximo = 0, _minimo = 0;
  String _codigo = '', _mensagem = '', _aviso = '';
  int? _vencimento;
  DateTime? _limite;
  ServicoC6 get _c => widget.cobranca;
  String get _valor => NumberFormat.simpleCurrency(locale: 'pt_BR').format(_c.centavos / 100);
  bool get _vencido => _limite != null && !clock.now().isBefore(_limite!);
  bool get _ativa =>
      mounted && !_encerrada && !_trocando && !_parou && !_vencido && _codigo.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _acompanhar();
  }

  @override
  void dispose() {
    _consulta?.cancel();
    _relogio?.cancel();
    _contagem.dispose();
    super.dispose();
  }

  void _fecharEnvio() {
    final dialogo = _dialogo;
    if (dialogo != null && dialogo.isActive) {
      dialogo.navigator?.removeRoute(dialogo);
    }
    _dialogo = null;
  }

  void _concluir(bool? aprovado) {
    if (!mounted || _encerrada) return;
    _encerrada = true;
    _fecharEnvio();
    Navigator.of(context).pop(aprovado);
  }

  void _escolherParcelas(int quantidade) {
    if (_consultando || _encerrada || quantidade > _maximo) return;
    setState(() {
      _parcelas = quantidade;
      _maximo = 0;
      _parou = false;
    });
    _acompanhar();
  }

  Future<void> _acompanhar({bool manual = false}) async {
    if (_consultando || _encerrada || _adiando) return;
    _consulta?.cancel();
    _consultando = true;
    if (manual) setState(() {});
    final trocar = _trocando;
    var segundos = 5;
    try {
      final dados = await _c.acompanhar(trocar: trocar, parcelas: _parcelas);
      if (!mounted || _encerrada || _adiando) return;
      final status = dados['status'];
      _sandbox = dados['ambiente'] == 'sandbox';
      if (_c.forma.mercadoPagoPix && status == 'pagador') {
        throw StateError(
            'Atualize a API do caixa para gerar o Pix do Mercado Pago automaticamente.');
      }
      if (!_c.pix && dados['parcelas'] is int) _parcelas = dados['parcelas'];
      if (!_c.pix && status == 'parcelas') {
        _maximo = (dados['max_parcelas'] as int).clamp(1, 12);
        _minimo = dados['parcela_minima_centavos'] as int;
        _parou = true;
        _mensagem = '';
        return;
      }
      if (status == 'rejected' && !trocar && dados['mensagem'] is String) {
        _recusado = true;
        throw StateError(dados['mensagem']);
      }
      if (status == 'approved' || status == 'rejected') {
        _concluir(status == 'approved');
        return;
      }
      if (status == 'incerta') {
        throw StateError('Confira a cobrança no $_banco antes de receber novamente.');
      }
      _codigo = status == 'pending' ? dados['codigo']?.toString() ?? '' : '';
      if (dados['vence_em'] is int && dados['agora'] is int) {
        _estimado = dados['prazo_estimado'] == true;
        _vencimento = dados['vence_em'];
        _limite = clock.now().add(Duration(seconds: _vencimento! - (dados['agora'] as int)));
      }
      if (trocar) _trocando = false;
      _mensagem = trocar
          ? 'O $_banco ainda não confirmou a troca. Confira o pagamento antes de tentar novamente.'
          : '';
    } on StateError catch (erro) {
      if (!mounted || _encerrada) return;
      _mensagem = erro.message;
      _codigo = '';
      _parou = true;
      _trocando = false;
    } catch (_) {
      if (!mounted || _encerrada) return;
      // Uma troca pode ter sido efetivada mesmo se a resposta se perder.
      // Consulte a mesma referência antes de voltar a oferecer o QR.
      if (trocar) {
        _trocando = false;
        _codigo = '';
      }
      _mensagem = 'Sem confirmação do $_banco. Nova consulta automática em instantes.';
      segundos = 10;
    } finally {
      _consultando = false;
      if (mounted && !_encerrada && !_adiando) {
        if (!_ativa) _fecharEnvio();
        _atualizarRelogio();
        setState(() {});
        if (!_parou) {
          _consulta = Timer(Duration(seconds: !trocar && _trocando ? 0 : segundos), _acompanhar);
        }
      }
    }
  }

  void _trocar() {
    if (_imprimindo || _trocando) return;
    if (_parou || _codigo.isEmpty) {
      _concluir(_recusado ? false : null);
      return;
    }
    setState(() => _trocando = true);
    _acompanhar();
  }

  Future<void> _enviar() async {
    if (!_ativa || _dialogo != null) return;
    final dialogo = _dialogo = DialogRoute<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => EnvioPixWhatsapp(
            acao: _c.whatsapp,
            ativa: () => _ativa,
            resumo: '${_c.titulo} · $_valor${_sandbox ? " · Sandbox" : ""}'));
    final enviado = await Navigator.of(context).push(dialogo);
    _dialogo = null;
    if (!_ativa || enviado != true) return;
    setState(() => widget.historico._envio = DateTime.now());
  }

  Future<void> _imprimir() async {
    if (!_ativa || _imprimindo) return;
    setState(() {
      _imprimindo = true;
      _aviso = '';
    });
    try {
      await _c.imprimir(_vencimento, () => _ativa);
      if (_ativa) widget.historico._impressao = DateTime.now();
    } catch (erro) {
      if (_ativa) {
        _aviso = erro is StateError ? erro.message : 'Confira a impressora antes de repetir.';
      }
    } finally {
      if (mounted) setState(() => _imprimindo = false);
    }
  }

  Future<void> _abrirLink() async {
    if (!_ativa || _c.pix) return;
    try {
      final url = Uri.tryParse(_codigo);
      if (url != null &&
          url.scheme == 'https' &&
          await launchUrl(url, mode: LaunchMode.externalApplication)) {
        return;
      }
    } catch (_) {}
    if (_ativa) setState(() => _aviso = 'Não foi possível abrir o C6 Pay.');
  }

  void _atualizarRelogio() {
    _relogio?.cancel();
    final restante = _limite?.difference(clock.now()) ?? Duration.zero;
    if (restante <= Duration.zero || _parou || _trocando) {
      _contagem.value = '';
      return;
    }
    final segundos = (restante.inMicroseconds / Duration.microsecondsPerSecond).ceil();
    final minutos = (segundos ~/ 60).toString().padLeft(2, '0');
    final resto = (segundos % 60).toString().padLeft(2, '0');
    _contagem.value = '${_estimado ? "≈ " : ""}$minutos:$resto';
    // Alinha cada virada ao prazo do banco, mesmo após uma consulta demorada.
    _relogio = Timer(restante - Duration(seconds: segundos - 1), () {
      if (!mounted || _encerrada) return;
      _atualizarRelogio();
      if (_vencido) {
        _fecharEnvio();
        setState(() {});
      }
    });
  }

  String get _situacao {
    if (_trocando) return 'Verificando troca';
    if (_maximo > 0) return 'Escolha as parcelas';
    if (_recusado) return 'Pagamento recusado';
    if (_parou) return 'Pagamento não confirmado';
    if (_vencido) return 'Prazo encerrado';
    if (_mensagem.isNotEmpty) return 'Conferindo pagamento';
    return _ativa ? 'Aguardando pagamento' : 'Preparando pagamento';
  }

  Widget _conteudo() {
    if (_maximo > 0) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: ParcelasC6(
          centavos: _c.centavos,
          maximo: _maximo,
          minimo: _minimo,
          confirmar: _escolherParcelas,
        ),
      );
    }
    if (_trocando || _parou || _vencido || (!_ativa && _mensagem.isNotEmpty)) {
      final texto = _trocando
          ? 'Verificando a troca com o $_banco…'
          : _parou
              ? _mensagem
              : _vencido
                  ? 'Consultando o banco. Se já pagou, aguarde a confirmação.'
                  : _mensagem;
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(children: [
          if (_parou)
            Icon(Icons.error_outline_rounded, color: Theme.of(context).colorScheme.error, size: 40)
          else
            const CircularProgressIndicator(),
          const SizedBox(height: 16),
          Text(texto, textAlign: TextAlign.center),
        ]),
      );
    }
    return CodigoPagamento(
      pix: _c.pix,
      codigo: _codigo,
      ativa: () => _ativa,
      abrirLink: _abrirLink,
      plano: _parcelas > 0 ? planoCreditoC6(_c.centavos, _parcelas) : '',
    );
  }

  Widget _acao(IconData icone, String nome, VoidCallback? acao, [DateTime? horario]) {
    final cor = horario == null ? null : VisualAtendimento.verde(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      OutlinedButton.icon(
        onPressed: acao,
        style: PainelPagamento.botaoSecundario(context),
        icon: Icon(icone, color: cor),
        label: Text(nome, textAlign: TextAlign.center, style: TextStyle(color: cor)),
      ),
      if (horario != null)
        Text('Último envio às ${DateFormat.Hms().format(horario)}',
            textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
    ]);
  }

  Widget _acoes(bool liberarSaida) {
    final historico = widget.historico;
    final trocar = _acao(Icons.swap_horiz_rounded, _codigo.isEmpty ? 'Voltar' : _c.pix ? 'Cancelar Pix' : 'Trocar pagamento',
        liberarSaida ? _trocar : null);
    if (_adiando) return const Center(child: CircularProgressIndicator());
    if (!_ativa) return liberarSaida ? trocar : const SizedBox.shrink();
    final imprimir = _acao(
        Icons.print_outlined,
        _imprimindo
            ? 'Imprimindo…'
            : historico._impressao == null
                ? 'Imprimir QR Code'
                : 'Reimprimir QR Code',
        _imprimindo ? null : _imprimir,
        historico._impressao);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_c.pix) ...[
        if (widget.adiar != null && _c.origem == 'delivery') ...[
          FilledButton.icon(onPressed: _imprimindo ? null : _outraVenda,
            icon: const Icon(Icons.add_shopping_cart),
            label: const Text('Continuar outra venda')),
          const SizedBox(height: 8),
        ],
        _acao(
            Icons.chat_outlined,
            historico._envio == null ? 'Enviar Pix pelo WhatsApp' : 'Reenviar Pix pelo WhatsApp',
            _enviar,
            historico._envio),
        const SizedBox(height: 8),
      ],
      LayoutBuilder(builder: (context, limites) {
        final escala = MediaQuery.textScalerOf(context).scale(14) / 14;
        if (limites.maxWidth < 344 * escala) {
          return Column(children: [imprimir, const SizedBox(height: 8), trocar]);
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: imprimir),
          const SizedBox(width: 8),
          Expanded(child: trocar),
        ]);
      }),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final liberarSaida =
        !_imprimindo && !_trocando && (_parou || _mensagem.isNotEmpty || _codigo.isNotEmpty);
    final provedor = _c.forma.mercadoPagoPix
        ? 'Pix · Mercado Pago'
        : _c.pix
            ? 'Pix · C6 Bank'
            : 'Crédito · C6 Bank';
    final gerando = !_parou && !_trocando && !_vencido && _mensagem.isEmpty;
    final aviso = _c.pix
        ? widget.adiar != null
            ? 'O Pix continua válido. Você pode abri-lo de novo em Aguardando.'
            : 'A confirmação do $_banco é automática. Mantenha esta tela aberta após o pagamento.'
        : 'Após pagar no C6 Pay, volte a esta tela para acompanhar a confirmação.';
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (voltou, _) {
        if (!voltou && liberarSaida) _voltar();
      },
      child: Scaffold(
        appBar: barraPagamento(context,
            titulo: _c.titulo,
            voltar: liberarSaida ? _voltar : null,
            exibirAtualizar: _c.pix || _ativa,
            atualizar: _ativa && !_consultando ? () => _acompanhar(manual: true) : null),
        body: SafeArea(
            child: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: Center(
              child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              ValueListenableBuilder<String>(
                valueListenable: _contagem,
                // O relógio não deve gerar novamente a imagem nem mover a seleção do Pix.
                child: _conteudo(),
                builder: (context, tempo, conteudo) => PainelPagamento(
                  centavos: _c.centavos,
                  situacao: _situacao,
                  tempo: _trocando ? '' : tempo,
                  sandbox: _sandbox,
                  aviso: _ativa || gerando ? aviso : '',
                  child: conteudo!,
                ),
              ),
              if (_ativa && (_mensagem.isNotEmpty || _aviso.isNotEmpty))
                Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text([_mensagem, _aviso].where((s) => s.isNotEmpty).join('\n'),
                        textAlign: TextAlign.center,
                        style: tema.textTheme.bodyMedium?.copyWith(color: tema.colorScheme.error))),
              const SizedBox(height: 12),
              _acoes(liberarSaida),
              const SizedBox(height: 12),
              Tooltip(
                  message: _c.forma.nome,
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(Icons.lock_outline_rounded,
                        size: 14, color: tema.colorScheme.onSurfaceVariant),
                    const SizedBox(width: 4),
                    Flexible(
                        child: Text(provedor,
                            style: tema.textTheme.bodySmall
                                ?.copyWith(color: tema.colorScheme.onSurfaceVariant))),
                  ])),
            ]),
          )),
        )),
      ),
    );
  }
}
