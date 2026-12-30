import 'package:flutter/material.dart';

/// A decisão do operador libera o preparo e a entrega, sem dar baixa.
Future<bool> confirmarPreparoPendente(
  BuildContext context, {
  required String numero,
  required String cliente,
  required String tipo,
  required double total,
}) async {
  final cores = Theme.of(context).colorScheme;
  final texto = Theme.of(context).textTheme;
  final compacto = MediaQuery.sizeOf(context).width < 380;
  final metodo = switch (tipo) {
    '5' => 'Pix · Mercado Pago',
    '6' => 'Crédito · Mercado Pago',
    '7' => 'Pix · C6 Bank',
    _ => 'Crédito · C6 Bank',
  };
  final valor = 'R\$ ${total.toStringAsFixed(2).replaceAll('.', ',')}';
  return await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          scrollable: true,
          backgroundColor: cores.surface,
          surfaceTintColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          constraints: const BoxConstraints(maxWidth: 420),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          titlePadding: const EdgeInsets.fromLTRB(18, 18, 18, 0),
          contentPadding: const EdgeInsets.fromLTRB(18, 14, 18, 0),
          actionsPadding: const EdgeInsets.fromLTRB(12, 12, 16, 14),
          title: Row(
            children: [
              Icon(Icons.pending_actions_outlined, size: 22, color: cores.error),
              const SizedBox(width: 10),
              Expanded(
                child: Text('Avançar com pagamento pendente?',
                    style: texto.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 2,
                children: [
                  Text('Pedido #$numero', style: texto.titleMedium),
                  Text(valor,
                      style: texto.titleLarge
                          ?.copyWith(color: cores.primary, fontWeight: FontWeight.w600)),
                ],
              ),
              if (cliente.trim().isNotEmpty) Text(cliente.trim(), style: texto.bodyMedium),
              const SizedBox(height: 2),
              Text(metodo, style: texto.bodySmall?.copyWith(color: cores.onSurfaceVariant)),
              const SizedBox(height: 14),
              Text(
                  'O banco ainda não confirmou o pagamento. Confira o pedido e o valor no comprovante.',
                  style: texto.bodyMedium),
              const SizedBox(height: 6),
              Text(
                  'Sua autorização permite seguir até a entrega. O pagamento continua pendente até a confirmação do banco.',
                  style: texto.bodySmall?.copyWith(color: cores.onSurfaceVariant)),
            ],
          ),
          actionsOverflowButtonSpacing: 4,
          actions: [
            TextButton(
                autofocus: true,
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Voltar')),
            FilledButton.icon(
              style: compacto
                  ? FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 12))
                  : null,
              onPressed: () => Navigator.pop(context, true),
              icon: compacto ? null : const Icon(Icons.arrow_forward, size: 18),
              label: const Text('Conferi e quero avançar'),
            ),
          ],
        ),
      ) ??
      false;
}
