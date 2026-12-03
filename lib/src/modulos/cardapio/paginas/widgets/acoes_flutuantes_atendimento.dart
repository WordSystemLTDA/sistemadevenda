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
    final fundo = VisualAtendimento.verde(context).withValues(
      alpha: BotaoFlutuantePendenciasImpressao.opacidadePadrao,
    );
    final fundoComposto =
        Color.alphaBlend(fundo, VisualAtendimento.fundo(context));
    final texto =
        fundoComposto.computeLuminance() > 0.18 ? Colors.black : Colors.white;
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
                SizedBox(
                  height: BotaoFlutuantePendenciasImpressao.tamanho,
                  child: mostrarRotulo
                      ? FloatingActionButton.extended(
                          heroTag: null,
                          tooltip: 'Ler tag NFC',
                          onPressed: lerTag,
                          backgroundColor: fundo,
                          foregroundColor: texto,
                          elevation: 3,
                          icon: const Icon(Icons.nfc_rounded),
                          label: const Text('Ler tag'),
                        )
                      : FloatingActionButton(
                          heroTag: null,
                          tooltip: 'Ler tag NFC',
                          onPressed: lerTag,
                          backgroundColor: fundo,
                          foregroundColor: texto,
                          elevation: 3,
                          child: const Icon(Icons.nfc_rounded),
                        ),
                ),
            ],
          );
        },
      ),
    );
  }
}
