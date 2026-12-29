import 'package:app/src/essencial/widgets/visual_atendimento.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

AppBar barraPagamento(
  BuildContext context, {
  required String titulo,
  required VoidCallback? voltar,
  VoidCallback? atualizar,
  bool exibirAtualizar = false,
}) {
  final tema = Theme.of(context);
  final cores = tema.colorScheme;
  return AppBar(
    backgroundColor: cores.primaryContainer,
    foregroundColor: cores.onPrimaryContainer,
    centerTitle: false,
    titleSpacing: 0,
    leading: IconButton(
      tooltip: 'Voltar',
      onPressed: voltar,
      icon: const Icon(Icons.arrow_back_rounded),
    ),
    title: FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Finalizar pagamento', style: tema.textTheme.titleMedium?.copyWith(
          color: cores.onPrimaryContainer, fontWeight: FontWeight.bold)),
        Text(titulo, style: tema.textTheme.bodySmall?.copyWith(
          color: cores.onSurfaceVariant)),
      ]),
    ),
    actions: [
      if (exibirAtualizar)
        IconButton(
          tooltip: 'Atualizar pagamento',
          onPressed: atualizar,
          icon: const Icon(Icons.refresh_rounded),
        )
      else
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 12),
          child: Icon(Icons.lock_outline_rounded, size: 20),
        ),
    ],
  );
}

class PainelPagamento extends StatelessWidget {
  const PainelPagamento({
    super.key,
    required this.centavos,
    required this.situacao,
    required this.sandbox,
    required this.child,
    this.tempo = '',
    this.aviso = '',
    this.formulario = false,
  });

  final int centavos;
  final String situacao, tempo, aviso;
  final bool sandbox, formulario;
  final Widget child;

  static const formato = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(12)),
  );

  static ButtonStyle botaoPrincipal(BuildContext context) => FilledButton.styleFrom(
    minimumSize: const Size(0, 50),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    shape: formato,
    textStyle: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
  );

  static ButtonStyle botaoSecundario(BuildContext context) => OutlinedButton.styleFrom(
    backgroundColor: VisualAtendimento.superficie(context),
    side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
    minimumSize: const Size(0, 44),
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
    shape: formato,
    iconSize: 19,
  );

  @override
  Widget build(BuildContext context) {
    final cores = Theme.of(context).colorScheme;
    return Material(
      color: VisualAtendimento.superficie(context),
      clipBehavior: Clip.antiAlias,
      shape: formato.copyWith(side: BorderSide(
        color: cores.outlineVariant.withValues(alpha: .7))),
      child: LayoutBuilder(builder: (context, limites) {
        // Com o teclado aberto, deixe a maior parte da altura para a WebView.
        final compacto = formulario && limites.maxHeight < 400;
        return Column(
          mainAxisSize: formulario ? MainAxisSize.max : MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Resumo(
              centavos: centavos,
              situacao: situacao,
              tempo: tempo,
              sandbox: sandbox,
              compacto: compacto,
            ),
            if (formulario) Expanded(child: child) else child,
            if (aviso.isNotEmpty) _Aviso(aviso),
          ],
        );
      }),
    );
  }
}

class _Resumo extends StatelessWidget {
  const _Resumo({
    required this.centavos,
    required this.situacao,
    required this.tempo,
    required this.sandbox,
    required this.compacto,
  });

  final int centavos;
  final String situacao, tempo;
  final bool sandbox, compacto;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = tema.colorScheme;
    final escuro = tema.brightness == Brightness.dark;
    final cor = escuro ? cores.primaryContainer : cores.primary;
    final texto = escuro ? cores.onPrimaryContainer : cores.onPrimary;
    final valor = NumberFormat.simpleCurrency(locale: 'pt_BR').format(centavos / 100);
    final curto = MediaQuery.sizeOf(context).height <= 680;
    final rotulo = tema.textTheme.bodySmall?.copyWith(color: texto);
    final destaque = tema.textTheme.titleMedium?.copyWith(
      color: texto, fontWeight: FontWeight.bold,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color.lerp(cor, escuro ? cores.surface : cores.onPrimaryContainer, .7)!, cor],
        ),
      ),
      child: CustomPaint(
        painter: _Arcos(texto.withValues(alpha: .08)),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: curto ? 14 : 18,
            vertical: compacto ? 4 : curto ? 10 : 12),
          child: compacto
              ? FittedBox(fit: BoxFit.scaleDown, child: Text(
                  '${sandbox ? "Sandbox · " : ""}$valor', style: destaque))
              : LayoutBuilder(builder: (context, limites) {
                  final total = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        const Icon(Icons.circle, size: 8, color: Color(0xffffdb93)),
                        const SizedBox(width: 8),
                        Expanded(child: Text(sandbox && tempo.isNotEmpty ? 'Sandbox · $situacao' : situacao,
                          style: rotulo?.copyWith(fontWeight: FontWeight.w500, fontSize: curto ? 12 : 13))),
                      ]),
                      const SizedBox(height: 2),
                      FittedBox(fit: BoxFit.scaleDown, child: Text(valor,
                        style: destaque?.copyWith(fontSize: curto ? 24 : 28,
                          height: 1.2, letterSpacing: -.7))),
                    ],
                  );
                  if (tempo.isEmpty && !sandbox) return total;
                  final prazo = Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(tempo.isEmpty ? 'Sandbox' : 'Tempo restante', style: rotulo),
                    const SizedBox(height: 3),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: texto.withValues(alpha: .14),
                        borderRadius: BorderRadius.circular(8)),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 10),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(tempo.isEmpty ? Icons.science_outlined : Icons.schedule,
                              color: texto, size: 17),
                          const SizedBox(width: 6),
                          Text(tempo.isEmpty ? 'Teste' : tempo, style: destaque),
                        ]),
                      ),
                    ),
                  ]);
                  final escala = MediaQuery.textScalerOf(context).scale(13) / 13;
                  if (limites.maxWidth < 245 * escala) {
                    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      total, const SizedBox(height: 8),
                      FittedBox(fit: BoxFit.scaleDown, child: prazo),
                    ]);
                  }
                  return Row(children: [
                    Expanded(child: total), const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: limites.maxWidth * .45),
                      child: FittedBox(fit: BoxFit.scaleDown, child: prazo)),
                  ]);
                }),
        ),
      ),
    );
  }
}

class _Arcos extends CustomPainter {
  const _Arcos(this.cor);
  final Color cor;

  @override
  void paint(Canvas canvas, Size size) {
    final tinta = Paint()..color = cor..style = PaintingStyle.stroke;
    final centro = Offset(size.width * 1.04, -size.height * .65);
    canvas.clipRect(Offset.zero & size);
    for (double r = 32; r < size.longestSide * 2; r += 32) {
      canvas.drawCircle(centro, r, tinta);
    }
  }

  @override
  bool shouldRepaint(_Arcos oldDelegate) => oldDelegate.cor != cor;
}

class _Aviso extends StatelessWidget {
  const _Aviso(this.texto);
  final String texto;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = tema.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(children: [
        CustomPaint(painter: _Tracejado(cores.outlineVariant),
          child: const SizedBox(width: double.infinity, height: 1)),
        const SizedBox(height: 12),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.info_outline, size: 17, color: cores.primary),
          const SizedBox(width: 8),
          Expanded(child: Text(texto, style: tema.textTheme.bodySmall
              ?.copyWith(height: 1.5, color: cores.onSurfaceVariant))),
        ]),
      ]),
    );
  }
}

class _Tracejado extends CustomPainter {
  const _Tracejado(this.cor);
  final Color cor;

  @override
  void paint(Canvas canvas, Size size) {
    final tinta = Paint()..color = cor;
    for (double x = 0; x + 3 <= size.width; x += 6) {
      canvas.drawLine(Offset(x, .5), Offset(x + 3, .5), tinta);
    }
  }

  @override
  bool shouldRepaint(_Tracejado oldDelegate) => oldDelegate.cor != cor;
}
