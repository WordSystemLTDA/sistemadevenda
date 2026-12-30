import 'dart:async';
import 'package:app/src/modulos/delivery/paginas/pagina_delivery.dart';
import 'package:app/src/modulos/delivery/provedores/provedor_delivery.dart';
import 'delivery_test.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/src/modulos/delivery/paginas/widgets/consulta_comprovantes_delivery.dart';
import 'package:app/src/modulos/delivery/servicos/pesquisa_pedidos_delivery.dart';

Map<String, dynamic> _item(int pedido) => {
      'pedido': pedido,
      'cliente': 'Teste',
      'origem': 'Local',
      'data': '2026-12-30 10:15:05',
      'valor': 23.0,
      'total': 23.0,
      'tipo': 5,
      'status': pedido == 10 ? 'approved' : 'pending',
      'situacaoPedido': '',
      'etapa': 'Aguardando',
      'referencia': 'empresa-9-delivery-$pedido-pagamento-123',
      'ids': ['E1234567890123456789012345678901$pedido']
    };

void main() {
  testWidgets('Pagamento da loja sem vínculo não seleciona pedido local com o mesmo número',
      (tester) async {
    final pesquisa = PesquisaPedidosDelivery(
      filtrar: (_) {},
      consultar: (_) async => (
        itens: [
          {..._item(10), 'exato': true, 'outraBase': true}
        ],
        incompleto: false,
      ),
    );
    addTearDown(pesquisa.dispose);
    pesquisa.pesquisar('mpqrinter123456789012', agora: true);
    await tester.pump();
    expect(pesquisa.resultado!.itens.single['pedido'], 10);
    expect(pesquisa.filtro, '@0');
  });

  testWidgets('Usa somente o vínculo confirmado na listagem e ignora resposta atrasada',
      (tester) async {
    final filtros = <String>[];
    final antigo = Completer<ResultadoComprovantes>();
    final vinculo = 'a' * 64;
    final pesquisa = PesquisaPedidosDelivery(
      filtrar: filtros.add,
      consultar: (termo) async => termo == 'Cliente'
          ? await antigo.future
          : (
              itens: [
                {..._item(10), 'exato': true, 'vinculo': vinculo}
              ],
              incompleto: false
            ),
    );
    addTearDown(pesquisa.dispose);
    pesquisa.pesquisar('Cliente', agora: true);
    pesquisa.pesquisar('000201${'x' * 80}', agora: true);
    await tester.pump();
    antigo.complete((itens: [_item(11)], incompleto: true));
    await tester.pump();
    expect(filtros, ['Cliente', '@$vinculo']);
    expect(pesquisa.resultado!.itens.single['pedido'], 10);
    expect(pesquisa.aviso, isNull);
    pesquisa.pesquisar('');
    expect(filtros.last, '');
    expect(pesquisa.resultado, isNull);
  });

  testWidgets('ID sem correspondência não exibe outro pedido e o telefone continua filtrando',
      (tester) async {
    final pesquisa = PesquisaPedidosDelivery(
      filtrar: (_) {},
      consultar: (_) async => (itens: <Map<String, dynamic>>[], incompleto: false),
    );
    addTearDown(pesquisa.dispose);
    pesquisa.pesquisar('mpqrinter0000123456789', agora: true);
    await tester.pump();
    expect(pesquisa.filtro, '@0');
    expect(pesquisa.aviso, contains('Nenhuma transação'));
    pesquisa.pesquisar('11999999999', agora: true);
    await tester.pump();
    expect(pesquisa.filtro, '11999999999');
    pesquisa.pesquisar('#42543', agora: true);
    await tester.pump();
    expect(pesquisa.filtro, '#42543');
  });

  for (final largura in [320.0, 1120.0]) {
    testWidgets('Um campo encontra as tentativas e abre o comprovante em $largura', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(largura, 568);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final consultas = <String>[];
      final pesquisa = PesquisaPedidosDelivery(
        filtrar: (_) {},
        consultar: (busca) async {
          consultas.add(busca);
          return (incompleto: true, itens: [_item(10), _item(11)]);
        },
      );
      addTearDown(pesquisa.dispose);
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: Column(children: [
        TextField(onChanged: pesquisa.pesquisar),
        ConsultaComprovantesDelivery(pesquisa: pesquisa),
      ]))));
      await tester.enterText(find.byType(TextField), 'Tes');
      await tester.enterText(find.byType(TextField), 'Teste');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(consultas, ['Teste']);
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Comprovantes'), findsNothing);
      expect(find.textContaining('Consulta online indisponível'), findsOneWidget);
      expect(find.textContaining('Pedido #10'), findsOneWidget);
      expect(find.textContaining('Aprovado'), findsOneWidget);
      await tester.tap(find.textContaining('Pedido #10'));
      await tester.pumpAndSettle();
      expect(find.text('empresa-9-delivery-10-pagamento-123'), findsOneWidget);
      expect(find.byTooltip('Copiar identificador'), findsWidgets);
      await tester.tap(find.text('Fechar'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, -120));
      await tester.pumpAndSettle();
      expect(find.textContaining('Pendente'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '');
      await tester.pumpAndSettle();
      expect(find.textContaining('Pedido #10'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('A busca do Delivery do aplicativo localiza o Pix e limpa a seleção', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final servico = _ServicoComprovantes();
    final provedor = ProvedorDelivery(servico);
    await tester.pumpWidget(MaterialApp(home: PaginaDelivery(provedor: provedor)));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'mpqrinter123456789011');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(servico.buscado, 'mpqrinter123456789011');
    expect(provedor.pesquisa, '@10');
    expect(find.textContaining('Pedido #10 · Teste'), findsOneWidget);
    await tester.tap(find.byTooltip('Limpar busca'));
    await tester.pumpAndSettle();
    expect(provedor.pesquisa, '');
    expect(find.textContaining('Pedido #10 · Teste'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    provedor.dispose();
  });
}

class _ServicoComprovantes extends ServicoDeliveryTeste {
  String? buscado;
  @override
  Future<ResultadoComprovantes> consultarComprovante(String busca) async {
    buscado = busca;
    return (
      itens: [
        {..._item(10), 'exato': true}
      ],
      incompleto: false
    );
  }
}
