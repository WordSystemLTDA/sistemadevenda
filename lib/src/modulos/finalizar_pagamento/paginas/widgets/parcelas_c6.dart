import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'painel_pagamento.dart';

String planoCreditoC6(int total, int vezes) {
  if (vezes == 1) return '1x · Crédito à vista';
  final valor =
      NumberFormat.simpleCurrency(locale: 'pt_BR').format(total / vezes / 100);
  return total % vezes == 0
      ? '${vezes}x de $valor'
      : '${vezes}x de aprox. $valor';
}

class ParcelasC6 extends StatefulWidget {
  const ParcelasC6({
    super.key,
    required this.centavos,
    required this.maximo,
    required this.minimo,
    required this.confirmar,
  });

  final int centavos, maximo, minimo;
  final ValueChanged<int> confirmar;

  @override
  State<ParcelasC6> createState() => _ParcelasC6State();
}

class _ParcelasC6State extends State<ParcelasC6> {
  int _vezes = 1;

  @override
  Widget build(BuildContext context) {
    final moeda = NumberFormat.simpleCurrency(locale: 'pt_BR');
    final tema = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Icon(Icons.credit_card_rounded, color: tema.colorScheme.primary),
          const SizedBox(width: 8),
          Flexible(child: Text('Crédito · C6 Pay', style: tema.textTheme.titleMedium)),
        ]),
        const SizedBox(height: 16),
        DropdownButtonFormField<int>(
          initialValue: _vezes,
          isExpanded: true,
          menuMaxHeight: 280,
          decoration: InputDecoration(labelText: 'Parcelas',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
          items: [
            for (var n = 1; n <= widget.maximo; n++)
              DropdownMenuItem(
                value: n,
                child: Text(planoCreditoC6(widget.centavos, n),
                    overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (n) => setState(() => _vezes = n ?? 1),
        ),
        if (widget.minimo > 0) ...[
          const SizedBox(height: 8),
          Text('Mínimo por parcela de ${moeda.format(widget.minimo / 100)}',
              style: Theme.of(context).textTheme.bodySmall),
        ],
        const SizedBox(height: 12),
        FilledButton.icon(
          style: PainelPagamento.botaoPrincipal(context),
          onPressed: () => widget.confirmar(_vezes),
          icon: const Icon(Icons.credit_card_rounded),
          label: const Text('Gerar link C6 Pay'),
        ),
      ],
    );
  }
}
