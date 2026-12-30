import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:app/src/essencial/api/dio_cliente.dart';
import 'package:app/src/essencial/provedores/usuario/usuario_modelo.dart';
import 'package:app/src/essencial/provedores/usuario/usuario_provedor.dart';
import 'package:app/src/modulos/delivery/paginas/widgets/pix_pendente_delivery.dart';
import 'package:app/src/modulos/delivery/servicos/pix_delivery.dart';

class _Api extends Fake implements DioCliente {
  @override
  final Dio cliente = Dio(BaseOptions(baseUrl: 'https://example.invalid/'));
}

class _Sessao extends Fake implements UsuarioProvedor {
  @override
  String tokenC6 = UniqueKey().toString();
  @override
  final usuario = UsuarioModelo(id: '3', empresa: '33');
}

void main() {
  for (final tipo in [5, 7]) {
    testWidgets(
        'Pix $tipo retoma o mesmo QR, permite copiar e confirma sem nova emissão',
        (t) async {
      t.view.physicalSize = const Size(320, 568);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final api = _Api();
      addTearDown(api.cliente.close);
      final ref = 'a' * 32;
      const codigo = '000201010212BR.TESTE6304';
      final chamadas = <String>[];
      var aprovado = false;
      String? copiado;
      t.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copiado = call.arguments['text'];
        }
        return null;
      });
      addTearDown(() => t.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      api.cliente.interceptors
          .add(InterceptorsWrapper(onRequest: (op, handler) {
        expectSync(op.path, endsWith('delivery/pix_caixa.php'));
        expectSync(op.data['referencia'], ref);
        expectSync(op.data['pedido'], '366');
        chamadas.add(op.data['acao']);
        handler.resolve(Response(requestOptions: op, statusCode: 200, data: {
          'sucesso': true,
          'referencia': ref,
          'aguardando': true,
          'status': aprovado ? 'approved' : 'pending',
          if (!aprovado) 'codigo': codigo,
        }));
      }));
      final pix = PixDelivery(api, _Sessao(), '366', ref);
      final salvando = pix.aguardar({});
      await t.pump();
      await t.pump(const Duration(milliseconds:50));
      expect(chamadas, ['aguardar']);
      await salvando;
      var atualizacoes = 0;
      await t.pumpWidget(MaterialApp(
          home: Scaffold(
              body: PixPendenteDelivery(
        pix: pix,
        dados: {'tipo': tipo, 'centavos': 100, 'estado': 'pending'},
        atualizar: () async {
          atualizacoes++;
        },
      ))));
      final dica = t.widget<Tooltip>(find.descendant(of: find.byType(PixPendenteDelivery), matching: find.byType(Tooltip)));
      expect(dica.richMessage!.toPlainText(), contains(tipo == 7 ? 'txid' : 'mpqrinter'));
      for (var i = 0; i < 2; i++) {
        await t.tap(find.textContaining('Pix Pendente'));
        await t.pumpAndSettle();
        expect(find.byType(QrImageView), findsOneWidget);
        expect(find.text('Enviar pelo WhatsApp'), findsOneWidget);
        await t.ensureVisible(find.text('Copiar Pix'));
        await t.tap(find.text('Copiar Pix'));
        await t.pumpAndSettle();
        expect(copiado, codigo);
        await t.tap(find.text('Fechar'));
        await t.pumpAndSettle();
      }
      expect(chamadas, ['aguardar', 'consultar', 'consultar']);
      aprovado = true;
      await t.pump(const Duration(seconds: 9));
      await t.pumpAndSettle();
      expect(chamadas.last, 'consultar');
      expect(atualizacoes, 3);
      expect(t.takeException(), isNull);
    });
  }
}
