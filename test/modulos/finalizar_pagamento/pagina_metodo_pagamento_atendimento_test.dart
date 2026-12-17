import 'package:app/src/modulos/cardapio/modelos/modelo_produto.dart';
import 'package:app/src/modulos/cardapio/paginas/pagina_cardapio.dart';
import 'package:app/src/modulos/finalizar_pagamento/modelos/banco_pix_modelo.dart';
import 'package:app/src/modulos/finalizar_pagamento/modelos/fluxo_finalizacao_atendimento.dart';
import 'package:app/src/modulos/finalizar_pagamento/paginas/pagina_metodo_pagamento_atendimento.dart';
import 'package:app/src/modulos/finalizar_pagamento/servicos/servico_finalizar_pagamento.dart';
import 'package:app/src/modulos/finalizar_pagamento/uteis/calculo_finalizacao_atendimento.dart';
import 'package:app/src/modulos/finalizar_pagamento/paginas/pagina_acrescimos_descontos_atendimento.dart';
import 'package:app/src/modulos/finalizar_pagamento/paginas/widgets/campo_cupom.dart';
import 'package:app/src/modulos/finalizar_pagamento/modelos/promocao_pagamento.dart';
import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../suporte/captura_tela.dart';

class _PagamentoFake extends Fake implements ServicoFinalizarPagamento {
  final chamadas = <Map<String, Object?>>[];

  @override
  Future<List<PromocaoPagamento>> listarPromocoes({
    required String id,
    required String cliente,
    required TipoCardapio tipo,
    required int baseCentavos,
  }) async {
    expect(id, '138');
    expect(cliente, '8');
    expect(baseCentavos, 3600);
    return PromocaoPagamento.lerResposta({
      'sucesso': true,
      'promocoes': [
        for (final codigo in ['QUINTA16', 'OUTRO'])
          {
            'codigo': codigo,
            'desconto_centavos': 360,
            'aviso': '',
            'campanhas': [
              {
                'nome': codigo == 'QUINTA16'
                    ? 'Cupom válido hoje'
                    : 'Aniversário da loja',
                'fim': '2026-12-23 23:59:00',
                'de': '00:00',
                'ate': '24:00',
                'tipo': 'percentual',
                'valor': 10,
                'base': 'pedido',
                'minimo': 500,
                'teto': 1000,
                'quantidade': 0,
                'por_cliente': 1,
                'limite': 5,
                'restantes': 4,
                'unidade': 'pedido',
                'grupo': 'local',
                'diaria': false,
              }
            ]
          }
      ]
    }, 3600);
  }

  @override
  Future<int> validarCupom({
    required String id,
    required String cliente,
    required TipoCardapio tipo,
    required String codigo,
    required int baseCentavos,
  }) async {
    expect(id, '138');
    expect(cliente, '8');
    if (codigo == 'OFERTA') throw StateError('Sem promoção automática.');
    if (codigo == 'OUTRO') throw StateError('Cupom esgotado.');
    if (codigo == 'QUINTA16') {
      expect(baseCentavos, 3600);
      return 360;
    }
    expect(tipo, TipoCardapio.comanda);
    expect(codigo, 'TESTE12345');
    expect(baseCentavos, 4500);
    return baseCentavos;
  }

  @override
  Future<
      ({
        bool sucesso,
        String mensagem,
        bool finalizou,
        String idVenda,
        double totalPago,
      })> pagarContaAtendimento({
    required String id,
    required String idComanda,
    required String idMesa,
    required String cliente,
    required TipoCardapio tipo,
    required double valorLancamento,
    required double valorOriginal,
    required double valorAPagar,
    required double troco,
    required int pagamentoSelecionado,
    required int quantidadePessoas,
    required DateTime vencimento,
    required List<Modelowordprodutos> produtosParaFinalizar,
    required bool modoProdutoParcial,
    String valorTaxaServico = '0',
    String valorEntrega = '0',
    String tipoEntrega = '0',
    String valorDesconto = '0',
    String? cupom,
    String valorAcrescimo = '0',
    bool salvarOffline = false,
    String nomeForma = '',
    int? pagoConferidoCentavos,
  }) async {
    chamadas.add({
      'cupom': cupom,
      'valorDesconto': valorDesconto,
      'forma': pagamentoSelecionado,
      'valorLancamento': valorLancamento,
      'valorAPagar': valorAPagar,
      'troco': troco,
      'modoProdutoParcial': modoProdutoParcial,
      'produtos': produtosParaFinalizar,
    });
    return (
      sucesso: true,
      mensagem: 'Pagamento registrado.',
      finalizou: false,
      idVenda: '138',
      totalPago: valorLancamento - troco,
    );
  }
}

class _ModuloTeste extends Module {
  final _PagamentoFake pagamento;

  _ModuloTeste(this.pagamento);

  @override
  void binds(Injector i) {
    i.addInstance<ServicoFinalizarPagamento>(pagamento);
  }
}

Modelowordprodutos _produto() => Modelowordprodutos(
      id: '100',
      iditensvenda: '77',
      nome: 'Produtos selecionados',
      codigo: '100',
      estoque: '0',
      tamanho: '',
      foto: '',
      ativo: 'Sim',
      descricao: '',
      valorVenda: '45.00',
      valorTotalVendas: '45.00',
      valorPago: '0',
      categoria: '1',
      nomeCategoria: 'Teste',
      habilTipo: '',
      ingredientes: const [],
      quantidade: 1,
    );

FluxoFinalizacaoAtendimento _fluxo(ModoRecebimentoAtendimento modo,
        {int base = 4500}) =>
    FluxoFinalizacaoAtendimento(
      idAtendimento: '138',
      idComanda: '3',
      idMesa: '0',
      idCliente: '8',
      titulo: 'Comanda: 3',
      tipo: TipoCardapio.comanda,
      modo: modo,
      quantidadePessoas: 1,
      produtosSelecionados: modo == ModoRecebimentoAtendimento.porProduto
          ? [_produto()]
          : const [],
      valorBaseCentavos: base,
      valorPagoCentavos: 0,
      valorDescontoCentavos: 0,
      valorAcrescimoCentavos: 0,
      valorTaxaServico: '0',
    );

void main() {
  late _PagamentoFake pagamento;

  setUp(() {
    pagamento = _PagamentoFake();
    Modular.init(_ModuloTeste(pagamento));
  });
  tearDown(Modular.destroy);

  Future<void> abrir(
    WidgetTester tester,
    ModoRecebimentoAtendimento modo,
  ) async {
    tester.view.physicalSize = const Size(430, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      home: PaginaMetodoPagamentoAtendimento(
        fluxo: _fluxo(modo),
        forma: BancoPixModelo(id: '1', nome: 'Dinheiro'),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> informarValor(WidgetTester tester, String valor) async {
    await tester.enterText(
      find.byKey(const ValueKey('valor_recebido_atendimento')),
      valor,
    );
    await tester.pumpAndSettle();
  }

  Future<void> finalizar(WidgetTester tester) async {
    final botao = find.byKey(const ValueKey('finalizar_pagamento_atendimento'));
    await tester.ensureVisible(botao);
    await tester.tap(botao);
    await tester.pumpAndSettle();
  }

  for (final tipo in [
    TipoCardapio.mesa,
    TipoCardapio.comanda,
    TipoCardapio.balcao,
    TipoCardapio.delivery
  ]) {
    testWidgets('pesquisa, aplica e troca com revalidação em $tipo',
        (tester) async {
      tester.view.physicalSize =
          Size(tipo == TipoCardapio.comanda ? 320 : 390, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      String? cupom;
      int desconto = 0;
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: Padding(
        padding: const EdgeInsets.all(14),
        child: CampoCupom(
            id: '138',
            cliente: '8',
            tipo: tipo,
            baseCentavos: 3600,
            aoAlterar: (c, v) {
              cupom = c;
              desconto = v;
            }),
      ))));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Buscar promoções'));
      await tester.pumpAndSettle();
      expect(find.text('Promoções ativas'), findsOneWidget);
      expect(find.text('Cupom válido hoje'), findsOneWidget);
      expect(find.text('Restam 4 de 5 pedidos · Salão'), findsWidgets);
      await tester.enterText(find.byType(TextField), 'quinta 16');
      await tester.pumpAndSettle();
      expect(find.text('Aniversário da loja'), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, 'Aplicar'));
      await tester.pumpAndSettle();
      expect(cupom, 'QUINTA16');
      expect(desconto, 360);
      expect(find.textContaining('3,60'), findsOneWidget);
      await tester.tap(find.byTooltip('Buscar promoções'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'aniversario');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Trocar'));
      await tester.pumpAndSettle();
      expect(find.text('Cupom esgotado.'), findsOneWidget);
      expect(cupom, 'QUINTA16');
      expect(desconto, 360);
      await tester.tap(find.text('Remover'));
      await tester.pumpAndSettle();
      expect(cupom, isNull);
      expect(desconto, 0);
    });
  }

  setUpAll(carregarFontesDeTeste);

  testWidgets('o cupom pesquisado atualiza os campos e o total da conta',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(
          fontFamily: 'Roboto',
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple)),
      debugShowCheckedModeBanner: false,
      builder: (_, child) =>
          RepaintBoundary(key: const ValueKey('captura'), child: child!),
      home: PaginaAcrescimosDescontosAtendimento(
        fluxo: _fluxo(ModoRecebimentoAtendimento.contaInteira, base: 3600),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('Buscar promoções'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Buscar promoções'));
    await tester.pumpAndSettle();
    await capturarTela(tester, 'promocoes_pagamento');
    await tester.tap(find.widgetWithText(FilledButton, 'Aplicar').first);
    await tester.pumpAndSettle();
    expect(find.text('QUINTA16'), findsOneWidget);
    expect(find.textContaining('32,40'), findsWidgets);
    expect(find.textContaining('3,60'), findsWidgets);
    await capturarTela(tester, 'promocao_aplicada');
    await tester.tap(find.text('Remover'));
    await tester.pumpAndSettle();
    expect(find.textContaining('32,40'), findsNothing);
    expect(find.textContaining('36,00'), findsWidgets);
  });

  testWidgets('cupom integral fecha a comanda sem receber dinheiro',
      (tester) async {
    tester.view.physicalSize = const Size(430, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      home: PaginaAcrescimosDescontosAtendimento(
        fluxo: _fluxo(ModoRecebimentoAtendimento.contaInteira),
      ),
    ));
    final entrada = find.descendant(
        of: find.byType(CampoCupom), matching: find.byType(TextField));
    await tester.ensureVisible(entrada);
    await tester.enterText(entrada, 'teste12345');
    await tester.tap(find.text('Aplicar'));
    await tester.pumpAndSettle();
    final camposDesconto = find.descendant(
      of: find.byType(CampoDescontoDoCupom),
      matching: find.byType(TextField),
    );
    expect(camposDesconto, findsNWidgets(2));
    expect(tester.widget<TextField>(camposDesconto.first).controller?.text,
        '100,00%');
    expect(tester.widget<TextField>(camposDesconto.last).controller?.text,
        contains('45,00'));
    expect(
        tester
            .widgetList<TextField>(camposDesconto)
            .every((campo) => campo.readOnly),
        isTrue);
    expect(pagamento.chamadas, isEmpty);
    await tester
        .tap(find.byKey(const ValueKey('avancar_acrescimos_atendimento')));
    await tester.pumpAndSettle();
    await finalizar(tester);
    expect(find.textContaining('O cupom cobre o saldo'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Confirmar'));
    await tester.pumpAndSettle();
    final chamada = pagamento.chamadas.single;
    expect(chamada['cupom'], 'TESTE12345');
    expect(chamada['valorDesconto'], '45.00');
    expect(chamada['forma'], 0);
    expect(chamada['valorLancamento'], 0);
    expect(chamada['valorAPagar'], 0);
  });

  testWidgets('produto recebe parte em dinheiro e preserva o restante',
      (tester) async {
    await abrir(tester, ModoRecebimentoAtendimento.porProduto);
    await informarValor(tester, '30');

    expect(
        find.byKey(const ValueKey('falta_pagamento_produtos')), findsOneWidget);
    expect(find.text('Falta para os produtos selecionados'), findsOneWidget);
    expect(find.textContaining('15,00'), findsOneWidget);

    await finalizar(tester);
    expect(find.textContaining('Restará'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Confirmar'));
    await tester.pumpAndSettle();

    expect(pagamento.chamadas, hasLength(1));
    final chamada = pagamento.chamadas.single;
    expect(chamada['valorLancamento'], 30);
    expect(chamada['valorAPagar'], 45);
    expect(chamada['troco'], 0);
    expect(chamada['modoProdutoParcial'], isTrue);
    expect(chamada['produtos'], hasLength(1));
  });

  testWidgets('produto calcula troco sem registrar valor acima do devido',
      (tester) async {
    await abrir(tester, ModoRecebimentoAtendimento.porProduto);
    await informarValor(tester, '50');

    expect(find.text('Troco'), findsOneWidget);
    expect(
      find.byWidgetPredicate((widget) =>
          widget is Text &&
          widget.data?.contains('5,00') == true &&
          widget.data?.contains('45,00') == false),
      findsOneWidget,
    );
    expect(
        find.byKey(const ValueKey('falta_pagamento_produtos')), findsNothing);

    await finalizar(tester);
    expect(find.textContaining('Troco:'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Confirmar'));
    await tester.pumpAndSettle();

    final chamada = pagamento.chamadas.single;
    expect(chamada['valorLancamento'], 50);
    expect(chamada['valorAPagar'], 45);
    expect(chamada['troco'], 5);
  });

  testWidgets('conta inteira continua bloqueando dinheiro insuficiente',
      (tester) async {
    await abrir(tester, ModoRecebimentoAtendimento.contaInteira);
    await informarValor(tester, '30');
    await finalizar(tester);

    expect(find.text('O valor recebido em dinheiro é insuficiente.'),
        findsOneWidget);
    expect(pagamento.chamadas, isEmpty);
  });
}
