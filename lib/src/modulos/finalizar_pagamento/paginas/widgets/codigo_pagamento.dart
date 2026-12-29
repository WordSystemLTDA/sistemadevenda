import 'dart:async';
import 'dart:math' as math;

import 'package:app/src/essencial/widgets/visual_atendimento.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'painel_pagamento.dart';

const _verdePix = Color(0xff16877b);

/// A mesma moldura recebe o Pix copia e cola ou o link de crédito do C6 Pay.
class CodigoPagamento extends StatelessWidget {
  const CodigoPagamento({
    super.key,
    required this.pix,
    required this.codigo,
    required this.ativa,
    required this.abrirLink,
    this.plano = '',
  });

  final bool pix;
  final String codigo, plano;
  final bool Function() ativa;
  final VoidCallback abrirLink;

  Widget _acoes(BuildContext context, Widget espaco) {
    final titulo = Theme.of(context).textTheme.titleMedium;
    if (codigo.isEmpty) {
      return Column(children: [
        Text(pix ? 'Gerando seu Pix…' : 'Gerando link de pagamento…',
            textAlign: TextAlign.center, style: titulo),
        const SizedBox(height: 4),
        const _Instrucao('O QR Code vai aparecer aqui automaticamente.'),
        const _AnimacaoLeitura(pontos: true),
      ]);
    }
    if (pix) return _CopiarPix(key: ValueKey(codigo), codigo: codigo, ativa: ativa);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (plano.isNotEmpty) ...[
        Text(plano, textAlign: TextAlign.center, style: titulo),
        espaco,
      ],
      const _Instrucao('Escaneie o QR Code ou abra o C6 Pay para pagar com cartão.'),
      espaco,
      FilledButton.icon(
          onPressed: abrirLink,
          style: PainelPagamento.botaoPrincipal(context),
          icon: const Icon(Icons.open_in_new_rounded),
          label: const Text('Abrir C6 Pay')),
      espaco,
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final tela = MediaQuery.sizeOf(context);
    final curto = tela.height <= 680 || tela.width <= 350;
    final espaco = SizedBox(height: curto ? 8 : 12);
    final acoes = _acoes(context, espaco);
    final titulo = Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      Icon(pix ? Icons.pix : Icons.credit_card_rounded,
          size: 22, color: pix ? _verdePix : tema.colorScheme.primary),
      const SizedBox(width: 8),
      Flexible(
          child: Text(pix ? 'Pague com Pix' : 'Crédito · C6 Pay',
              textAlign: TextAlign.center,
              style:
                  tema.textTheme.titleMedium?.copyWith(fontSize: 18, fontWeight: FontWeight.w600))),
    ]);
    return Padding(
      padding: EdgeInsets.fromLTRB(curto ? 14 : 18, curto ? 10 : 14, curto ? 14 : 18, 4),
      child: LayoutBuilder(builder: (context, limites) {
        final horizontal = limites.maxWidth >= (tela.height <= 480 ? 460 : 570) &&
            MediaQuery.textScalerOf(context).scale(14) < 21;
        final lado = math.min(
            limites.maxWidth,
            horizontal && tela.height <= 480
                ? (tela.height - 210).clamp(160.0, 216.0)
                : (tela.height - 384).clamp(184.0, 240.0));
        final moldura = RepaintBoundary(
          child: SizedBox.square(
            dimension: lado,
            child: CustomPaint(
              foregroundPainter: _Cantos(tema.colorScheme.primary),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: codigo.isEmpty
                    ? const _AnimacaoLeitura()
                    : QrImageView(
                        data: codigo,
                        size: lado,
                        semanticsLabel: pix ? 'QR Code Pix' : 'QR Code C6 Pay',
                        padding: EdgeInsets.all(lado * .1),
                        backgroundColor: Colors.white),
              ),
            ),
          ),
        );
        if (horizontal) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(children: [
              moldura,
              const SizedBox(width: 20),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [titulo, espaco, acoes])),
            ]),
          );
        }
        return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [titulo, espaco, Center(child: moldura), espaco, acoes]);
      }),
    );
  }
}

class _Instrucao extends StatelessWidget {
  const _Instrucao(this.texto);
  final String texto;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Center(
        child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 304),
            child: Text(texto,
                textAlign: TextAlign.center,
                style: tema.textTheme.bodyMedium
                    ?.copyWith(color: tema.colorScheme.onSurfaceVariant))));
  }
}

class _CopiarPix extends StatefulWidget {
  const _CopiarPix({super.key, required this.codigo, required this.ativa});
  final String codigo;
  final bool Function() ativa;

  @override
  State<_CopiarPix> createState() => _CopiarPixState();
}

class _CopiarPixState extends State<_CopiarPix> {
  Timer? _restaurar;
  bool _aberto = false, _copiado = false, _manual = false;

  @override
  void dispose() {
    _restaurar?.cancel();
    super.dispose();
  }

  Future<void> _copiar() async {
    if (!widget.ativa()) return;
    try {
      await Clipboard.setData(ClipboardData(text: widget.codigo));
      if (!mounted || !widget.ativa()) return;
      setState(() {
        _copiado = true;
        _manual = false;
      });
      _restaurar?.cancel();
      _restaurar =
          Timer(const Duration(milliseconds: 3500), () => setState(() => _copiado = false));
    } catch (_) {
      if (!mounted || !widget.ativa()) return;
      setState(() {
        _copiado = false;
        _manual = _aberto = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _Instrucao(_copiado
          ? 'No app do seu banco, escolha Pix Copia e Cola e cole o código.'
          : 'Escaneie o QR Code ou copie o código para pagar no app do seu banco.'),
      const SizedBox(height: 12),
      FilledButton.icon(
        onPressed: _copiar,
        style: _copiado
            ? PainelPagamento.botaoPrincipal(context).copyWith(
                backgroundColor: WidgetStatePropertyAll(VisualAtendimento.verde(context)),
                foregroundColor: WidgetStatePropertyAll(tema.colorScheme.onPrimary),
              )
            : PainelPagamento.botaoPrincipal(context),
        icon: Icon(_copiado ? Icons.check_rounded : Icons.copy_rounded, size: 20),
        label: Semantics(liveRegion: true, child: Text(_copiado ? 'Pix copiado!' : 'Copiar Pix')),
      ),
      TextButton.icon(
        iconAlignment: IconAlignment.end,
        onPressed: () => setState(() => _aberto = !_aberto),
        icon: Icon(_aberto ? Icons.expand_less : Icons.expand_more, size: 18),
        label: Text(_aberto ? 'Ocultar código Pix' : 'Ver código Pix',
            style: tema.textTheme.labelMedium?.copyWith(color: tema.colorScheme.primary)),
      ),
      if (_aberto) ...[
        if (_manual)
          const _Instrucao(
              'Não foi possível copiar automaticamente. Selecione o código para copiar.'),
        Container(
          padding: const EdgeInsets.all(12),
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
              color: tema.colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(8)),
          child: SelectableText(widget.codigo,
              style: tema.textTheme.bodySmall?.copyWith(fontFamily: 'monospace', height: 1.5)),
        ),
      ],
    ]);
  }
}

class _Cantos extends CustomPainter {
  const _Cantos(this.cor);
  final Color cor;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final borda = RRect.fromRectAndRadius(rect.deflate(1.5), const Radius.circular(15));
    final tinta = Paint()
      ..style = PaintingStyle.stroke
      ..color = cor.withValues(alpha: .16);
    canvas.drawRRect(borda, tinta);
    final canto = size.width * .15;
    canvas.save();
    canvas.clipPath(Path()
      ..addRect(Rect.fromLTWH(0, 0, canto, canto))
      ..addRect(Rect.fromLTWH(size.width - canto, 0, canto, canto))
      ..addRect(Rect.fromLTWH(0, size.height - canto, canto, canto))
      ..addRect(Rect.fromLTWH(size.width - canto, size.height - canto, canto, canto)));
    canvas.drawRRect(
        borda,
        tinta
          ..color = cor
          ..strokeWidth = 3);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Cantos oldDelegate) => oldDelegate.cor != cor;
}

class _AnimacaoLeitura extends StatefulWidget {
  const _AnimacaoLeitura({this.pontos = false});
  final bool pontos;

  @override
  State<_AnimacaoLeitura> createState() => _AnimacaoLeituraState();
}

class _AnimacaoLeituraState extends State<_AnimacaoLeitura> with SingleTickerProviderStateMixin {
  late final _controle = AnimationController(
      vsync: this, duration: Duration(milliseconds: widget.pontos ? 1200 : 1550));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controle.stop();
      _controle.value = .5;
    } else if (!_controle.isAnimating) {
      _controle.repeat(reverse: !widget.pontos);
    }
  }

  @override
  void dispose() {
    _controle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cores = Theme.of(context).colorScheme;
    if (widget.pontos) {
      return SizedBox(
          height: 38,
          child: AnimatedBuilder(
            animation: _controle,
            builder: (context, _) => Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(3, (i) {
                  final fase = ((_controle.value - i * .125) % 1) / .7;
                  final pulso = fase > 1 ? 0.0 : math.sin(fase * math.pi);
                  return Transform.translate(
                      offset: Offset(0, -3 * pulso),
                      child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: Icon(Icons.circle,
                              size: 7, color: cores.primary.withValues(alpha: .35 + .65 * pulso))));
                })),
          ));
    }
    return ColoredBox(
      color: cores.surface,
      child: Stack(alignment: Alignment.center, children: [
        FractionallySizedBox(
            widthFactor: .72,
            heightFactor: .72,
            child: DecoratedBox(
                decoration: BoxDecoration(
                    shape: BoxShape.circle, color: cores.primaryContainer.withValues(alpha: .4)))),
        FractionallySizedBox(
            widthFactor: .62,
            heightFactor: .62,
            child: DecoratedBox(
                decoration: BoxDecoration(shape: BoxShape.circle, color: cores.primaryContainer),
                child: FittedBox(
                    child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Icon(Icons.qr_code_rounded, color: cores.primary))))),
        AnimatedBuilder(
          animation: _controle,
          builder: (_, linha) => Align(
              alignment: Alignment(0, .48 * (2 * Curves.easeInOut.transform(_controle.value) - 1)),
              child: linha),
          child: const FractionallySizedBox(
              widthFactor: .74,
              child: DecoratedBox(
                  decoration: BoxDecoration(
                      gradient: LinearGradient(
                          colors: [Color(0x0016877b), _verdePix, _verdePix, Color(0x0016877b)],
                          stops: [0, .2, .8, 1])),
                  child: SizedBox(height: 3))),
        ),
      ]),
    );
  }
}
