import 'package:app/src/essencial/api/socket/server.dart';
import 'package:app/src/essencial/provedores/usuario/usuario_provedor.dart';
import 'package:app/src/essencial/servicos/modelos/modelo_config_bigchef.dart';
import 'package:app/src/essencial/servicos/servico_config_bigchef.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_dados_cardapio.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_produto.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_destino_impressao.dart';
import 'package:app/src/modulos/cardapio/servicos/servicos_categoria.dart';
import 'package:app/src/modulos/produto/servicos/servico_produto.dart';
import 'package:app/src/essencial/widgets/foto_produto.dart';
import '../../suporte/captura_tela.dart';
import 'package:app/src/modulos/cardapio/paginas/pagina_acompanhar_pedido.dart';
import 'package:app/src/modulos/cardapio/paginas/pagina_cardapio.dart';
import 'package:app/src/modulos/cardapio/paginas/widgets/card_produto_acompanhar.dart';
import 'package:app/src/modulos/cardapio/servicos/servico_cardapio.dart';
import 'package:app/src/modulos/cardapio/uteis/agrupamento_itens_pedido.dart';
import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Modelowordprodutos _produto({
  required String id,
  required String codigo,
  required String nome,
  required String valor,
}) {
  return Modelowordprodutos(
    id: codigo,
    iditensvenda: id,
    nome: nome,
    codigo: codigo,
    estoque: '0',
    tamanho: '',
    foto: '',
    ativo: 'Sim',
    descricao: '',
    valorVenda: valor,
    categoria: '1',
    nomeCategoria: 'Bebidas',
    dataLancado: '2026-09-21T10:47:45',
    habilTipo: '',
    ingredientes: const [],
    quantidade: 1,
  );
}

class _Produtos extends Fake implements ServicoProduto {
  @override
  Future<Modelowordprodutos?> listarPorId(String id, String tamanho,
          {bool modeloRecorrente = false}) async =>
      _produto(
          id: '', codigo: id, nome: 'Água Tônica Schweppes Lata', valor: '6.00')
        ..opcoesPacotes = [];
}

class _Categorias extends Fake implements ServicosCategoria {}

class _ServicoCardapioAgrupamento extends Fake implements ServicoCardapio {
  final exclusoes = <String>[];
  final edicoes = <String>[];
  bool pendente = false;
  bool pago = false;
  double quantidadeServidor = 1;

  @override
  Future<
      ({
        bool sucesso,
        String mensagem,
        ModeloDestinoImpressao? destinoCaixa
      })> cancelarItemFinalizado({
    required TipoCardapio tipo,
    required Modeloworddadoscardapio atendimento,
    required Modelowordprodutos produto,
    required String idMesa,
    required String idComanda,
    required String senhaAdmin,
  }) async {
    if (senhaAdmin != 'autorizado') {
      return (sucesso: false, mensagem: 'Senha recusada', destinoCaixa: null);
    }
    exclusoes.add('${tipo.name}-$idMesa-$idComanda-${produto.iditensvenda}');
    return (sucesso: true, mensagem: 'Cancelado', destinoCaixa: null);
  }

  @override
  Future<(bool, String)> editarProdutoFinalizado({
    required TipoCardapio tipo,
    required Modeloworddadoscardapio atendimento,
    required Modelowordprodutos produto,
    required String idMesa,
    required String idComanda,
    required String idCliente,
    required List<String> impressoes,
  }) async {
    edicoes.add(
        '${tipo.name}-$idMesa-$idComanda-${produto.iditensvenda}-${produto.quantidade}');
    return (true, '');
  }

  @override
  Future<Modeloworddadoscardapio> listarPorId(
    String id,
    TipoCardapio tipo,
    String mostraritens, {
    String? codigoQrcode,
    bool semCache = false,
    bool cachePrimeiro = false,
    bool sincronizarCarrinho = true,
  }) async {
    return Modeloworddadoscardapio(
      id: '138',
      idComanda: tipo == TipoCardapio.mesa ? '0' : '3',
      idMesa: tipo == TipoCardapio.mesa ? '3' : '0',
      status: 'Andamento',
      nome: '${tipo.nome}: 3',
      nomeCliente: '',
      numeroPedido: '138',
      produtos: [
        _produto(
            id: pendente ? 'local-item:77' : '1',
            codigo: '100',
            nome: 'Água Tônica Schweppes Lata',
            valor: '6.00')
          ..valorPago = pago ? '6.00' : '0',
        _produto(
            id: pendente ? 'local-item:77' : '2',
            codigo: '100',
            nome: 'Água Tônica Schweppes Lata',
            valor: '6.00')
          ..quantidade = quantidadeServidor,
        _produto(
            id: '3',
            codigo: '100',
            nome: 'Água Tônica Schweppes Lata',
            valor: '6.00'),
        _produto(
            id: '4', codigo: '200', nome: 'Suco de Laranja', valor: '10.00'),
      ],
    );
  }
}

class _ServicoConfigAgrupamento extends Fake implements ServicoConfigBigchef {
  @override
  Future<ModeloConfigBigchef?> listar({bool forcarAtualizacao = false}) async {
    return ModeloConfigBigchef.fromMap(
        {'permitireditarquantidadeappaposfinalizar': 'Sim'});
  }
}

class _ModuloAgrupamento extends Module {
  final servidor = Server();
  final servico = _ServicoCardapioAgrupamento();

  @override
  void binds(Injector i) {
    i.addInstance<ServicoCardapio>(servico);
    i.addInstance<ServicoProduto>(_Produtos());
    i.addInstance<ServicosCategoria>(_Categorias());
    i.addInstance<ServicoConfigBigchef>(_ServicoConfigAgrupamento());
    i.addInstance<Server>(servidor);
    i.addInstance<UsuarioProvedor>(UsuarioProvedor());
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(carregarFontesDeTeste);
  late _ModuloAgrupamento modulo;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    modulo = _ModuloAgrupamento();
    Modular.init(modulo);
  });

  tearDown(() {
    modulo.servidor.dispose();
    Modular.destroy();
  });

  Future<void> abrirTela(WidgetTester tester,
      {TipoCardapio tipo = TipoCardapio.comanda}) async {
    tester.view.physicalSize = const Size(430, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(RepaintBoundary(
        key: const ValueKey('captura'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: PaginaAcompanharPedido(
            tipo: tipo,
            idComanda: tipo == TipoCardapio.comanda ? '3' : '0',
            idMesa: tipo == TipoCardapio.mesa ? '3' : '0',
            identificacaoCliente: 'Bruno',
            idComandaPedido: '138',
          ),
        )));
    await tester.pumpAndSettle();
  }

  for (final tipo in [TipoCardapio.comanda, TipoCardapio.mesa]) {
    testWidgets('${tipo.nome} altera só o lançamento escolhido entre iguais',
        (tester) async {
      await abrirTela(tester, tipo: tipo);
      expect(find.text('Bruno'), findsOneWidget);
      expect(find.byType(FotoProduto), findsNWidgets(4));
      await capturarTela(tester, 'detalhe_${tipo.name}');
      final alvo = tipo == TipoCardapio.mesa ? 'mesa-3-0' : 'comanda-0-3';
      await tester.tap(find.byKey(const ValueKey('editar_item_2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Aumentar quantidade'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Salvar alterações'));
      await tester.pumpAndSettle();
      expect(modulo.servico.edicoes, ['$alvo-2-2.0']);

      Future<void> excluir(String senha) async {
        await tester.tap(find.byKey(const ValueKey('excluir_item_1')));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), senha);
        await tester.tap(find.text('Confirmar exclusão'));
        await tester.pumpAndSettle();
      }

      await excluir('incorreta');
      expect(modulo.servico.exclusoes, isEmpty);
      expect(find.byKey(const ValueKey('excluir_item_1')), findsOneWidget);
      await excluir('autorizado');
      expect(modulo.servico.exclusoes, ['$alvo-1']);
      final itens = tester
          .widgetList<CardProdutoAcompanhar>(find.byType(CardProdutoAcompanhar))
          .map((e) => e.item);
      expect(itens.map((e) => e.iditensvenda), ['2', '3', '4']);
      expect(itens.map((e) => e.quantidade), [2, 1, 1]);

      // Confirmação do envio e, depois, mudança feita em outro aparelho.
      for (final quantidade in [2.0, 4.0]) {
        modulo.servico.quantidadeServidor = quantidade;
        await tester.tap(find.byTooltip('Atualizar'));
        await tester.pumpAndSettle();
        final atual = tester
            .widgetList<CardProdutoAcompanhar>(
                find.byType(CardProdutoAcompanhar))
            .map((e) => e.item);
        expect(atual.map((e) => e.quantidade), [quantidade, 1, 1]);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets(
      'não permite excluir itens pagos nem alterar lançamentos locais ambíguos',
      (tester) async {
    modulo.servico.pago = true;
    await abrirTela(tester);
    expect(find.byKey(const ValueKey('excluir_item_1')), findsNothing);
    modulo.servico.pendente = true;
    await tester.tap(find.byIcon(Icons.refresh_rounded));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const ValueKey('editar_item_local-item:77')), findsNothing);
    expect(
        find.byKey(const ValueKey('excluir_item_local-item:77')), findsNothing);
    expect(find.byKey(const ValueKey('editar_item_3')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('agrupa, salva e restaura a preferência da tela de detalhes',
      (tester) async {
    await abrirTela(tester);

    final botao = find.byKey(const ValueKey('agrupar_itens_iguais'));
    expect(find.byType(CardProdutoAcompanhar), findsNWidgets(4));
    expect(tester.widget<FilterChip>(botao).selected, isFalse);

    await tester.tap(botao);
    await tester.pumpAndSettle();

    final cardsAgrupados = tester
        .widgetList<CardProdutoAcompanhar>(find.byType(CardProdutoAcompanhar))
        .toList();
    await capturarTela(tester, 'detalhe_agrupado');
    expect(find.byKey(const ValueKey('editar_item_1')), findsNothing);
    expect(find.byKey(const ValueKey('excluir_item_1')), findsNothing);
    expect(cardsAgrupados, hasLength(2));
    expect(cardsAgrupados.first.item.codigo, '100');
    expect(cardsAgrupados.first.item.quantidade, 3);
    expect(tester.widget<FilterChip>(botao).selected, isTrue);
    expect(find.text('Desagrupar iguais'), findsOneWidget);
    expect(find.textContaining('Desagrupe para editar'), findsOneWidget);
    expect(
      (await SharedPreferences.getInstance())
          .getBool(PreferenciaAgrupamentoItensPedido.chave),
      isTrue,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await abrirTela(tester);

    expect(find.byType(CardProdutoAcompanhar), findsNWidgets(2));
    expect(tester.widget<FilterChip>(botao).selected, isTrue);

    await tester.tap(botao);
    await tester.pumpAndSettle();

    expect(find.byType(CardProdutoAcompanhar), findsNWidgets(4));
    expect(tester.widget<FilterChip>(botao).selected, isFalse);
    expect(
      (await SharedPreferences.getInstance())
          .getBool(PreferenciaAgrupamentoItensPedido.chave),
      isFalse,
    );
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
