import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/src/modulos/delivery/paginas/widgets/indicador_pagamento_online_delivery.dart';
import '../../suporte/captura_tela.dart';

void main() {
  setUpAll(carregarFontesDeTeste);
  for (final tipo in ['5', '6', '7', '8']) {
    for (final mouse in [true, false]) {
      testWidgets('Dica $tipo por ${mouse ? "mouse" : "toque longo"}', (tester) async {
        final tamanho = mouse ? const Size(620, 510) : const Size(320, 540);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = tamanho;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(RepaintBoundary(
          key: const ValueKey('captura'),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData(colorSchemeSeed: const Color(0xff6750a4)),
            home: Scaffold(
                body: Align(
              alignment: const Alignment(0, .75),
              child: SizedBox(
                  width: 256,
                  child: IndicadorPagamentoOnlineDelivery(tipo: tipo, status: 'pending')),
            )),
          ),
        ));
        final alvo = find.byType(IndicadorPagamentoOnlineDelivery);
        final dica = find.byWidgetPredicate(
            (w) => w is RichText && w.text.toPlainText().contains('Pesquisar Pedidos'));
        expect(dica, findsNothing);
        if (mouse) {
          final cursor = await tester.createGesture(kind: PointerDeviceKind.mouse);
          await cursor.addPointer(location: Offset.zero);
          addTearDown(cursor.removePointer);
          await cursor.moveTo(tester.getCenter(alvo));
          await tester.pump(const Duration(milliseconds: 420));
        } else {
          await tester.longPress(alvo);
        }
        await tester.pumpAndSettle();
        expect(dica, findsOneWidget);
        final mensagem = tester.widget<RichText>(dica).text.toPlainText();
        for (final termo in [
          'número do pedido',
          'nome do cliente',
          'valor',
          'horário',
          'forma de pagamento',
          'situação'
        ]) {
          expect(mensagem, contains(termo));
        }
        expect(mensagem.contains('mpqrinter'), tipo == '5');
        expect(mensagem.contains('txid'), tipo == '7');
        expect(mensagem.contains('ID da ordem'), tipo == '6');
        expect(mensagem.contains('ID do checkout'), tipo == '8');
        expect(mensagem.contains('começa com E'), ['5', '7'].contains(tipo));
        expect(mensagem.contains('Pix Copia e Cola'), ['5', '7'].contains(tipo));
        expect(mensagem.contains('Não digite o número do cartão'), ['6', '8'].contains(tipo));
        expect(tester.getRect(dica).left, greaterThanOrEqualTo(0));
        expect(tester.getRect(dica).right, lessThanOrEqualTo(tamanho.width));
        expect(tester.takeException(), isNull);
        await capturarTela(tester, 'dica_${tipo}_${mouse ? "mouse" : "toque"}');
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      });
    }
  }
}
