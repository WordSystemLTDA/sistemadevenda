import 'package:app/src/essencial/utils/dia_operacional.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'servico_passos.dart';

final _numeros = NumberFormat.decimalPattern('pt_BR');
const _verdeEscuro = Color(0xFF145449);

class CartaoPassos extends StatelessWidget {
  const CartaoPassos({super.key, required this.servico, this.abrirHistorico});

  final ServicoPassos servico;
  final VoidCallback? abrirHistorico;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: servico,
        builder: (context, _) {
          final tema = Theme.of(context);
          final cores = tema.colorScheme;
          final escuro = tema.brightness == Brightness.dark;
          final destaque = escuro ? const Color(0xFFA9E6D2) : _verdeEscuro;
          final total = servico.totais[servico.hoje];
          final legenda = switch (servico.estado) {
            EstadoPassos.verificando => 'Consultando o pedômetro…',
            EstadoPassos.autorizar => 'Permita o acesso à atividade física.',
            EstadoPassos.negado => 'Acesso à atividade física desativado.',
            EstadoPassos.semSuporte => 'Pedômetro indisponível neste aparelho.',
            EstadoPassos.indisponivel =>
              'Pedômetro temporariamente indisponível.',
            EstadoPassos.pronto =>
              servico.emAtendimento ? 'Em atendimento' : 'Fora de atendimento',
          };

          return Material(
            color: escuro ? const Color(0xFF1A302F) : const Color(0xFFEDF7F3),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(color: destaque.withValues(alpha: 0.18)),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InkWell(
                  onTap: abrirHistorico,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: destaque.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Icon(Icons.directions_walk_rounded,
                                size: 26, color: destaque),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Passos hoje',
                                  style: tema.textTheme.titleSmall?.copyWith(
                                      color: destaque,
                                      fontWeight: FontWeight.w700)),
                              const SizedBox(height: 2),
                              Text(total == null ? '—' : _numeros.format(total),
                                  style: tema.textTheme.headlineMedium
                                      ?.copyWith(
                                          color: destaque,
                                          height: 1.1,
                                          fontWeight: FontWeight.w800)),
                              const SizedBox(height: 4),
                              Text('Das 05h às 04h59',
                                  style: tema.textTheme.bodySmall?.copyWith(
                                      color: cores.onSurfaceVariant)),
                            ],
                          ),
                        ),
                        if (abrirHistorico != null)
                          Tooltip(
                            message: 'Ver histórico de passos',
                            child: Icon(Icons.chevron_right_rounded,
                                color: destaque),
                          ),
                      ],
                    ),
                  ),
                ),
                Divider(height: 1, color: destaque.withValues(alpha: 0.14)),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
                  child: Wrap(
                    spacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    alignment: WrapAlignment.spaceBetween,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Text(legenda,
                            style: tema.textTheme.bodySmall?.copyWith(
                                color: servico.emAtendimento &&
                                        servico.estado == EstadoPassos.pronto
                                    ? destaque
                                    : cores.onSurfaceVariant)),
                      ),
                      if (servico.emAtendimento ||
                          servico.estado == EstadoPassos.pronto ||
                          servico.estado == EstadoPassos.autorizar)
                        FilledButton.tonal(
                          onPressed: servico.ocupado
                              ? null
                              : servico.alternarAtendimento,
                          child: Text(servico.emAtendimento
                              ? 'Encerrar atendimento'
                              : 'Iniciar atendimento'),
                        ),
                      if (servico.estado == EstadoPassos.negado)
                        TextButton(
                          onPressed: servico.abrirAjustes,
                          child: const Text('Abrir ajustes'),
                        )
                      else if (servico.estado == EstadoPassos.indisponivel)
                        TextButton(
                          onPressed: servico.ocupado ? null : servico.atualizar,
                          child: const Text('Tentar novamente'),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      );
}

enum _PeriodoPassos {
  hoje('Hoje'),
  ontem('Ontem'),
  semana('Semana'),
  mes('Mês');

  const _PeriodoPassos(this.rotulo);
  final String rotulo;
}

class PaginaPassos extends StatefulWidget {
  const PaginaPassos({super.key, required this.servico});

  final ServicoPassos servico;

  @override
  State<PaginaPassos> createState() => _PaginaPassosState();
}

class _PaginaPassosState extends State<PaginaPassos> {
  _PeriodoPassos _periodo = _PeriodoPassos.hoje;
  int _deslocamento = 0;

  DateTimeRange _intervalo(DateTime hoje) {
    switch (_periodo) {
      case _PeriodoPassos.hoje:
        return DateTimeRange(start: hoje, end: deslocarDiaOperacional(hoje, 1));
      case _PeriodoPassos.ontem:
        return DateTimeRange(
            start: deslocarDiaOperacional(hoje, -1), end: hoje);
      case _PeriodoPassos.semana:
        final inicio = deslocarDiaOperacional(
            hoje, DateTime.monday - hoje.weekday + 7 * _deslocamento);
        return DateTimeRange(
            start: inicio, end: deslocarDiaOperacional(inicio, 7));
      case _PeriodoPassos.mes:
        final mes = hoje.month + _deslocamento;
        return DateTimeRange(
          start: DateTime(hoje.year, mes, 1, horaInicioDiaOperacional),
          end: DateTime(hoje.year, mes + 1, 1, horaInicioDiaOperacional),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final servico = widget.servico;
    return Scaffold(
      appBar: AppBar(title: const Text('Histórico de passos')),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: servico,
          builder: (context, _) {
            final datas = _intervalo(servico.hoje);
            final passos = servico.totais.entries
                .where((dia) =>
                    !dia.key.isBefore(datas.start) &&
                    dia.key.isBefore(datas.end))
                .toList()
              ..sort((a, b) => b.key.compareTo(a.key));
            final total = passos.fold(0, (soma, dia) => soma + dia.value);
            final formato = DateFormat('dd/MM/yyyy');
            final navegavel = _periodo == _PeriodoPassos.semana ||
                _periodo == _PeriodoPassos.mes;
            return RefreshIndicator(
              onRefresh: servico.atualizar,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                children: [
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 720),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          CartaoPassos(servico: servico),
                          const SizedBox(height: 18),
                          Text('Atendimentos deste aparelho',
                              style: tema.textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w700)),
                          const SizedBox(height: 8),
                          const Text(
                              'A contagem continua com a tela bloqueada até você encerrar o atendimento.'),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              for (final periodo in _PeriodoPassos.values)
                                ChoiceChip(
                                  label: Text(periodo.rotulo),
                                  selected: periodo == _periodo,
                                  onSelected: (selecionado) {
                                    if (!selecionado) return;
                                    setState(() {
                                      _periodo = periodo;
                                      _deslocamento = 0;
                                    });
                                  },
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              if (navegavel)
                                IconButton(
                                  tooltip: 'Período anterior',
                                  onPressed: () =>
                                      setState(() => _deslocamento--),
                                  icon: const Icon(Icons.chevron_left_rounded),
                                ),
                              Expanded(
                                child: Text(navegavel
                                    ? '${formato.format(datas.start)} – '
                                        '${formato.format(deslocarDiaOperacional(datas.end, -1))}'
                                    : formato.format(datas.start)),
                              ),
                              if (navegavel)
                                IconButton(
                                  tooltip: 'Próximo período',
                                  onPressed: _deslocamento < 0
                                      ? () => setState(() => _deslocamento++)
                                      : null,
                                  icon: const Icon(Icons.chevron_right_rounded),
                                ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          if (passos.isEmpty)
                            const Text(
                                'Nenhuma contagem registrada no período.')
                          else ...[
                            Text('${_numeros.format(total)} passos no período',
                                style: tema.textTheme.titleLarge),
                            const SizedBox(height: 8),
                            for (final dia in passos)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading:
                                    const Icon(Icons.calendar_today_outlined),
                                title: Text(formato.format(dia.key)),
                                trailing: Text(_numeros.format(dia.value)),
                              ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
