import 'package:flutter/material.dart';

/// A decisão do operador libera apenas a próxima etapa, sem dar baixa.
Future<bool> confirmarPreparoPendente(
  BuildContext context, {
  required String numero,
  required String cliente,
  required String tipo,
  required double total,
}) async {
  final cores = Theme.of(context).colorScheme;
  final texto = Theme.of(context).textTheme;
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
          insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          constraints: const BoxConstraints(maxWidth: 440),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          icon: CircleAvatar(
            backgroundColor: cores.errorContainer,
            foregroundColor: cores.onErrorContainer,
            child: const Icon(Icons.pending_actions_outlined),
          ),
          title: Text('Avançar com pagamento pendente?', style: texto.titleLarge),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: cores.surfaceContainer, borderRadius: BorderRadius.circular(8)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Wrap(spacing: 16, runSpacing: 4, children: [
                    Text('Pedido #$numero', style: texto.titleMedium),
                    Text(valor, style: texto.titleMedium?.copyWith(color: cores.primary)),
                  ]),
                  if (cliente.trim().isNotEmpty) Text(cliente),
                  const SizedBox(height: 4),
                  Text(metodo, style: texto.bodySmall),
                ]),
              ),
              const SizedBox(height: 16),
              const Text('O banco ainda não confirmou o recebimento. Confira se o comprovante é deste pedido.'),
              const SizedBox(height: 8),
              Text('Ao avançar, o sistema registra sua autorização e envia as impressões da etapa. O pagamento continua pendente.',
                  style: texto.bodyMedium),
            ],
          ),
          actionsOverflowButtonSpacing: 8,
          actions: [
            TextButton(autofocus: true, onPressed: () => Navigator.pop(context, false), child: const Text('Voltar')),
            FilledButton.icon(
              onPressed: () => Navigator.pop(context, true),
              icon: const Icon(Icons.arrow_forward, size: 18),
              label: const Text('Conferi e quero avançar'),
            ),
          ],
        ),
      ) ??
      false;
}
