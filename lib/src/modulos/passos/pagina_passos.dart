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
          final emAtendimento = servico.emAtendimento;
          final total = servico.totais[servico.hoje] ??
              (emAtendimento && servico.estado == EstadoPassos.pronto
                  ? 0
                  : null);

          Widget botaoAcao({
            required String rotulo,
            required IconData icone,
            required VoidCallback? onPressed,
            bool contorno = false,
          }) =>
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: onPressed,
                  style: FilledButton.styleFrom(
                    backgroundColor:
                        contorno ? destaque.withValues(alpha: 0.08) : destaque,
                    foregroundColor: contorno
                        ? destaque
                        : (escuro ? _verdeEscuro : Colors.white),
                    disabledBackgroundColor: destaque.withValues(alpha: 0.1),
                    disabledForegroundColor: destaque.withValues(alpha: 0.55),
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    side: contorno
                        ? BorderSide(color: destaque.withValues(alpha: 0.3))
                        : null,
                    textStyle: tema.textTheme.labelLarge
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  icon: Icon(icone, size: 20),
                  label: Text(rotulo),
                ),
              );

          final legenda = switch (servico.estado) {
            EstadoPassos.verificando => 'Consultando o pedômetro…',
            EstadoPassos.autorizar =>
              'Autorize o acesso para contar os passos.',
            EstadoPassos.negado => tema.platform == TargetPlatform.iOS
                ? 'Ative Movimento e Preparo Físico nos Ajustes.'
                : 'Permita o acesso à atividade física nos ajustes.',
            EstadoPassos.semSuporte =>
              'O aparelho não disponibiliza um sensor de passos.',
            EstadoPassos.atualizacaoApp =>
              'Abra uma instalação atualizada do Garçom para contar passos.',
            EstadoPassos.servicosGoogle =>
              'Ative ou atualize os Serviços do Google Play.',
            EstadoPassos.indisponivel =>
              'Pedômetro temporariamente indisponível.',
            EstadoPassos.pronto => emAtendimento
                ? 'Em atendimento · Atualização automática'
                : 'Fora de atendimento',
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
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    alignment: WrapAlignment.spaceBetween,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Text(legenda,
                            style: tema.textTheme.bodySmall?.copyWith(
                                color: emAtendimento &&
                                        servico.estado == EstadoPassos.pronto
                                    ? destaque
                                    : cores.onSurfaceVariant)),
                      ),
                      if (emAtendimento ||
                          servico.estado == EstadoPassos.pronto ||
                          servico.estado == EstadoPassos.autorizar)
                        botaoAcao(
                          contorno: emAtendimento,
                          onPressed: servico.ocupado
                              ? null
                              : servico.alternarAtendimento,
                          icone: emAtendimento
                              ? Icons.stop_rounded
                              : Icons.play_arrow_rounded,
                          rotulo: emAtendimento
                              ? 'Encerrar atendimento'
                              : 'Iniciar atendimento',
                        ),
                      if (servico.estado == EstadoPassos.negado)
                        botaoAcao(
                          onPressed: servico.abrirAjustes,
                          icone: Icons.settings_outlined,
                          rotulo: 'Abrir ajustes',
                        )
                      else if (servico.estado == EstadoPassos.servicosGoogle)
                        TextButton(
                          onPressed: () async {
                            final abriu =
                                await servico.resolverServicosGoogle();
                            if (!abriu && context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                    content: Text(
                                        'Confira os Serviços do Google Play nos ajustes do Android.')),
                              );
                            }
                          },
                          child: const Text('Ver atualização'),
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
  ontem('Ontem'),
  hoje('Hoje'),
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
  bool get _periodoNavegavel =>
      _periodo == _PeriodoPassos.semana || _periodo == _PeriodoPassos.mes;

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
    final cores = tema.colorScheme;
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
                          const SizedBox(height: 24),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  color: cores.secondaryContainer,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.all(10),
                                  child: Icon(Icons.smartphone_rounded,
                                      size: 22,
                                      color: cores.onSecondaryContainer),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('Atendimentos neste aparelho',
                                        style: tema.textTheme.titleMedium
                                            ?.copyWith(
                                                fontWeight: FontWeight.w800)),
                                    const SizedBox(height: 3),
                                    Text(
                                        'A contagem segue com a tela bloqueada.',
                                        style: tema.textTheme.bodySmall
                                            ?.copyWith(
                                                color: cores.onSurfaceVariant)),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          _filtros(context),
                          const SizedBox(height: 12),
                          _resumo(context, datas, passos),
                          if (_periodoNavegavel && passos.isNotEmpty) ...[
                            const SizedBox(height: 18),
                            Text('Passos por dia',
                                style: tema.textTheme.titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w700)),
                            const SizedBox(height: 8),
                            _listaDiaria(context, passos),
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

  Widget _filtros(BuildContext context) => LayoutBuilder(
        builder: (context, limites) {
          const espaco = 6.0;
          final escala = MediaQuery.textScalerOf(context).scale(14) / 14;
          final colunas = limites.maxWidth >= 278 * escala ? 4 : 2;
          final largura = (limites.maxWidth - espaco * (colunas - 1)) / colunas;
          final cores = Theme.of(context).colorScheme;
          return Wrap(
            spacing: espaco,
            runSpacing: 4,
            children: [
              for (final periodo in _PeriodoPassos.values)
                SizedBox(
                  width: largura,
                  child: ChoiceChip(
                    label: Center(child: Text(periodo.rotulo)),
                    selected: periodo == _periodo,
                    showCheckmark: false,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                    labelPadding: EdgeInsets.zero,
                    selectedColor: cores.secondaryContainer,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                    onSelected: (selecionado) {
                      if (!selecionado) return;
                      setState(() {
                        _periodo = periodo;
                        _deslocamento = 0;
                      });
                    },
                  ),
                ),
            ],
          );
        },
      );

  Widget _resumo(BuildContext context, DateTimeRange datas,
      List<MapEntry<DateTime, int>> passos) {
    final tema = Theme.of(context);
    final cores = tema.colorScheme;
    final formato = DateFormat('dd/MM/yyyy');
    final navegavel = _periodoNavegavel;
    final rotuloData = navegavel
        ? '${formato.format(datas.start)} – ${formato.format(deslocarDiaOperacional(datas.end, -1))}'
        : formato.format(datas.start);
    final total = passos.fold(0, (soma, dia) => soma + dia.value);
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: cores.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: cores.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (navegavel)
                  IconButton(
                    tooltip: 'Período anterior',
                    onPressed: () => setState(() => _deslocamento--),
                    icon: const Icon(Icons.chevron_left_rounded),
                  )
                else ...[
                  Icon(Icons.date_range_outlined,
                      size: 18, color: cores.primary),
                  const SizedBox(width: 8),
                ],
                Expanded(
                    child: Text(rotuloData,
                        textAlign:
                            navegavel ? TextAlign.center : TextAlign.start,
                        style: tema.textTheme.labelLarge)),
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
            const SizedBox(height: 14),
            if (passos.isEmpty)
              Text('Nenhum passo registrado neste período.',
                  style: tema.textTheme.bodyMedium
                      ?.copyWith(color: cores.onSurfaceVariant))
            else
              Text.rich(
                TextSpan(
                  text: _numeros.format(total),
                  style: tema.textTheme.headlineMedium?.copyWith(
                      color: cores.primary, fontWeight: FontWeight.w800),
                  children: [
                    TextSpan(
                        text: ' passos no período',
                        style: tema.textTheme.bodyMedium
                            ?.copyWith(color: cores.onSurfaceVariant))
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _listaDiaria(
      BuildContext context, List<MapEntry<DateTime, int>> passos) {
    final tema = Theme.of(context);
    final cores = tema.colorScheme;
    final formato = DateFormat('dd/MM/yyyy');
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: cores.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: cores.outlineVariant),
      ),
      child: Column(
        children: [
          for (var i = 0; i < passos.length; i++) ...[
            if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16),
            ListTile(
              leading:
                  Icon(Icons.directions_walk_rounded, color: cores.primary),
              title: Text(formato.format(passos[i].key)),
              trailing: Text(_numeros.format(passos[i].value),
                  style: tema.textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700)),
            ),
          ],
        ],
      ),
    );
  }
}
