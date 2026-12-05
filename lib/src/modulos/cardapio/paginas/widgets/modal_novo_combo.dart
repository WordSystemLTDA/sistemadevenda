import 'package:flutter/material.dart';

Future<bool?> perguntarSeNovoComboIgual(BuildContext context, String produto) {
  return showDialog<bool>(
    context: context,
    builder: (dialogo) {
      final tema = Theme.of(dialogo);
      return AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.all(16),
        title: const Text('Combo igual ou diferente?'),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(produto, style: tema.textTheme.titleSmall),
              const SizedBox(height: 4),
              Text(
                'Repita as escolhas ou personalize outro combo.',
                style: TextStyle(color: tema.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 16),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: _OpcaoNovoCombo(
                        igual: false,
                        onPressed: () => Navigator.pop(dialogo, false),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _OpcaoNovoCombo(
                        igual: true,
                        onPressed: () => Navigator.pop(dialogo, true),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogo),
            child: const Text('Cancelar'),
          ),
        ],
      );
    },
  );
}

class _OpcaoNovoCombo extends StatelessWidget {
  const _OpcaoNovoCombo({required this.igual, required this.onPressed});

  final bool igual;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final cores = Theme.of(context).colorScheme;
    return OutlinedButton(
      autofocus: igual,
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        backgroundColor: igual
            ? cores.primaryContainer.withValues(alpha: 0.65)
            : cores.surface,
        foregroundColor: igual ? cores.onPrimaryContainer : cores.onSurface,
        side: BorderSide(
          color: igual ? cores.primary : cores.outlineVariant,
          width: igual ? 1.5 : 1,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        minimumSize: const Size(0, 76),
        padding: const EdgeInsets.all(10),
      ),
      child: Stack(
        children: [
          SizedBox(
            width: double.infinity,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(igual ? Icons.content_copy_rounded : Icons.tune_rounded,
                    size: 23),
                const SizedBox(height: 5),
                Text(igual ? 'Igual' : 'Diferente',
                    textAlign: TextAlign.center),
              ],
            ),
          ),
          if (igual)
            PositionedDirectional(
              top: 0,
              end: 0,
              child: Icon(Icons.check_circle_rounded,
                  color: cores.primary, size: 15),
            ),
        ],
      ),
    );
  }
}
