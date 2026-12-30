import 'package:app/src/modulos/delivery/modelos/modelo_delivery.dart';
import 'package:app/src/modulos/delivery/paginas/pagina_delivery.dart';
import 'package:app/src/modulos/delivery/paginas/widgets/menu_pedido_delivery.dart';
import 'package:app/src/modulos/delivery/paginas/widgets/pagamento_delivery.dart';
import 'package:app/src/modulos/delivery/provedores/provedor_delivery.dart';
import 'package:app/src/modulos/delivery/servicos/impressao_delivery.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'delivery_test.dart';

PedidoDelivery pedidoOnline(
        {String tipo = '5',
        String status = 'pending',
        bool liberado = false,
        Map<String, dynamic> campos = const {}}) =>
    pedidoTeste(campos: {
      'pagamento_online_obrigatorio': true,
      'pagamento_online_liberado': liberado,
      'pagamento_online_status': status,
      'pagamento_online_tipo': tipo,
      ...campos,
    });

void main() {
  test('pagamento integrado do caixa impede troca mesmo em Aguardando', () async {
    final servico = ServicoDeliveryTeste();
    final pedido = pedidoTeste(campos: {
      'pagamento_integrado_confirmado': true,
      'somaValorHistorico': '86.00',
    });
    expect(pedido.pagamentoOnlineObrigatorio, isFalse);
    await expectLater(servico.acao('alterarPagamento', pedido, {'banco': '1'}), throwsStateError);
    expect(servico.gravacoes, isEmpty);
  });

  const metodos = {'5': 'Pix', '6': 'Cartão', '7': 'Pix C6', '8': 'Crédito C6'};
  for (final tipo in metodos.keys) {
    test('Tipo $tipo nunca libera preparo por pagamento manual ou Pagar Depois',
        () {
      for (final status in [
        'pending',
        'in_process',
        'authorized',
        'rejected',
        'cancelled',
        'refunded',
        'charged_back',
        'partially_refunded',
        ''
      ]) {
        final pedido = pedidoOnline(
            tipo: tipo,
            status: status,
            liberado: true,
            campos: {'pagamentoPendente': true, 'somaValorHistorico': '86.00'});
        expect(pedido.aguardandoPagamentoOnline, isTrue, reason: status);
        expect(pedido.pagamentoConcluido, isFalse);
        expect(pedido.podeAvancar(etapasTeste().first), isFalse);
        for (final receberNoFinal in [false, true]) {
          expect(
              ConfigDelivery(receberNoFinal: receberNoFinal)
                  .exigePagamento(pedido, etapasTeste().last),
              isFalse);
        }
      }
      expect(
          pedidoOnline(tipo: tipo, status: 'approved')
              .aguardandoPagamentoOnline,
          isTrue);
      expect(
          pedidoOnline(tipo: tipo, status: 'approved', liberado: true)
              .podeAvancar(etapasTeste().first),
          isTrue);
    });

    test(
        'Tipo $tipo bloqueia gravacao direta de etapa e finalizacao antes do HTTP',
        () async {
      final servico = ServicoDeliveryTeste();
      final pedido = pedidoOnline(tipo: tipo);
      await expectLater(
          servico.avancar(pedido, etapasTeste()[1]), throwsStateError);
      await expectLater(servico.concluir(pedido), throwsStateError);
      expect(servico.gravacoes, isEmpty);
    });

    for (final pago in [false, true]) {
      final pedido = pedidoOnline(
          tipo: tipo,
          status: pago ? 'approved' : 'pending',
          liberado: pago,
          campos: {'somaValorHistorico': pago ? '86.00' : '0'});

      test('Tipo $tipo não permite troca ou cobrança manual, pago=$pago',
          () async {
        final servico = ServicoDeliveryTeste();
        await expectLater(
            servico.acao('alterarPagamento', pedido, {'banco': '1'}),
            throwsStateError);
        await expectLater(servico.pagar(pedido, 1, 86), throwsStateError);
        expect(servico.gravacoes, isEmpty);
      });

      testWidgets(
          'Menu tipo $tipo só permite preparo após aprovação, pago=$pago',
          (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(420, 2100);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(MaterialApp(
            home: Builder(
                builder: (context) => Scaffold(
                        body: TextButton(
                      onPressed: () => mostrarMenuPedidoDelivery(
                          context, pedido, etapasTeste().first),
                      child: const Text('Opções'),
                    )))));
        await tester.tap(find.text('Opções'));
        await tester.pumpAndSettle();
        expect(find.text('Ver Pedido'), findsOneWidget);
        expect(find.text('Cancelar Venda'), findsOneWidget);
        expect(find.text('Enviar Pix do Mercado Pago'), tipo == '5' && !pago ? findsOneWidget : findsNothing);
        expect(find.text('Enviar Chave Pix'), findsNothing);
        expect(find.text('Concluir Pagamento'), findsNothing);
        expect(find.text('Mudar Forma de Pagamento'), findsNothing);
        expect(find.text('Alterar Forma de Pagamento'), findsNothing);
        expect(find.text('Imprimir Preparo'),
            pago ? findsOneWidget : findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    for (final ambos in [false, true]) {
      test('Tipo $tipo bloqueia geracao do preparo; ambos: $ambos', () async {
        final servico = ServicoDeliveryTeste();
        await expectLater(
          ImpressaoDelivery.prepararMensagens(servico, pedidoOnline(tipo: tipo),
              preparo: !ambos, ambos: ambos),
          throwsStateError,
        );
        expect(servico.gravacoes, isEmpty);
      });
    }

    testWidgets('Tipo $tipo pede autorização uma vez e conclui sem cobrar novamente', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1500, 850);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final servico = ServicoDeliveryTeste()..atual = pedidoOnline(tipo: tipo);
      servico.respostaLista = () async => [
        for (final etapa in etapasTeste())
          EtapaDelivery.fromMap({
            'id': etapa.id,
            'nomeOpcao': etapa.nome,
            'nomeBotao': etapa.botao,
            'tipodeimpressao': etapa.impressao == '3' ? '3' : '0',
            'vendas': servico.atual.etapa == etapa.id ? [servico.atual.dados] : [],
          }),
      ];
      final provedor = ProvedorDelivery(servico);
      addTearDown(provedor.dispose);
      await tester.pumpWidget(MaterialApp(home: PaginaDelivery(provedor: provedor)));
      await tester.pumpAndSettle();
      final botao = find.byKey(const ValueKey('avancar-delivery-25'));
      final alerta = find.text('Avançar com pagamento pendente?');
      await tester.tap(botao);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(alerta, findsOneWidget);
      await tester.tap(find.text('Conferi e quero avançar'));
      await tester.pumpAndSettle();
      expect(servico.gravacoes.single.$2['confirmacaoPreparo'], isNotNull);
      expect(servico.atual.etapa, '2');
      for (final destino in ['3', '4']) {
        await tester.tap(find.text(destino == '3' ? 'Em preparo (1)' : 'Em entrega (1)'));
        await tester.pumpAndSettle();
        expect(find.text('${metodos[tipo]} Pendente'), findsNothing);
        expect(find.text('Preparo autorizado manualmente'), findsNothing);
        expect(servico.atual.pagamentoConcluido, isFalse);
        await tester.ensureVisible(botao);
        await tester.tap(botao);
        await tester.pumpAndSettle();
        expect(alerta, findsNothing);
        expect(servico.atual.etapa, destino);
      }
      expect(servico.gravacoes.skip(1).every((g) => !g.$2.containsKey('confirmacaoPreparo')), isTrue);
      expect(servico.gravacoes.map((g) => g.$1), [
        'delivery/mudar_status_delivery.php',
        'delivery/mudar_status_delivery.php',
        'delivery/finalizar_pedido_delivery.php',
        'delivery/mudar_status_delivery.php',
      ]);
      await tester.pumpWidget(const SizedBox());
    });

    for (final largura in [320.0, 1180.0]) {
      testWidgets(
          'Tipo $tipo em $largura exibe pendência e habilita preparo após confirmação',
          (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(largura, 800);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final servico = ServicoDeliveryTeste()
          ..atual = pedidoOnline(tipo: tipo);
        servico.respostaLista = () async => [
              EtapaDelivery.fromMap({
                'id': '1',
                'nomeOpcao': 'Aguardando',
                'nomeBotao': 'Preparar',
                'tipodeimpressao': '0',
                'vendas':
                    servico.atual.etapa == '1' ? [servico.atual.dados] : []
              }),
              EtapaDelivery.fromMap({
                'id': '2',
                'nomeOpcao': 'Em preparo',
                'nomeBotao': 'Pronto',
                'tipodeimpressao': '1',
                'vendas':
                    servico.atual.etapa == '2' ? [servico.atual.dados] : []
              }),
            ];
        final provedor = ProvedorDelivery(servico);
        addTearDown(provedor.dispose);
        var recebimentos = 0;
        await tester.pumpWidget(MaterialApp(
            home: PaginaDelivery(
                provedor: provedor,
                receberPedido: (_) async {
                  recebimentos++;
                  return true;
                })));
        await tester.pumpAndSettle();
        final botao = find.byKey(const ValueKey('avancar-delivery-25'));
        expect(provedor.etapas.first.pedidos.single.id, '25');
        expect(find.text('${metodos[tipo]} Pendente'), findsOneWidget);
        final aviso = find.text('Confira o pagamento antes de avançar');
        expect(aviso, findsOneWidget);
        expect(tester.widget<Text>(aviso).maxLines, 1);
        expect(tester.widget<Text>(aviso).softWrap, isFalse);
        expect(find.ancestor(of: aviso, matching: find.byType(FittedBox)), findsWidgets);
        expect(tester.widget<FilledButton>(botao).onPressed, isNotNull);
        await tester.ensureVisible(botao);
        await tester.tap(botao);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text('Avançar com pagamento pendente?'), findsOneWidget);
        expect(servico.gravacoes, isEmpty);
        await tester.tap(find.text('Voltar'));
        await tester.pumpAndSettle();
        expect(recebimentos, 0);
        final selecao = find.byKey(const ValueKey('modo-selecao-delivery'));
        await tester.tap(selecao);
        await tester.pumpAndSettle();
        expect(
            find.byKey(const ValueKey('selecionar-delivery-25')), findsNothing);
        await tester.tap(selecao);
        await tester.pumpAndSettle();
        final consultasInicial = servico.consultas;
        expect(servico.gravacoes, isEmpty);
        servico.atual = pedidoOnline(
            tipo: tipo,
            status: 'approved',
            liberado: true,
            campos: {'somaValorHistorico': '86.00'});
        await tester.pump(const Duration(seconds: 6));
        await tester.pumpAndSettle();
        expect(servico.consultas, greaterThan(consultasInicial));
        expect(find.text('Confira o pagamento antes de avançar'), findsNothing);
        expect(botao, findsOneWidget);
        expect(tester.widget<FilledButton>(botao).onPressed, isNotNull);
        await tester.ensureVisible(botao);
        await tester.tap(botao);
        await tester.pumpAndSettle();
        expect(servico.atual.etapa, '2');
        expect(
            servico.gravacoes
                .where((g) => g.$1 == 'delivery/mudar_status_delivery.php'),
            hasLength(1));
        expect(recebimentos, 0);
        expect(
            servico.gravacoes.where((g) => g.$1 == 'delivery/pagar_pedido.php'),
            isEmpty);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
    }
  }

  test(
      'status canonico da API prevalece sobre pagamento local antigo apos estorno',
      () async {
    final servico = ServicoDeliveryTeste();
    final pago = pedidoOnline(
        status: 'approved',
        liberado: true,
        campos: {'somaValorHistorico': '86.00'});
    servico.atual = pago;
    servico.respostaLista = () async => [
          EtapaDelivery.fromMap({
            'id': '1',
            'vendas': [servico.atual.dados]
          })
        ];
    final provedor = ProvedorDelivery(servico);
    addTearDown(provedor.dispose);
    await provedor.listar();
    provedor.atualizarPedido(pago);
    servico.atual = pedidoOnline(status: 'refunded');
    await provedor.listar();
    expect(provedor.etapas.single.pedidos, isEmpty);
  });

  testWidgets(
      'modal recebimento aberta por rota antiga nao cobra MP manualmente',
      (tester) async {
    final servico = ServicoDeliveryTeste()..atual = pedidoOnline();
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => Scaffold(
                    body: TextButton(
                  onPressed: () =>
                      receberDelivery(context, servico, servico.atual.id),
                  child: const Text('Receber'),
                )))));
    await tester.tap(find.text('Receber'));
    await tester.pumpAndSettle();
    expect(servico.gravacoes, isEmpty);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  test('resposta antiga sem metadata MP conserva forma comum', () {
    final pedido = pedidoTeste();
    expect(pedido.aguardandoPagamentoOnline, isFalse);
    expect(pedido.podeAvancar(etapasTeste().first), isTrue);
    expect(const ConfigDelivery().exigePagamento(pedido, etapasTeste().last),
        isTrue);
  });
}
