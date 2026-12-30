import 'package:flutter/material.dart';
import 'dica_consulta_pagamento_delivery.dart';

/// Situação financeira recebida pela API; não libera preparo nem presume prazo.
class IndicadorPagamentoOnlineDelivery extends StatelessWidget {
  const IndicadorPagamentoOnlineDelivery({
    super.key,
    required this.tipo,
    required this.status,
    this.manual = false,
  });

  final String tipo;
  final String status;
  final bool manual;

  ({String titulo, String detalhe}) get _texto {
    final metodo =
        switch (tipo.trim()) { '5' => 'Pix', '7' => 'Pix C6', '8' => 'Crédito C6', _ => 'Cartão' };
    if (manual) {
      return (
        titulo: '$metodo ${status == 'rejected' ? 'não aprovado' : 'Pendente'}',
        detalhe: 'Preparo autorizado manualmente'
      );
    }
    const detalhe = 'Confira o pagamento antes de avançar';
    return switch (status.trim().toLowerCase()) {
      'in_process' || 'processing' || 'authorized' => (
          titulo: '$metodo em análise',
          detalhe: detalhe
        ),
      'action_required' => (
          titulo: 'Confirme o pagamento',
          detalhe: 'Cliente precisa confirmar no banco'
        ),
      'rejected' => (titulo: '$metodo não aprovado', detalhe: 'Preparo aguarda pagamento aprovado'),
      'expired' || 'canceled' || 'cancelled' => (
          titulo: '$metodo encerrado',
          detalhe: 'Preparo aguarda pagamento aprovado'
        ),
      'refunded' || 'partially_refunded' => (
          titulo: 'Pagamento devolvido',
          detalhe: 'Preparo não liberado'
        ),
      'charged_back' => (titulo: 'Pagamento contestado', detalhe: 'Preparo não liberado'),
      'approved' => (
          titulo: 'Confirmando pagamento',
          detalhe: 'Preparo liberado após a confirmação'
        ),
      _ => (titulo: '$metodo Pendente', detalhe: detalhe),
    };
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = tema.colorScheme;
    final texto = _texto;
    final escuro = tema.brightness == Brightness.dark;
    final indicador = Semantics(
      container: true,
      liveRegion: true,
      label: '${texto.titulo}. ${texto.detalhe}.',
      child: ExcludeSemantics(
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color:
                Color.alphaBlend(cores.error.withValues(alpha: escuro ? .09 : .045), cores.surface),
            border: Border.all(color: cores.error.withValues(alpha: escuro ? .32 : .18)),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                      const {'5', '7'}.contains(tipo.trim())
                          ? Icons.pix
                          : Icons.credit_card_outlined,
                      size: 16,
                      color: cores.error),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(texto.titulo,
                        style: tema.textTheme.bodySmall
                            ?.copyWith(color: cores.error, fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              FittedBox(
                alignment: Alignment.centerLeft,
                fit: BoxFit.scaleDown,
                child: Text(texto.detalhe,
                    maxLines: 1,
                    softWrap: false,
                    style: tema.textTheme.bodySmall?.copyWith(color: cores.onSurfaceVariant)),
              ),
            ],
          ),
        ),
      ),
    );
    if (status.trim().toLowerCase() == 'approved') return indicador;
    return DicaConsultaPagamentoDelivery(tipo: tipo, child: indicador);
  }
}
