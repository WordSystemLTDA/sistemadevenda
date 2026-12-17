import 'package:app/src/modulos/cardapio/modelos/ordenacao_produtos.dart';
import 'package:flutter/material.dart';

class MenuOrdenacaoProdutos extends StatelessWidget {
  const MenuOrdenacaoProdutos(
      {super.key, required this.atual, required this.aoSelecionar});

  final OrdenacaoProdutos atual;
  final ValueChanged<OrdenacaoProdutos> aoSelecionar;

  @override
  Widget build(BuildContext context) {
    final cores = Theme.of(context).colorScheme;
    return PopupMenuButton<OrdenacaoProdutos>(
      tooltip: 'Ordenar produtos',
      position: PopupMenuPosition.under,
      icon: const Icon(Icons.sort_rounded),
      onSelected: aoSelecionar,
      itemBuilder: (context) => [
        for (final ordem in OrdenacaoProdutos.values)
          PopupMenuItem(
            value: ordem,
            child: Row(children: [
              Icon(
                  switch (ordem) {
                    OrdenacaoProdutos.sequencia =>
                      Icons.format_list_numbered_rounded,
                    OrdenacaoProdutos.nome => Icons.sort_by_alpha_rounded,
                    OrdenacaoProdutos.codigo => Icons.numbers_rounded,
                    OrdenacaoProdutos.valor => Icons.attach_money_rounded,
                  },
                  size: 20,
                  color: cores.onSurfaceVariant),
              const SizedBox(width: 12),
              Flexible(child: Text(ordem.rotulo)),
              const SizedBox(width: 12),
              if (ordem == atual)
                Icon(Icons.check_rounded, size: 20, color: cores.primary),
            ]),
          ),
      ],
    );
  }
}
