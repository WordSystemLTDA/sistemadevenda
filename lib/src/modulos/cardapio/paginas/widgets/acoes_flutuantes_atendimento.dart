import 'package:app/src/essencial/widgets/atalhos_pendencias_impressao.dart';
import 'package:app/src/essencial/widgets/visual_atendimento.dart';
import 'package:flutter/material.dart';

class AcoesFlutuantesAtendimento extends StatelessWidget {
  const AcoesFlutuantesAtendimento({
    super.key,
    required this.tagImpressao,
    this.lerTag,
  });

  final String tagImpressao;
  final VoidCallback? lerTag;

  @override
  Widget build(BuildContext context) {
    final fundo = VisualAtendimento.verde(context);
    final texto = ThemeData.estimateBrightnessForColor(fundo) == Brightness.dark
        ? Colors.white
        : Colors.black;
    return SafeArea(
      top: false,
      bottom: false,
      minimum: const EdgeInsets.symmetric(horizontal: 16),
      child: LayoutBuilder(
        builder: (context, limites) {
          final fonteAmpliada = MediaQuery.textScalerOf(context).scale(14) > 21;
          final mostrarRotulo = limites.maxWidth >= 210 && !fonteAmpliada;
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              BotaoFlutuantePendenciasImpressao(tag: tagImpressao),
              if (lerTag != null)
                if (mostrarRotulo)
                  FloatingActionButton.extended(
                    heroTag: null,
                    tooltip: 'Ler tag NFC',
                    onPressed: lerTag,
                    backgroundColor: fundo,
                    foregroundColor: texto,
                    icon: const Icon(Icons.nfc_rounded),
                    label: const Text('Ler tag'),
                  )
                else
                  FloatingActionButton(
                    heroTag: null,
                    tooltip: 'Ler tag NFC',
                    onPressed: lerTag,
                    backgroundColor: fundo,
                    foregroundColor: texto,
                    child: const Icon(Icons.nfc_rounded),
                  ),
            ],
          );
        },
      ),
    );
  }
}
