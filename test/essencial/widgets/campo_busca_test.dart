import 'package:app/src/essencial/widgets/campo_busca.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('mostra botao Limpar no lugar do icone de fechar',
      (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    final pesquisas = <String>[];

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: CampoBusca(
            controller: controller,
            hintText: 'Nome ou código',
            onChanged: pesquisas.add,
          ),
        ),
      ),
    ));

    expect(find.text('Limpar'), findsNothing);
    expect(find.byIcon(Icons.close_rounded), findsNothing);

    await tester.enterText(find.byType(TextField), 'coca');
    await tester.pump();

    expect(find.text('Limpar'), findsOneWidget);
    expect(find.byTooltip('Limpar busca'), findsOneWidget);
    expect(find.byIcon(Icons.close_rounded), findsNothing);

    await tester.tap(find.byTooltip('Limpar busca'));
    await tester.pump();

    expect(controller.text, isEmpty);
    expect(pesquisas.last, '');
    expect(find.text('Limpar'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('limpar retoma a busca e abre o teclado', (tester) async {
    final controller = TextEditingController(text: 'batata');
    final foco = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(foco.dispose);
    final pesquisas = <String>[];

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CampoBusca(
          controller: controller,
          focusNode: foco,
          hintText: 'Nome ou código',
          onChanged: pesquisas.add,
        ),
      ),
    ));

    expect(foco.hasFocus, isFalse);
    await tester.tap(find.text('Limpar'));
    await tester.pump();
    expect(foco.hasPrimaryFocus, isTrue);
    expect(controller.selection, const TextSelection.collapsed(offset: 0));
    expect(tester.testTextInput.isVisible, isTrue);

    tester.testTextInput.enterText('suco');
    await tester.pump();
    expect(controller.text, 'suco');
    tester.testTextInput.hide();
    await tester.tap(find.text('Limpar'));
    await tester.pump();
    expect(foco.hasPrimaryFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
    expect(pesquisas, ['', 'suco', '']);
  });
}
