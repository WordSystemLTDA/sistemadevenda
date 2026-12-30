import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:app/src/modulos/finalizar_pagamento/paginas/widgets/envio_pix_whatsapp.dart';
import '../../servicos/pix_delivery.dart';
import 'dica_consulta_pagamento_delivery.dart';

class PixPendenteDelivery extends StatefulWidget {
  const PixPendenteDelivery(
      {super.key,
      required this.pix,
      required this.dados,
      required this.atualizar});
  final PixDelivery pix;
  final Map<String, dynamic> dados;
  final Future<void> Function() atualizar;

  @override
  State<PixPendenteDelivery> createState() => _PixPendenteDeliveryState();
}

class _PixPendenteDeliveryState extends State<PixPendenteDelivery> {
  @override
  void initState() {
    super.initState();
    _acompanhar();
  }

  @override
  void didUpdateWidget(PixPendenteDelivery oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pix.referencia != widget.pix.referencia) _acompanhar();
  }

  Future<void> _acompanhar() async {
    final ref = widget.pix.referencia;
    await widget.pix.acompanhar();
    if (mounted && ref == widget.pix.referencia) await widget.atualizar();
  }

  @override
  Widget build(BuildContext context) {
    final aprovado = widget.dados['estado'] == 'approved';
    final banco = widget.dados['tipo'] == 5 ? 'Mercado Pago' : 'C6 Bank';
    final valor = NumberFormat.simpleCurrency(locale: 'pt_BR')
        .format((widget.dados['centavos'] as num) / 100);
    final botao = OutlinedButton.icon(
      icon: const Icon(Icons.qr_code_2, size: 20),
      label: Text(
          aprovado
              ? 'Pix aprovado · Conferir baixa'
              : 'Pix Pendente · $valor\nAbrir ou compartilhar',
          textAlign: TextAlign.center),
      onPressed: () async {
        await showDialog<void>(
            context: context,
            builder: (_) =>
                _ConsultaPix(pix: widget.pix, valor: valor, banco: banco));
        if (mounted) await widget.atualizar();
      },
    );
    if (aprovado) return botao;
    return DicaConsultaPagamentoDelivery(tipo: '${widget.dados['tipo']}', child: botao);
  }
}

class _ConsultaPix extends StatefulWidget {
  const _ConsultaPix(
      {required this.pix, required this.valor, required this.banco});
  final PixDelivery pix;
  final String valor, banco;
  @override
  State<_ConsultaPix> createState() => _ConsultaPixState();
}

class _ConsultaPixState extends State<_ConsultaPix> {
  Timer? _timer;
  String _codigo = '', _aviso = 'Consultando o Pix…';
  bool _ocupado = false, _sandbox = false;
  DateTime? _vence;

  @override
  void initState() {
    super.initState();
    _consultar();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  bool get _ativo =>
      mounted &&
      _codigo.isNotEmpty &&
      (_vence == null || DateTime.now().isBefore(_vence!));

  Future<void> _consultar({bool cancelar = false}) async {
    if (_ocupado) return;
    _timer?.cancel();
    setState(() {
      _ocupado = true;
      if (cancelar) _codigo = '';
    });
    try {
      final dados =
          await widget.pix.executar(cancelar ? 'cancelar' : 'consultar');
      if (!mounted) return;
      _sandbox = dados['ambiente'] == 'sandbox';
      _codigo = dados['status'] == 'pending'
          ? (dados['codigo'] ?? '').toString()
          : '';
      if (dados['vence_em'] is int && dados['agora'] is int) {
        _vence = DateTime.now()
            .add(Duration(seconds: dados['vence_em'] - dados['agora']));
      }
      _aviso = switch (dados['status']) {
        'approved' => 'Pix recebido e lançado.',
        'rejected' => 'Pix cancelado ou vencido.',
        'pending' when _ativo => 'Aguardando pagamento',
        _ => 'Confira o pagamento antes de cobrar novamente.',
      };
      if (_ativo) {
        final tempo = _vence?.difference(DateTime.now());
        _timer = Timer(
            tempo != null && tempo.inSeconds < 8
                ? tempo
                : const Duration(seconds: 8),
            _consultar);
      }
    } catch (e) {
      _codigo = '';
      _aviso = e is StateError
          ? e.message
          : 'Não foi possível consultar o banco. Tente novamente.';
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _cancelar() async {
    final sim = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
              title: const Text('Cancelar este Pix?'),
              content: const Text(
                  'O QR Code compartilhado deixará de funcionar após a confirmação do banco.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Voltar')),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Cancelar Pix')),
              ],
            ));
    if (mounted && sim == true && _ativo) await _consultar(cancelar: true);
  }

  Future<void> _enviar() async {
    if (!_ativo) return;
    final pix = widget.pix;
    await showDialog<bool>(
        context: context,
        builder: (_) => EnvioPixWhatsapp(
              acao: (destino, [celular]) => pix.executar('whatsapp', envio: {
                'destinatario': destino,
                if (celular != null) 'celular': celular
              }),
              ativa: () => _ativo,
              resumo: 'Pix · ${widget.banco} · ${widget.valor}',
            ));
  }

  @override
  Widget build(BuildContext context) {
    final ativo = _ativo;
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      title: Text('Pix · ${widget.banco}'),
      content: SizedBox(
          width: 340,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Delivery #${widget.pix.pedido} · ${widget.valor}',
                style: Theme.of(context).textTheme.titleMedium),
            if (_sandbox) const Text('Ambiente de testes'),
            const SizedBox(height: 8),
            Text(_aviso, textAlign: TextAlign.center),
            if (ativo) ...[
              const SizedBox(height: 12),
              SizedBox.square(dimension: (MediaQuery.sizeOf(context).width - 80).clamp(100.0, 264.0).toDouble(),
                  child: QrImageView(
                      data: _codigo,
                      backgroundColor: Colors.white,
                      semanticsLabel: 'Pix do Delivery')),
              const SizedBox(height: 12),
              FilledButton.icon(
                  onPressed: () async {
                    if (!_ativo) return;
                    await Clipboard.setData(ClipboardData(text: _codigo));
                    if (mounted) setState(() => _aviso = 'Pix copiado');
                  },
                  icon: const Icon(Icons.copy),
                  label: const Text('Copiar Pix')),
              OutlinedButton.icon(
                  onPressed: _enviar,
                  icon: const Icon(Icons.chat_outlined),
                  label: const Text('Enviar pelo WhatsApp')),
              TextButton(
                  onPressed: _ocupado ? null : _cancelar,
                  child: const Text('Cancelar Pix')),
            ],
          ])),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Fechar'))
      ],
    );
  }
}
