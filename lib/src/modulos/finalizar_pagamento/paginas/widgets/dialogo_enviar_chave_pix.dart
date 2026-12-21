import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

Future<bool> confirmarEnvioChavePix(BuildContext context) async {
  return await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (contexto) {
      void responder(bool enviar) {
        if (ModalRoute.of(contexto)?.isCurrent == true) {
          Navigator.pop(contexto, enviar);
        }
      }

      final tema = Theme.of(contexto);
      return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.enter, includeRepeats: false):
              () => responder(false),
          const SingleActivator(LogicalKeyboardKey.numpadEnter,
              includeRepeats: false): () => responder(false),
        },
        child: AlertDialog(
          scrollable: true,
          icon: Icon(Icons.pix_outlined, color: tema.colorScheme.primary),
          title: const Text('Enviar chave Pix'),
          content: const Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Deseja enviar a chave Pix para o cliente?'),
              SizedBox(height: 8),
              Text('Envio pelo WhatsApp. O pedido será concluído em qualquer opção.'),
            ],
          ),
          actionsAlignment: MainAxisAlignment.end,
          actions: [
            OutlinedButton(
              autofocus: true,
              onPressed: () => responder(false),
              child: const Text('Não'),
            ),
            FilledButton.icon(
              onPressed: () => responder(true),
              icon: const Icon(Icons.send_outlined, size: 18),
              label: const Text('Sim'),
            ),
          ],
        ),
      );
    },
  ) ?? false;
}
