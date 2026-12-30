import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../../servicos/pesquisa_pedidos_delivery.dart';

class ConsultaComprovantesDelivery extends StatelessWidget {
  const ConsultaComprovantesDelivery({super.key, required this.pesquisa});

  final PesquisaPedidosDelivery pesquisa;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: pesquisa,
      builder: (context, _) {
        final itens = pesquisa.resultado?.itens ?? const <Map<String, dynamic>>[];
        final aviso = pesquisa.aviso;
        if (pesquisa.buscando) return const LinearProgressIndicator(minHeight: 2);
        if (itens.isEmpty && aviso == null) return const SizedBox.shrink();
        final tema = Theme.of(context);
        final altura = MediaQuery.sizeOf(context).height - MediaQuery.viewInsetsOf(context).bottom;
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: (altura * .22).clamp(56.0, 176.0).toDouble()),
          child: Material(
            color: tema.colorScheme.surfaceContainerLow,
            child: ListView(
              primary: false,
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              children: [
                if (aviso != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 16),
                    child: Text(aviso,
                        style: tema.textTheme.bodySmall?.copyWith(color: tema.colorScheme.error)),
                  ),
                for (final item in itens) _RegistroPagamento(item, resumo: true),
                if (itens.length >= 40)
                  const Padding(
                    padding: EdgeInsets.all(8),
                    child: Text('Use o identificador completo para refinar a busca.'),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _RegistroPagamento extends StatelessWidget {
  const _RegistroPagamento(this.item, {this.resumo = false});
  final bool resumo;
  final Map<String, dynamic> item;
  static final _moeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');

  String _data(dynamic valor) {
    final data = DateTime.tryParse('$valor');
    return data == null ? 'Sem horário' : DateFormat('dd/MM/yyyy HH:mm:ss').format(data.toLocal());
  }

  String _status(dynamic valor) => switch (valor) {
        'approved' => 'Aprovado',
        'rejected' => 'Recusado',
        'refunded' => 'Estornado',
        'partially_refunded' => 'Estorno parcial',
        'charged_back' => 'Contestado',
        'expired' => 'Expirado',
        'substituido' || 'substituida' => 'Substituído',
        'cancelled' || 'canceled' => 'Cancelado',
        'pending' || 'nova' || 'criando' => 'Pendente',
        _ => 'Sem confirmação',
      };

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = tema.colorScheme;
    final metodo = switch (item['tipo']) {
      5 => 'Pix · Mercado Pago',
      6 => 'Crédito · Mercado Pago',
      7 => 'Pix · C6 Bank',
      8 => 'Crédito · C6 Bank',
      _ => 'Pagamento',
    };
    final aprovado = item['status'] == 'approved';
    if (resumo) {
      return ListTile(
        dense: true,
        visualDensity: VisualDensity.compact,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        leading: Icon(aprovado ? Icons.check_circle_outline : Icons.receipt_long_outlined,
            color: aprovado ? cores.primary : cores.onSurfaceVariant, size: 20),
        title: Text('Pedido #${item['pedido']} · ${item['cliente']}',
            maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
            '${_status(item['status'])} · ${_moeda.format(item['valor'])} · $metodo · ${_data(item['data'])} · ${item['origem']}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis),
        trailing: const Icon(Icons.chevron_right, size: 20),
        onTap: () {
          FocusScope.of(context).unfocus();
          showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              scrollable: true,
              insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
              content: SizedBox(width: 520, child: _RegistroPagamento(item)),
              actions: [
                TextButton(onPressed: () => Navigator.pop(context), child: const Text('Fechar'))
              ],
            ),
          );
        },
      );
    }
    final ids = List<String>.from(item['ids'] as List);
    final referencia = item['referencia'] as String;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 18, 8, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(alignment: WrapAlignment.spaceBetween, spacing: 8, runSpacing: 4, children: [
          Text('Pedido #${item['pedido']}', style: tema.textTheme.titleMedium),
          Text(_moeda.format(item['valor']), style: tema.textTheme.titleMedium),
        ]),
        if ((item['numero'] ?? 0) != 0 && item['numero'] != item['pedido'])
          Text('Número no painel · #${item['numero']}'),
        Text('${item['cliente']} · ${_data(item['data'])}'),
        if (item['apenasPedido'] == true)
          const Text('Somente o pedido. Sem transação bancária nesta base.'),
        Text('$metodo · ${item['origem']}', style: tema.textTheme.bodySmall),
        const SizedBox(height: 8),
        Row(children: [
          Icon(aprovado ? Icons.check_circle_outline : Icons.info_outline,
              size: 18, color: aprovado ? cores.primary : cores.error),
          const SizedBox(width: 6),
          Expanded(
              child: Text('${_status(item['status'])} · ${item['etapa']}',
                  style: tema.textTheme.labelLarge)),
        ]),
        if (item['registro'] != null)
          Text('Registro bancário · ${_data(item['registro'])}', style: tema.textTheme.bodySmall),
        if (item['total'] != item['valor'])
          Text('Total do pedido · ${_moeda.format(item['total'])}'),
        if (item['manualEm'] != null)
          Text('Preparo manual · Operador #${item['operador']} · ${_data(item['manualEm'])}'),
        if (item['situacaoPedido'] != null &&
            item['situacaoPedido'] != '' &&
            item['situacaoPedido'] != item['status'])
          Text('Situação do pedido · ${_status(item['situacaoPedido'])}. Confira a divergência.',
              style: TextStyle(color: cores.error)),
        if (ids.isNotEmpty || referencia.isNotEmpty) const Divider(height: 20),
        for (final id in {...ids, if (referencia.isNotEmpty) referencia})
          Row(children: [
            Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                  id == referencia
                      ? 'Referência'
                      : RegExp(r'^(PIX)?E\d{8}').hasMatch(id)
                          ? 'ID da transação Pix'
                          : 'Transação',
                  style: tema.textTheme.labelSmall),
              Text(id, style: tema.textTheme.bodyMedium),
            ])),
            IconButton(
              tooltip: 'Copiar identificador',
              icon: const Icon(Icons.copy_outlined, size: 18),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: id));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Identificador copiado')));
                }
              },
            ),
          ]),
      ]),
    );
  }
}
