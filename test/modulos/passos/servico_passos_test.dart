import 'dart:async';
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

  // O Windows mantém o arquivo em uso até concluir a última gravação e o close.
  Future<void> encerrar(ServicoPassos servico) async {
    servico.dispose();
    await servico.fechamentoBanco;
  }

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

  group('passos durante o atendimento', () {
    final canais =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late ServicoPassos servico;
    late MockStreamHandlerEventSink sensor;
    late DateTime agora;
    late Map<int, int> historico;
    late List<Map> assinaturas;
    late int cancelamentos;
    Completer<int>? pendente;
    String permissao = 'pronto';
    DateTime inicio() =>
        DateTime.fromMillisecondsSinceEpoch(assinaturas.last['inicio'] as int);

    Future<void> emitir(int total) async {
      sensor.success(total);
      await Future<void>.delayed(Duration.zero);
    }

    setUp(() async {
      final pasta = await Directory.systemTemp.createTemp('passos_vivo_');
      addTearDown(() => pasta.delete(recursive: true));
      agora = DateTime(2026, 12, 17, 23, 50);
      historico = {};
      assinaturas = [];
      cancelamentos = 0;
      permissao = 'pronto';
      pendente = null;
      canais.setMockMethodCallHandler(ServicoPassos.canal, (chamada) async {
        switch (chamada.method) {
          case 'diretorio':
            return pasta.path;
          case 'estado':
          case 'ativar':
            return permissao;
          case 'consultar':
            final inicio = chamada.arguments['inicio'] as int;
            return pendente?.future ?? historico[inicio];
        }
        fail('Método desconhecido: ${chamada.method}');
      });
      canais.setMockStreamHandler(
          ServicoPassos.canalAoVivo,
          MockStreamHandler.inline(
            onListen: (argumentos, eventos) {
              assinaturas.add(argumentos as Map);
              sensor = eventos;
            },
            onCancel: (_) => cancelamentos++,
          ));
      servico =
          ServicoPassos(fabrica: databaseFactoryFfi, relogio: () => agora);
      addTearDown(() async {
        await encerrar(servico);
        canais.setMockMethodCallHandler(ServicoPassos.canal, null);
      });
      servico.iniciar();
      servico.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await servico.atualizar();
      expect(assinaturas, isEmpty);
    });

    test('exibe sem recarregar, concilia histórico e separa turnos', () async {
      final dia = servico.hoje;
      await servico.alternarAtendimento();
      expect(inicio(), agora);
      final primeiro = inicio().millisecondsSinceEpoch;
      var notificacoes = 0;
      servico.addListener(() => notificacoes++);
      await emitir(4);
      await emitir(4);
      await emitir(2);
      expect(notificacoes, 1);
      expect(servico.totais[dia], 4);
      agora = agora.add(const Duration(minutes: 20));
      historico[primeiro] = 3;
      await servico.atualizar();
      expect(servico.totais[dia], 4);
      historico[primeiro] = 8;
      await servico.atualizar();
      await emitir(9);
      expect(assinaturas, hasLength(1));
      expect(servico.totais[dia], 9);
      await servico.alternarAtendimento();
      await emitir(30);
      expect(cancelamentos, 1);
      expect(servico.totais[dia], 9);
      agora = agora.add(const Duration(hours: 1));
      await servico.alternarAtendimento();
      expect(assinaturas.last['total'], 0);
      await emitir(3);
      expect(servico.totais[dia], 12);
    });

    testWidgets('o cartão aberto acompanha o sensor sem trocar de tela',
        (tester) async {
      await tester.runAsync(servico.alternarAtendimento);
      await tester.pumpWidget(
          MaterialApp(home: Scaffold(body: CartaoPassos(servico: servico))));
      expect(find.text('0'), findsOneWidget);
      await tester.runAsync(() => emitir(8));
      await tester.pump();
      expect(find.text('8'), findsOneWidget);
      await tester.runAsync(() => emitir(12));
      await tester.pump();
      expect(find.text('12'), findsOneWidget);
      expect(find.text('Encerrar atendimento'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(servico.alternarAtendimento);
    });

    test('retoma após bloqueio e reinicia a leitura às 05h', () async {
      await servico.alternarAtendimento();
      final primeiro = inicio().millisecondsSinceEpoch;
      final dia = servico.hoje;
      await emitir(5);
      servico.didChangeAppLifecycleState(AppLifecycleState.paused);
      await emitir(50);
      expect(servico.totais[dia], 5);
      agora = DateTime(2026, 12, 18, 4, 59);
      historico[primeiro] = 19;
      servico.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await servico.atualizar();
      expect(assinaturas.last['total'], 19);
      await emitir(20);
      expect(servico.totais[dia], 20);
      agora = DateTime(2026, 12, 18, 5);
      await emitir(21);
      await servico.atualizar(historico: false);
      expect(inicio(), agora);
      expect(assinaturas.last['total'], 0);
      await emitir(2);
      expect(servico.totais, {dia: 20, servico.hoje: 2});
    });

    test('falha na leitura ao vivo mantém o histórico e permite encerrar',
        () async {
      await servico.alternarAtendimento();
      await emitir(7);
      sensor.error(code: 'indisponivel');
      await Future<void>.delayed(Duration.zero);
      agora = agora.add(const Duration(minutes: 1));
      historico[inicio().millisecondsSinceEpoch] = 10;
      await servico.atualizar(historico: false);
      expect(servico.totais[servico.hoje], 10);
      expect(assinaturas, hasLength(2));
      pendente = Completer<int>();
      final leitura = servico.atualizar();
      final encerrar = servico.alternarAtendimento();
      pendente!.complete(11);
      await Future.wait([leitura, encerrar]);
      expect(servico.emAtendimento, isFalse);
      expect(servico.totais[servico.hoje], 11);
    });

    test('não inicia com permissão pendente ou negada', () async {
      permissao = 'autorizar';
      await servico.atualizar();
      expect(servico.estado, EstadoPassos.autorizar);
      permissao = 'negado';
      await servico.alternarAtendimento();
      expect(servico.emAtendimento, isFalse);
      expect(assinaturas, isEmpty);
    });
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
    await encerrar(primeiraExecucao);

    agora = DateTime(2026, 12, 10, 4, 59, 30);
    final reaberto = abrir();
    addTearDown(() => encerrar(reaberto));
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
    addTearDown(() => encerrar(outroAparelho));
    await outroAparelho.atualizar();
    expect(outroAparelho.emAtendimento, isFalse);
    expect(outroAparelho.totais, isEmpty);
  });
}
