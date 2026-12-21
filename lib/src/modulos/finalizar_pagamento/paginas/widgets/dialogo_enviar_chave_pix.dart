import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

Future<bool> confirmarEnvioChavePix(BuildContext context) async {
  return await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const _DialogoEnviarChavePix(),
      ) ??
      false;
}

class _DialogoEnviarChavePix extends StatefulWidget {
  const _DialogoEnviarChavePix();

  @override
  State<_DialogoEnviarChavePix> createState() => _DialogoEnviarChavePixState();
}

class _DialogoEnviarChavePixState extends State<_DialogoEnviarChavePix> {
  final _nao = FocusNode();
  final _sim = FocusNode();

  @override
  void dispose() {
    _nao.dispose();
    _sim.dispose();
    super.dispose();
  }

  void _responder(bool enviar) {
    if (ModalRoute.of(context)?.isCurrent == true) {
      Navigator.pop(context, enviar);
    }
  }

  void _confirmarSelecao() => _responder(_sim.hasFocus);

  @override
  Widget build(BuildContext context) {
    final cores = Theme.of(context).colorScheme;
    final botaoSecundario = FilledButton.styleFrom(
      backgroundColor: Colors.transparent,
      foregroundColor: cores.primary,
      side: BorderSide(color: cores.outlineVariant),
    );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): _nao.requestFocus,
        const SingleActivator(LogicalKeyboardKey.arrowRight): _sim.requestFocus,
        const SingleActivator(LogicalKeyboardKey.enter, includeRepeats: false):
            _confirmarSelecao,
        const SingleActivator(LogicalKeyboardKey.numpadEnter,
            includeRepeats: false): _confirmarSelecao,
      },
      child: AlertDialog(
        scrollable: true,
        icon: Icon(Icons.pix_outlined, color: cores.onSurfaceVariant),
        title: const Text('Enviar chave Pix'),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Deseja enviar a chave Pix para o cliente?'),
            SizedBox(height: 8),
            Text(
                'Envio pelo WhatsApp. O pedido será concluído em qualquer opção.'),
          ],
        ),
        actionsAlignment: MainAxisAlignment.end,
        actions: [
          ListenableBuilder(
            listenable: _sim,
            builder: (context, _) {
              final simSelecionado = _sim.hasFocus;
              return Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton(
                    autofocus: true,
                    focusNode: _nao,
                    style: simSelecionado ? botaoSecundario : null,
                    onPressed: () => _responder(false),
                    child: Text(simSelecionado ? 'Não' : 'Não [Enter]'),
                  ),
                  FilledButton(
                    focusNode: _sim,
                    style: simSelecionado ? null : botaoSecundario,
                    onPressed: () => _responder(true),
                    child: Text(simSelecionado ? 'Sim [Enter]' : 'Sim'),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
