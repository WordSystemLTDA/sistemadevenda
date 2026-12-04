import 'package:app/src/modulos/cardapio/modelos/modelo_produto.dart';
import 'package:app/src/modulos/produto/paginas/widgets/card_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('mostra os componentes em ordem e abre os detalhes no celular',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final roleta = Modelowordprodutos.fromMap({
      'id': '40',
      'nome': 'Roleta Grande com 50 unidades de sabores variados',
      'quantidade': 1.5,
      'valorVenda': '60.00',
      'descricao': 'Porção com 50 salgados',
      'ingredientes': [
        {'id': '1', 'nome': 'Coxinha', 'quantidade': '10'},
      ],
    });
    final salgados = Modelowordprodutos.fromMap({
      'id': '41',
      'nome': 'Mini Salgados',
      'quantidade': 2,
      'valorVenda': '3.00',
    });
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          body: ListView(
              children: [CardKit(item: roleta), CardKit(item: salgados)])),
    ));

    final botoesDetalhes = find.text('Ver detalhes');
    expect(botoesDetalhes, findsNWidgets(2));
    expect(find.textContaining('1,5× Roleta Grande'), findsOneWidget);
    expect(tester.getTopLeft(find.byType(CardKit).first).dy,
        lessThan(tester.getTopLeft(find.byType(CardKit).last).dy));
    expect(find.text('Porção com 50 salgados'), findsNothing);

    await tester.tap(botoesDetalhes.first);
    await tester.pumpAndSettle();
    expect(find.text('Porção com 50 salgados'), findsOneWidget);
    expect(find.text('Coxinha'), findsOneWidget);
    expect(find.text('Ocultar detalhes'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
