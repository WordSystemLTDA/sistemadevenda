import 'package:app/src/modulos/delivery/modelos/configuracao_endereco_cliente.dart';
import 'package:app/src/modulos/delivery/modelos/modelo_delivery.dart';
import 'package:app/src/modulos/delivery/paginas/widgets/campo_bairro_entrega.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Distingue bairro gratuito de endereço sem vínculo e respeita taxa fixa',
      () {
    final bairro =
        ConfigDelivery.fromMap({'formacobrancaentregadelivery': '2'});
    final fixa = ConfigDelivery.fromMap({'formacobrancaentregadelivery': '1'});
    expect(ConfigDelivery.bairroValido({'idbairro': 0}, fixa), isTrue);
    expect(ConfigDelivery.bairroValido({'idbairro': 0}, bairro), isFalse);
    expect(
        ConfigDelivery.bairroValido(
            {'idbairro': 1, 'bairro': 'Centro', 'bairrovalido': false}, bairro),
        isFalse);
    expect(
        ConfigDelivery.bairroValido(
            {'idbairro': 1, 'bairro': 'Centro', 'taxaentregacalculada': '0.00'},
            bairro),
        isTrue);
  });

  testWidgets('Exige seleção e envia o ID de um bairro da loja',
      (tester) async {
    final config = ConfiguracaoEnderecoCliente.fromResposta({
      'bairrosEntrega': [
        {'id': 11, 'nome': 'Centro'},
        {'id': '13', 'nome': 'Monte Alto'},
      ]
    });
    final form = GlobalKey<FormState>();
    String? id;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Form(
                key: form,
                child: CampoBairroEntrega(
                    bairros: config.bairrosEntrega!,
                    id: '99',
                    habilitado: true,
                    aoSelecionar: (v) => id = v)))));
    expect(form.currentState!.validate(), isFalse);
    await tester.pump();
    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Monte Alto').last);
    await tester.pumpAndSettle();
    expect(id, '13');
    expect(form.currentState!.validate(), isTrue);
  });
}
