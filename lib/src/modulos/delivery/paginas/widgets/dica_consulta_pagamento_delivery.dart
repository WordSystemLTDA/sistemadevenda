import 'package:flutter/material.dart';

/// A consulta usa apenas identificadores registrados na tentativa de pagamento.
class DicaConsultaPagamentoDelivery extends StatelessWidget {
  const DicaConsultaPagamentoDelivery({super.key, required this.tipo, required this.child});

  final String tipo;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dados = switch (tipo.trim()) {
      '5' => (
          'Pix · Mercado Pago',
          [
            'Número da transação do Mercado Pago',
            'ID da transação Pix que começa com E',
            'Identificador que começa com mpqrinter',
            'Código Pix Copia e Cola',
          ],
        ),
      '6' => (
          'Cartão de crédito · Mercado Pago',
          [
            'ID do pagamento ou da transação',
            'ID da ordem do Mercado Pago',
            'Referência da cobrança'
          ],
        ),
      '7' => (
          'Pix · C6 Bank',
          [
            'ID da transação Pix que começa com E',
            'Identificador da cobrança (txid)',
            'Código Pix Copia e Cola'
          ],
        ),
      '8' => (
          'Cartão de crédito · C6 Bank',
          ['ID da transação do C6 Pay', 'ID do checkout do C6 Pay', 'Referência da cobrança'],
        ),
      _ => null,
    };
    if (dados == null) return child;
    final tema = Theme.of(context);
    final cores = tema.colorScheme;
    final destaque = tema.textTheme.titleSmall
        ?.copyWith(color: cores.onInverseSurface, fontWeight: FontWeight.w600);
    return Tooltip(
      triggerMode: TooltipTriggerMode.longPress,
      waitDuration: const Duration(milliseconds: 350),
      showDuration: const Duration(seconds: 15),
      preferBelow: false,
      ignorePointer: true,
      constraints: const BoxConstraints(maxWidth: 380),
      margin: const EdgeInsets.symmetric(horizontal: 6),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration:
          BoxDecoration(color: cores.inverseSurface, borderRadius: BorderRadius.circular(10)),
      textStyle: tema.textTheme.bodySmall?.copyWith(color: cores.onInverseSurface, height: 1.4),
      textAlign: TextAlign.start,
      richMessage: TextSpan(children: [
        TextSpan(text: '${dados.$1}\n', style: destaque),
        const TextSpan(text: 'Em '),
        const TextSpan(text: 'Pesquisar Pedidos', style: TextStyle(fontWeight: FontWeight.w700)),
        const TextSpan(
            text: ', digite o número do pedido, o nome do cliente ou cole um código completo.\n\n'),
        for (final codigo in dados.$2) TextSpan(text: '•  $codigo\n'),
        if (tipo == '6' || tipo == '8') const TextSpan(text: 'Não digite o número do cartão.\n'),
        const TextSpan(
            text:
                '\nConfira pedido, cliente, valor, horário, forma de pagamento e situação. Se os valores forem iguais, compare os IDs.'),
      ]),
      child: child,
    );
  }
}
