import 'package:app/src/modulos/delivery/paginas/widgets/confirmar_preparo_pendente.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../suporte/captura_tela.dart';

void main() {
  setUpAll(carregarFontesDeTeste);
  for (final tamanho in [const Size(320, 540), const Size(560, 380), const Size(768, 540)]) {
    testWidgets('Alerta de pagamento pendente em $tamanho', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = tamanho;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      bool? autorizou;
      await tester.pumpWidget(RepaintBoundary(
        key: const ValueKey('captura'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(colorSchemeSeed: const Color(0xff6750a4)),
          home: Scaffold(
            body: Builder(
                builder: (context) => Center(
                      child: TextButton(
                        onPressed: () async {
                          autorizou = await confirmarPreparoPendente(context,
                              numero: '42543', cliente: 'Cliente de teste', tipo: '5', total: 23);
                        },
                        child: const Text('Abrir'),
                      ),
                    )),
          ),
        ),
      ));
      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();
      expect(find.text('Pedido #42543'), findsOneWidget);
      expect(find.text('Pix · Mercado Pago'), findsOneWidget);
      expect(find.textContaining('O pagamento continua pendente'), findsOneWidget);
      expect(autorizou, isNull);
      expect(tester.takeException(), isNull);
      await capturarTela(tester, 'alerta_pendente_${tamanho.width.toInt()}');
      await tester.tap(find.text('Voltar'));
      await tester.pumpAndSettle();
      expect(autorizou, isFalse);
      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Conferi e quero avançar'));
      await tester.pumpAndSettle();
      expect(autorizou, isTrue);
      expect(tester.takeException(), isNull);
    });
  }
}
