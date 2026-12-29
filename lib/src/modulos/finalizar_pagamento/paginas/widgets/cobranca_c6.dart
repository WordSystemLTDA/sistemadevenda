import 'dart:async';

import 'package:app/src/essencial/api/dio_cliente.dart';
import 'package:app/src/essencial/provedores/usuario/usuario_provedor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../modelos/banco_pix_modelo.dart';
import '../../servicos/servico_c6.dart';
import 'cartao_mercado_pago.dart';
import 'dados_pagador_pix.dart';
import 'envio_pix_whatsapp.dart';
import 'parcelas_c6.dart';

/// Uma referência por tentativa. Reabrir ou repetir após falha de rede
/// consulta a mesma cobrança até o banco confirmar a troca.
class RecebimentoC6 {
  static const avisoBaixa =
      'O banco aprovou o pagamento. Confira o lançamento no caixa antes de cobrar novamente.';
  ServicoC6? _atual;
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
  }) async {
    if (_aberto) return null;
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
    final cobranca = _atual ??= ServicoC6(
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
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Confira a cobrança anterior antes de continuar.')));
      return null;
    }
    _aberto = true;
    try {
      final aprovou = forma.mercadoPagoCartao
          ? await CartaoMercadoPago.abrir(context, centavos, cobranca.consultarCartao)
          : await Navigator.of(context).push<bool>(MaterialPageRoute(
              builder: (_) => PaginaCobrancaC6(cobranca: cobranca, historico: this)));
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
  const PaginaCobrancaC6(
      {super.key, required this.cobranca, required this.historico});
  @override
  State<PaginaCobrancaC6> createState() => _PaginaCobrancaC6State();
}

class _PaginaCobrancaC6State extends State<PaginaCobrancaC6> {
  Timer? _consulta, _relogio;
  DialogRoute<bool>? _dialogo;
  bool _consultando = false,
      _trocando = false,
      _imprimindo = false,
      _encerrada = false;
  bool _sandbox = false, _estimado = false, _parou = false;
  bool _recusado = false, _pedirPagador = false;
  String get _banco => _c.forma.mercadoPagoPix ? 'Mercado Pago' : 'C6';
  int _parcelas = 0, _maximo = 0, _minimo = 0;
  String _codigo = '', _mensagem = '', _aviso = '';
  int? _vencimento;
  DateTime? _limite;
  ServicoC6 get _c => widget.cobranca;
  String get _valor =>
      NumberFormat.simpleCurrency(locale: 'pt_BR').format(_c.centavos / 100);
  bool get _vencido => _limite != null && !DateTime.now().isBefore(_limite!);
  bool get _ativa =>
      mounted &&
      !_encerrada &&
      !_trocando &&
      !_parou &&
      !_vencido &&
      _codigo.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _acompanhar();
    _relogio = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _encerrada || _limite == null) return;
      if (_vencido) _fecharEnvio();
      setState(() {});
    });
  }

  @override
  void dispose() {
    _consulta?.cancel();
    _relogio?.cancel();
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

  Future<void> _acompanhar() async {
    if (_consultando || _encerrada) return;
    _consulta?.cancel();
    _consultando = true;
    final trocar = _trocando;
    var segundos = 5;
    try {
      final dados = await _c.acompanhar(trocar: trocar, parcelas: _parcelas);
      if (!mounted || _encerrada) return;
      final status = dados['status'];
      _sandbox = dados['ambiente'] == 'sandbox';
      if (_c.forma.mercadoPagoPix && status == 'pagador') {
        _pedirPagador = _parou = true;
        _mensagem = dados['mensagem']?.toString() ?? 'Informe os dados do pagador.';
        return;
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
        throw StateError(
            'Confira a cobrança no $_banco antes de receber novamente.');
      }
      _codigo = status == 'pending' ? dados['codigo']?.toString() ?? '' : '';
      if (dados['vence_em'] is int && dados['agora'] is int) {
        _estimado = dados['prazo_estimado'] == true;
        _vencimento = dados['vence_em'];
        _limite = DateTime.now()
            .add(Duration(seconds: _vencimento! - (dados['agora'] as int)));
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
      _mensagem =
          'Sem confirmação do $_banco. Nova consulta automática em instantes.';
      segundos = 10;
    } finally {
      _consultando = false;
      if (mounted && !_encerrada) {
        if (!_ativa) _fecharEnvio();
        setState(() {});
        if (!_parou) {
          _consulta = Timer(
              Duration(seconds: !trocar && _trocando ? 0 : segundos),
              _acompanhar);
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
        _aviso = erro is StateError
            ? erro.message
            : 'Confira a impressora antes de repetir.';
      }
    } finally {
      if (mounted) setState(() => _imprimindo = false);
    }
  }

  Future<void> _usarCodigo() async {
    if (!_ativa) return;
    try {
      if (_c.pix) {
        await Clipboard.setData(ClipboardData(text: _codigo));
        if (mounted) setState(() => _aviso = 'Pix copiado.');
        return;
      }
      final url = Uri.tryParse(_codigo);
      if (url != null &&
          url.scheme == 'https' &&
          await launchUrl(url, mode: LaunchMode.externalApplication)) {
        return;
      }
    } catch (_) {}
    if (mounted) {
      setState(() => _aviso =
          'Não foi possível ${_c.pix ? "copiar o Pix" : "abrir o C6 Pay"}.');
    }
  }

  String get _tempo {
    if (_limite == null || _vencido) return '';
    final tempo = _limite!.difference(DateTime.now());
    return '${_estimado ? "≈ " : ""}${tempo.inMinutes.toString().padLeft(2, "0")}:${(tempo.inSeconds % 60).toString().padLeft(2, "0")}';
  }

  Widget _acao(
          IconData icone, String nome, VoidCallback? acao, DateTime? horario) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FilledButton.icon(
            onPressed: acao,
            icon: Icon(icone),
            label: Text(nome),
            style: FilledButton.styleFrom(
                backgroundColor: horario == null ? null : Colors.green.shade800,
                minimumSize: const Size(0, 46))),
        if (horario != null)
          Text('Último envio às ${DateFormat.Hms().format(horario)}',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall),
      ]);

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final liberarSaida = !_imprimindo &&
        !_trocando &&
        (_parou || _mensagem.isNotEmpty || _codigo.isNotEmpty);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (voltou, _) {
        if (!voltou && liberarSaida) _trocar();
      },
      child: Scaffold(
        appBar: AppBar(
            title: const Text('Finalizar pagamento'),
            automaticallyImplyLeading: false),
        body: SafeArea(
            child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Center(
                    child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(_c.forma.nome,
                            style: tema.textTheme.titleLarge,
                            textAlign: TextAlign.center),
                        if (_c.forma.mercadoPagoPix)
                          Text('Pix · Mercado Pago', style: tema.textTheme.titleSmall, textAlign: TextAlign.center),
                        Text('${_c.titulo}${_sandbox ? " · Sandbox" : ""}',
                            textAlign: TextAlign.center),
                        Text(_valor,
                            style: tema.textTheme.headlineMedium
                                ?.copyWith(fontWeight: FontWeight.bold),
                            textAlign: TextAlign.center),
                        if (_parcelas > 0)
                          Text(planoCreditoC6(_c.centavos, _parcelas),
                              style: tema.textTheme.titleSmall,
                              textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        if (_maximo > 0)
                          ParcelasC6(
                            centavos: _c.centavos,
                            maximo: _maximo,
                            minimo: _minimo,
                            confirmar: _escolherParcelas,
                          ),
                        if (_ativa)
                          Center(
                              child: QrImageView(
                                  data: _codigo,
                                  size: 220,
                                  backgroundColor: Colors.white)),
                        if (!_ativa && !_parou) const LinearProgressIndicator(),
                        const SizedBox(height: 12),
                        if (!_parou)
                          Card(
                              color: tema.colorScheme.surfaceContainerHighest,
                              child: Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Text(
                                      _trocando
                                          ? 'Verificando a troca com o $_banco…'
                                          : _vencido
                                              ? 'Prazo encerrado. Consultando o banco…'
                                              : _codigo.isEmpty
                                                  ? 'Gerando cobrança…'
                                                  : 'Aguardando pagamento  $_tempo',
                                      style: tema.textTheme.titleSmall,
                                      textAlign: TextAlign.center))),
                        if (_pedirPagador)
                          DadosPagadorPix(
                            mensagem: _mensagem,
                            gerar: (dados) {
                              if (!_pedirPagador || _encerrada) return;
                              _c.pagador = dados;
                              setState(() {
                                _mensagem = '';
                                _pedirPagador = _parou = false;
                              });
                              _acompanhar();
                            },
                          )
                        else if (_mensagem.isNotEmpty)
                          Text(_mensagem,
                              style: TextStyle(color: tema.colorScheme.error)),
                        if (_ativa) ...[
                          const SizedBox(height: 12),
                          _acao(
                              Icons.print_outlined,
                              _imprimindo
                                  ? 'Imprimindo…'
                                  : widget.historico._impressao == null
                                      ? 'Imprimir QR Code'
                                      : 'Reimprimir QR Code',
                              _imprimindo ? null : _imprimir,
                              widget.historico._impressao),
                          if (_c.pix) ...[
                            const SizedBox(height: 10),
                            _acao(
                                Icons.chat_outlined,
                                widget.historico._envio == null
                                    ? 'Enviar Pix pelo WhatsApp'
                                    : 'Reenviar Pix pelo WhatsApp',
                                _enviar,
                                widget.historico._envio),
                          ],
                          const SizedBox(height: 10),
                          OutlinedButton.icon(
                              onPressed: _usarCodigo,
                              icon:
                                  Icon(_c.pix ? Icons.copy : Icons.open_in_new),
                              label:
                                  Text(_c.pix ? 'Copiar Pix' : 'Abrir C6 Pay')),
                          if (_aviso.isNotEmpty)
                            Text(_aviso, textAlign: TextAlign.center),
                        ],
                        TextButton.icon(
                            onPressed: liberarSaida ? _trocar : null,
                            icon: const Icon(Icons.swap_horiz),
                            label: Text(_codigo.isEmpty
                                ? 'Voltar'
                                : 'Trocar pagamento')),
                      ]),
                )))),
      ),
    );
  }
}
