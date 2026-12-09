import 'dart:io';

import 'package:app/src/essencial/utils/dia_operacional.dart';
import 'package:app/src/modulos/passos/pagina_passos.dart';
import 'package:app/src/modulos/passos/servico_passos.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  test('o dia muda às 05h inclusive ao atravessar o ano', () {
    expect(inicioDiaOperacional(DateTime(2026, 1, 1, 4, 59, 59)),
        DateTime(2025, 12, 31, 5));
    expect(
        inicioDiaOperacional(DateTime(2026, 1, 1, 5)), DateTime(2026, 1, 1, 5));
  });

  testWidgets('o histórico mostra totais por dia, semana e mês',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final servico = ServicoPassos(relogio: () => DateTime(2026, 12, 10, 2))
      ..estado = EstadoPassos.pronto
      ..totais = {
        DateTime(2026, 12, 9, 5): 30,
        DateTime(2026, 12, 8, 5): 20,
        DateTime(2026, 12, 6, 5): 10,
      };
    addTearDown(servico.dispose);
    await tester.pumpWidget(MaterialApp(home: PaginaPassos(servico: servico)));
    expect(find.text('30 passos no período'), findsOneWidget);
    expect(
      tester.widgetList<ChoiceChip>(find.byType(ChoiceChip)).map(
            (chip) => ((chip.label as Center).child as Text).data,
          ),
      ['Ontem', 'Hoje', 'Semana', 'Mês'],
    );

    for (final (rotulo, total) in [
      ('Ontem', 20),
      ('Semana', 50),
      ('Mês', 60)
    ]) {
      await tester.tap(find.widgetWithText(ChoiceChip, rotulo));
      await tester.pumpAndSettle();
      expect(find.text('$total passos no período'), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  test('canal ausente pede nova instalação sem indicar falta de sensor',
      () async {
    final servico = ServicoPassos();
    addTearDown(servico.dispose);

    await servico.atualizar();

    expect(servico.estado, EstadoPassos.atualizacaoApp);
  });

  test(
      'recupera a sessão após reabrir e só contabiliza passos dos atendimentos',
      () async {
    final pasta = await Directory.systemTemp.createTemp('passos_teste_');
    addTearDown(() => pasta.delete(recursive: true));
    final mensageiro =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var caminho = await pasta.createTemp('primeiro_');
    var agora = DateTime(2026, 12, 9, 23, 50);
    var liberado = false;
    var fonteDisponivel = true;
    var leituras = 0;
    final eventos = [
      DateTime(2026, 12, 9, 23, 40), // Antes do primeiro atendimento.
      DateTime(2026, 12, 9, 23, 59),
      DateTime(2026, 12, 10, 4, 59),
      DateTime(2026, 12, 10, 5),
      DateTime(2026, 12, 10, 5, 15),
      DateTime(2026, 12, 10, 5, 30), // Entre os dois atendimentos.
      DateTime(2026, 12, 10, 6, 5),
    ].map((data) => data.millisecondsSinceEpoch).toList();
    mensageiro.setMockMethodCallHandler(ServicoPassos.canal, (chamada) async {
      switch (chamada.method) {
        case 'diretorio':
          return caminho.path;
        case 'estado':
          return liberado ? 'pronto' : 'autorizar';
        case 'ativar':
          liberado = true;
          return 'pronto';
        case 'consultar':
          leituras++;
          if (!fonteDisponivel) return null;
          final intervalo = chamada.arguments as Map;
          final inicio = intervalo['inicio'] as int;
          final fim = intervalo['fim'] as int;
          return eventos
              .where((passo) => passo >= inicio && passo < fim)
              .length;
      }
      fail('Método desconhecido: ${chamada.method}');
    });
    addTearDown(
        () => mensageiro.setMockMethodCallHandler(ServicoPassos.canal, null));

    ServicoPassos abrir() => ServicoPassos(
          fabrica: databaseFactoryFfi,
          relogio: () => agora,
        );

    final primeiraExecucao = abrir();
    await primeiraExecucao.atualizar();
    expect(primeiraExecucao.estado, EstadoPassos.autorizar);
    expect(leituras, 0);
    await primeiraExecucao.alternarAtendimento();
    expect(primeiraExecucao.emAtendimento, isTrue);
    primeiraExecucao.dispose();

    agora = DateTime(2026, 12, 10, 4, 59, 30);
    final reaberto = abrir();
    addTearDown(reaberto.dispose);
    await reaberto.atualizar();
    expect(reaberto.emAtendimento, isTrue);
    expect(reaberto.totais, {DateTime(2026, 12, 9, 5): 2});

    agora = DateTime(2026, 12, 10, 5, 20);
    await reaberto.alternarAtendimento();
    expect(reaberto.emAtendimento, isFalse);
    expect(reaberto.totais, {
      DateTime(2026, 12, 9, 5): 2,
      DateTime(2026, 12, 10, 5): 2,
    });

    agora = DateTime(2026, 12, 10, 6);
    await reaberto.alternarAtendimento();
    agora = DateTime(2026, 12, 10, 6, 20);
    await reaberto.alternarAtendimento();
    await reaberto.atualizar();
    expect(reaberto.totais[reaberto.hoje], 3);

    fonteDisponivel = false;
    await reaberto.atualizar();
    expect(reaberto.totais[reaberto.hoje], 3);

    caminho = await pasta.createTemp('segundo_');
    final outroAparelho = abrir();
    addTearDown(outroAparelho.dispose);
    await outroAparelho.atualizar();
    expect(outroAparelho.emAtendimento, isFalse);
    expect(outroAparelho.totais, isEmpty);
  });
}
