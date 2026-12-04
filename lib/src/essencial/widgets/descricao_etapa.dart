import 'package:flutter/material.dart';

class DescricaoEtapa extends StatelessWidget {
  const DescricaoEtapa({super.key, required this.texto});

  final String texto;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = tema.colorScheme;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: cores.primaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline_rounded,
                size: 20, color: cores.onPrimaryContainer),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                texto,
                style: tema.textTheme.bodyMedium?.copyWith(
                  color: cores.onPrimaryContainer,
                  fontWeight: FontWeight.w500,
                  height: 1.45,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
