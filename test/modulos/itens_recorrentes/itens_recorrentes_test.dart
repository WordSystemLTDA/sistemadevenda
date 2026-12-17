import 'package:app/src/essencial/api/dio_cliente.dart';
import 'package:app/src/essencial/api/socket/server.dart';
import 'package:app/src/essencial/provedores/usuario/usuario_modelo.dart';
import 'package:app/src/essencial/provedores/usuario/usuario_provedor.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_categoria.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_dados_opcoes_pacotes.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_opcoes_pacotes.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_produto.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_tamanhos_pizza.dart';
import 'package:app/src/modulos/cardapio/paginas/pagina_cardapio.dart';
import 'package:app/src/modulos/cardapio/provedores/provedor_cardapio.dart';
import 'package:app/src/modulos/cardapio/servicos/servicos_categoria.dart';
import 'package:app/src/modulos/cardapio/servicos/servicos_itens_comanda.dart';
import 'package:app/src/modulos/itens_recorrentes/paginas/pagina_itens_recorrentes.dart';
import 'package:app/src/modulos/itens_recorrentes/paginas/widgets/card_carrinho_itens_recorrentes.dart';
import 'package:app/src/modulos/itens_recorrentes/paginas/widgets/card_itens_recorrentes.dart';
import 'package:app/src/modulos/itens_recorrentes/provedores/provedor_itens_recorrentes.dart';
import 'package:app/src/modulos/itens_recorrentes/servicos/servicos_itens_recorrentes.dart';
import 'package:brasil_fields/brasil_fields.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../cardapio/montagem_pizza_test.dart' show DioClienteTeste;
import '../../suporte/captura_tela.dart';
import '../../essencial/utils/impressao_preparo_test.dart' show produto;
import 'package:app/src/modulos/cardapio/servicos/armazenamento_carrinhos.dart';

class ServicosCategoriaTeste extends Fake implements ServicosCategoria {
  @override
  Future<List<ModeloCategoria>> listar({bool cachePrimeiro = false}) async =>
      [];
}

class ApiPaginaItensRecorrentesTeste extends Fake implements DioCliente {
  @override
  final cliente = Dio();
  Object resposta = {
    'id': '104',
    'status': 'Andamento',
    'nome': 'Comanda: 4',
    'idComanda': '4',
    'idMesa': '0',
    'idCliente': '0',
    'produtos': <dynamic>[],
  };
  bool falhar = false;

  ApiPaginaItensRecorrentesTeste() {
    cliente.interceptors.add(InterceptorsWrapper(onRequest: (opcoes, handler) {
      if (falhar) {
        handler.reject(DioException(
            requestOptions: opcoes, type: DioExceptionType.connectionError));
        return;
      }
      handler.resolve(
          Response(requestOptions: opcoes, statusCode: 200, data: resposta));
    }));
  }
}

class ModuloItensRecorrentesTeste extends Module {
  late final usuarioProvedor = UsuarioProvedor()
    ..setUsuario(UsuarioModelo(
      id: '275',
      empresa: '32',
      nome: 'Atendente',
      nomeEmpresa: 'Restaurante',
    ));
  late final provedorItensRecorrentes = ProvedorItensRecorrentes(
      ServicosItensComanda(DioClienteTeste(), usuarioProvedor));
  late final provedorCardapio =
      ProvedorCardapio(ServicosCategoriaTeste(), usuarioProvedor);
  late final apiPagina = ApiPaginaItensRecorrentesTeste();
  late final servicosItensRecorrentes =
      ServicosItensRecorrentes(apiPagina, usuarioProvedor);
  late final server = Server();

  @override
  void binds(Injector i) {
    i.addInstance<UsuarioProvedor>(usuarioProvedor);
    i.addInstance<ProvedorItensRecorrentes>(provedorItensRecorrentes);
    i.addInstance<ProvedorCardapio>(provedorCardapio);
    i.addInstance<ServicosItensRecorrentes>(servicosItensRecorrentes);
    i.addInstance<Server>(server);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(carregarFontesDeTeste);
  late ModuloItensRecorrentesTeste modulo;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    modulo = ModuloItensRecorrentesTeste();
    Modular.init(modulo);
  });

  tearDown(() {
    modulo.provedorItensRecorrentes.dispose();
    modulo.server.dispose();
    modulo.apiPagina.cliente.close();
    Modular.destroy();
  });

  test('produto aceita id_itens_venda vindo da api', () {
    final produto = _pizzaRecorrente().toMap();
    produto.remove('iditensvenda');
    produto['id_itens_venda'] = 987;

    expect(Modelowordprodutos.fromMap(produto).iditensvenda, '987');
  });

  testWidgets('pagina recorrente mostra erro com retentativa sem tela branca',
      (tester) async {
    modulo.apiPagina.falhar = true;

    await tester.pumpWidget(const MaterialApp(
      home: PaginaItensRecorrentes(
        tipo: TipoCardapio.comanda,
        idComanda: '4',
        idMesa: '0',
        idComandaPedido: '104',
        idCliente: '0',
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('Não foi possível carregar'), findsOneWidget);
    expect(find.text('Tentar novamente'), findsOneWidget);
    expect(tester.takeException(), isNull);

    modulo.apiPagina.falhar = false;
    await tester.tap(find.text('Tentar novamente'));
    await tester.pumpAndSettle();

    expect(find.text('Nenhum item recorrente'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pagina recorrente aceita resposta sem produtos', (tester) async {
    modulo.apiPagina.resposta = {
      'id': 104,
      'status': 'Andamento',
      'nome': 'Comanda: 4',
      'idComanda': 4,
      'idMesa': 0,
      'idCliente': 0,
    };

    await tester.pumpWidget(const MaterialApp(
      home: PaginaItensRecorrentes(
        tipo: TipoCardapio.comanda,
        idComanda: '4',
        idMesa: '0',
        idComandaPedido: '104',
        idCliente: '0',
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Nenhum item recorrente'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (largura, escala) in [(368.0, 1.0), (320.0, 1.5)]) {
    testWidgets('carrinho na mesma linha atualiza a cada toque em $largura',
        (tester) async {
      tester.view.physicalSize = Size(largura, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final bebida = produto(id: '16', codigo: '16', nome: 'Coca Cola 1L')
        ..valorVenda = '8.00'
        ..quantidade = 3;
      final pizza = produto(id: '6', codigo: '6', nome: 'Pizzas')
        ..valorVenda = '38.00';
      modulo.apiPagina.resposta = {
        'id': '104',
        'idComanda': '4',
        'status': 'Andamento',
        'nome': 'Comanda: 3',
        'observacaoDoPedido': 'pizza',
        'produtos': [bebida.toMap(), pizza.toMap()],
      };
      await tester.pumpWidget(RepaintBoundary(
        key: const ValueKey('captura'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(escala)),
            child: child!,
          ),
          home: const PaginaItensRecorrentes(
            tipo: TipoCardapio.comanda,
            idComanda: '4',
            idComandaPedido: '104',
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final botao = find.byTooltip('Abrir carrinho');
      void conferirTotal(double total) {
        expect(
            find.descendant(of: botao, matching: find.text(total.obterReal())),
            findsOneWidget);
      }

      final carrinho = tester.getRect(botao);
      final comprar = tester
          .getRect(find.widgetWithText(FilledButton, 'Comprar outros itens'));
      expect(carrinho.center.dy, comprar.center.dy);
      expect(carrinho.width, greaterThan(comprar.width));
      expect(carrinho.height, greaterThanOrEqualTo(56));
      conferirTotal(0);
      await tester.tap(find.text('Coca Cola 1L'));
      await tester.pumpAndSettle();
      conferirTotal(8);
      await tester.tap(find.text('Coca Cola 1L'));
      await tester.pumpAndSettle();
      conferirTotal(16);
      await capturarTela(tester, 'carrinho_recorrentes_${largura.toInt()}');
      final provedor = modulo.provedorItensRecorrentes;
      await provedor.setarItemCarrinho('104', 0, 3);
      await tester.pumpAndSettle();
      conferirTotal(32);
      expect(
          find.descendant(of: botao, matching: find.text('4')), findsOneWidget);
      await provedor.excluirItemCarrinho('104', 1);
      await tester.pumpAndSettle();
      conferirTotal(24);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
      'mostra cliente, separa personalizações e repete sem perder a montagem',
      (tester) async {
    tester.view.physicalSize = const Size(368, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final lanche = produto(id: '12', nome: 'Dog Burguer Frango', codigo: '12')
      ..iditensvenda = 'local-item:20'
      ..valorVenda = '35.00'
      ..habilTipo = 'Pacote'
      ..observacao = 'Sem cebola'
      ..opcoesPacotesListaFinal = [
        ModeloOpcoesPacotes(
            id: 7,
            titulo: 'Adicionais',
            obrigatorio: false,
            dados: [
              ModeloDadosOpcoesPacotes(
                  id: '1', nome: 'Bacon', valor: '5.00', quantidade: 1)
            ])
      ];
    final dados = {
      'id': '104',
      'idComanda': '4',
      'idMesa': '0',
      'status': 'Andamento',
      'nome': '',
      'nomeCliente': 'Ana',
      'observacaoDoPedido': 'Bruno',
      'produtos': [
        lanche.toMap(),
        lanche.toMap(),
        {...lanche.toMap(), 'observacao': 'Sem tomate'},
        produto(id: '4', nome: 'Suco de laranja', codigo: '4').toMap(),
        {
          ...lanche.toMap(),
          'nome': 'Brinde · Água',
          'valorVenda': '0',
          'iditensvenda': '51'
        },
      ],
    };
    modulo.apiPagina.resposta = dados;
    await tester.pumpWidget(const RepaintBoundary(
      key: ValueKey('captura'),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PaginaItensRecorrentes(
          tipo: TipoCardapio.comanda,
          nomeAtendimento: 'Comanda: 1',
          idComanda: '4',
          idComandaPedido: '104',
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Comanda: 1'), findsOneWidget);
    expect(find.text('Ana'), findsOneWidget);
    expect(find.text('Bruno'), findsNothing);
    expect(find.text('Dog Burguer Frango'), findsNWidgets(2));
    expect(find.text('Brinde · Água'), findsNothing);
    await tester.tap(find.text('Sem cebola'));
    await tester.pumpAndSettle();
    expect(find.text('1 no carrinho'), findsOneWidget);
    final repetido = modulo.provedorItensRecorrentes.itensCarrinho.single;
    expect(repetido.observacao, 'Sem cebola');
    expect(repetido.quantidade, 1);
    expect(
        repetido.opcoesPacotesListaFinal!.single.dados!.single.nome, 'Bacon');
    await capturarTela(tester, 'itens_recorrentes');
    dados['nomeCliente'] = 'Sem Cliente';
    await tester.tap(find.byTooltip('Atualizar'));
    await tester.pumpAndSettle();
    expect(find.text('Bruno'), findsOneWidget);
    dados['status'] = 'Fechamento';
    await tester.tap(find.byTooltip('Atualizar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sem tomate'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(modulo.provedorItensRecorrentes.itensCarrinho, hasLength(1));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('reúne os rascunhos do mesmo atendimento uma única vez', () async {
    final recorrentes = modulo.provedorItensRecorrentes;
    recorrentes.selecionarAtendimento(
        idAtendimento: '104', tipo: 'comanda', idRecurso: '4');
    final conta = recorrentes.contexto!;
    final banco = ArmazenamentoCarrinhos.instancia;
    await recorrentes.inserir('104', produto(id: '2'));
    await banco.alterar(conta, (itens) => itens.add(produto(id: '1')));
    for (var i = 0; i < 2; i++) {
      recorrentes.selecionarAtendimento(
          idAtendimento: '104', tipo: 'comanda', idRecurso: '4');
      await recorrentes.carregarCarrinhoDoCardapio('104');
      expect(recorrentes.itensCarrinho.map((item) => item.id), ['1', '2']);
      expect(await banco.listar(conta, recorrentes: true), isEmpty);
    }
  });

  testWidgets('card recorrente aceita produto antigo incompleto no Android',
      (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final item = Modelowordprodutos.fromMap({
      'id': 1010,
      'nome': 'Coca Cola Lata',
      'codigo': 1010,
      'valorVenda': '',
      'dataLancado': '14/09/2026 15:12:00',
      'habilTipo': 'Normal',
      'quantidade': '1',
      'descontoProduto': {
        'tipodedesconto': 1,
        'valordedesconto': '',
        'valorretirado': null,
      },
    });
    final categoria = ModeloCategoria.fromMap({
      'id': 12,
      'nomeCategoria': 'Bebidas',
      'quantidadeProdutos': 1,
      'tamanhosPizza': [
        {
          'id': 'G',
          'nomedotamanho': 'G',
          'quantpedacos': 8,
          'saboreslimite': 2,
        }
      ],
    });

    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: const TextScaler.linear(2)),
        child: child!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          child: CardItensRecorrentes(
            estaPesquisando: true,
            searchController: null,
            item: item,
            categoria: categoria,
            finalizar: true,
            idComanda: '4',
            idMesa: '0',
            idComandaPedido: '104',
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Coca Cola Lata'), findsOneWidget);
    expect(find.textContaining('Item lançado há:'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (largura, escala) in [(800.0, 1.0), (320.0, 1.0), (320.0, 2.0)]) {
    testWidgets(
        'pizza recorrente mostra montagem e relanca copia exata em $largura escala $escala',
        (tester) async {
      tester.view.physicalSize = Size(largura, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final chamadasHapticas = _capturarFeedbackHaptico();
      final pizza = _pizzaRecorrente(meiaBorda: true);

      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(escala)),
          child: child!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            child: CardItensRecorrentes(
              estaPesquisando: false,
              searchController: null,
              item: pizza,
              categoria: null,
              finalizar: true,
              idComanda: '3',
              idMesa: '0',
              idComandaPedido: '10673',
            ),
          ),
        ),
      ));

      expect(find.text('Pizza de Queijos'), findsOneWidget);
      expect(find.text('Detalhes'), findsNothing);
      expect(find.byIcon(Icons.keyboard_arrow_down), findsOneWidget);
      expect(find.text('Tamanho Pizza'), findsNothing);
      expect(modulo.provedorItensRecorrentes.itensCarrinho, isEmpty);

      await tester.ensureVisible(
          find.byKey(const Key('botao_detalhes_pizza_recorrente')));
      await tester
          .tap(find.byKey(const Key('botao_detalhes_pizza_recorrente')));
      await tester.pumpAndSettle();

      expect(modulo.provedorItensRecorrentes.itensCarrinho, isEmpty);
      expect(find.byIcon(Icons.keyboard_arrow_up), findsOneWidget);
      expect(find.text('Tamanho Pizza'), findsOneWidget);
      expect(find.text('G'), findsOneWidget);
      expect(find.text('(1/3) Mussarela'), findsOneWidget);
      expect(find.text('(1/3) Catupiry Especial'), findsOneWidget);
      expect(find.text('(1/3) Dois Quijos'), findsOneWidget);
      expect(find.text('Selecione as Bordas'), findsOneWidget);
      expect(find.text('Meio - (1/4) Catupiry'), findsOneWidget);
      expect(find.text('Meio - (1/4) Goiabada'), findsOneWidget);
      expect(find.text('Selecione os Adicionais'), findsOneWidget);
      expect(find.text('1x Ervilha'), findsOneWidget);
      expect(find.text('1x Bacon'), findsOneWidget);
      expect(find.text('Selecione os Itens Para Retirar'), findsOneWidget);
      expect(find.text('Cebola'), findsOneWidget);
      expect(find.text('Observação'), findsOneWidget);
      expect(find.text('Sem cebola e cortar bem assada'), findsOneWidget);

      await tester.ensureVisible(
          find.byKey(const Key('botao_detalhes_pizza_recorrente')));
      await tester.pumpAndSettle();
      await tester
          .tap(find.byKey(const Key('botao_detalhes_pizza_recorrente')));
      await tester.pumpAndSettle();

      expect(modulo.provedorItensRecorrentes.itensCarrinho, isEmpty);
      expect(find.text('Tamanho Pizza'), findsNothing);
      expect(find.text('Detalhes'), findsNothing);
      expect(find.byIcon(Icons.keyboard_arrow_down), findsOneWidget);

      await tester.ensureVisible(find.text('Pizza de Queijos'));
      await tester.tap(find.text('Pizza de Queijos'));
      await tester.pumpAndSettle();

      expect(modulo.provedorItensRecorrentes.itensCarrinho, hasLength(1));
      expect(
        chamadasHapticas
            .where((chamada) =>
                chamada.arguments == 'HapticFeedbackType.heavyImpact')
            .length,
        1,
      );
      final relancada = modulo.provedorItensRecorrentes.itensCarrinho.single;
      expect(relancada.nome, 'Pizza de Queijos');
      expect(relancada.valorVenda, '77.00');
      expect(relancada.observacao, 'Sem cebola e cortar bem assada');

      final opcoes = relancada.opcoesPacotesListaFinal!;
      expect(opcoes.where((opcao) => opcao.id == 9).single.dados!.single.nome,
          'G');
      expect(
        opcoes
            .where((opcao) => opcao.id == 10)
            .single
            .dados!
            .map((dado) => dado.nome),
        ['Mussarela', 'Catupiry Especial', 'Dois Quijos'],
      );
      expect(
        opcoes
            .where((opcao) => opcao.id == 6)
            .single
            .dados!
            .map((dado) => dado.nome),
        ['Catupiry', 'Goiabada'],
      );
      expect(
        opcoes
            .where((opcao) => opcao.id == 7)
            .single
            .dados!
            .map((dado) => dado.nome),
        ['Ervilha', 'Bacon'],
      );
      expect(
        opcoes
            .where((opcao) => opcao.id == 8)
            .single
            .dados!
            .map((dado) => dado.nome),
        ['Cebola'],
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('card recorrente mostra quantidade ja adicionada no carrinho',
      (tester) async {
    _capturarFeedbackHaptico();
    final pizza = _pizzaRecorrente();
    final outraPizza = _pizzaRecorrente()
      ..iditensvenda = '10674'
      ..valorVenda = '52.00';

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            KeyedSubtree(
              key: const ValueKey('recorrente_1'),
              child: CardItensRecorrentes(
                estaPesquisando: false,
                searchController: null,
                item: pizza,
                categoria: null,
                finalizar: true,
                idComanda: '3',
                idMesa: '0',
                idComandaPedido: '10673',
              ),
            ),
            KeyedSubtree(
              key: const ValueKey('recorrente_2'),
              child: CardItensRecorrentes(
                estaPesquisando: false,
                searchController: null,
                item: outraPizza,
                categoria: null,
                finalizar: true,
                idComanda: '3',
                idMesa: '0',
                idComandaPedido: '10673',
              ),
            ),
          ],
        ),
      ),
    ));

    expect(find.text('1 no carrinho'), findsNothing);

    await tester.tap(_textoDoCardRecorrente('recorrente_1'));
    await tester.pumpAndSettle();

    expect(find.text('1 no carrinho'), findsOneWidget);
    expect(
        modulo.provedorItensRecorrentes.quantidadeDoItemRecorrente(pizza), 1);

    await tester.tap(_textoDoCardRecorrente('recorrente_1'));
    await tester.pumpAndSettle();

    expect(find.text('2 no carrinho'), findsOneWidget);
    expect(
        modulo.provedorItensRecorrentes.quantidadeDoItemRecorrente(pizza), 2);
    expect(
        modulo.provedorItensRecorrentes.quantidadeDoItemRecorrente(outraPizza),
        0);

    final card = tester.widget<Card>(
      find
          .ancestor(
            of: find.byKey(
                const ValueKey('quantidade_carrinho_recorrente_item:10673')),
            matching: find.byType(Card),
          )
          .first,
    );
    final borda = card.shape as RoundedRectangleBorder;
    expect(borda.side.width, greaterThan(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('selecionar sabor de pizza em itens recorrentes vibra',
      (tester) async {
    final chamadasHapticas = _capturarFeedbackHaptico();
    modulo.provedorCardapio.tamanhosPizza = ModeloTamanhosPizza(
      id: 'G',
      nomedotamanho: 'G',
      quantpedacos: '8',
      saboreslimite: '3',
    );

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CardItensRecorrentes(
          estaPesquisando: false,
          searchController: null,
          item: _pizzaRecorrente(),
          categoria: null,
          finalizar: true,
          idComanda: '3',
          idMesa: '0',
          idComandaPedido: '10673',
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Pizza de Queijos'));
    await tester.pump();

    expect(modulo.provedorCardapio.saboresPizzaSelecionados, hasLength(1));
    expect(
      chamadasHapticas
          .where((chamada) =>
              chamada.arguments == 'HapticFeedbackType.mediumImpact')
          .length,
      1,
    );
    expect(modulo.provedorItensRecorrentes.itensCarrinho, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'carrinho recorrente mostra sabores da pizza e codigos habilitados',
      (tester) async {
    final pizza = _pizzaRecorrente(meiaBorda: true);
    final sabores = pizza.opcoesPacotesListaFinal!
        .where((opcao) => opcao.id == 10)
        .single
        .dados!;
    sabores[0] = ModeloDadosOpcoesPacotes(
      id: '1',
      nome: 'Mussarela',
      codigo: '1',
      imprimirCodigoProdutoPreparo: 'Sim',
      valor: '19.00',
      quantimaximaselecao: '1/3',
    );
    sabores[1] = ModeloDadosOpcoesPacotes(
      id: '2',
      nome: 'Catupiry Especial',
      codigo: '2',
      imprimirCodigoProdutoPreparo: 'Sim',
      valor: '19.00',
      quantimaximaselecao: '1/3',
    );
    sabores[2] = ModeloDadosOpcoesPacotes(
      id: '3',
      nome: 'Dois Quijos',
      codigo: '3',
      imprimirCodigoProdutoPreparo: 'Sim',
      valor: '20.00',
      quantimaximaselecao: '1/3',
    );

    const nomePizza =
        '1 - (1/3) Mussarela\n2 - (1/3) Catupiry Especial\n3 - (1/3) Dois Quijos';

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: CardCarrinhoItensRecorrentes(
            item: pizza,
            index: 0,
            idComanda: '3',
            idComandaPedido: '10673',
            idMesa: '0',
            value: null,
            setarQuantidade: (_) {},
          ),
        ),
      ),
    ));

    expect(find.text('Pizza de Queijos'), findsNothing);
    expect(find.text(nomePizza), findsOneWidget);

    await tester.tap(find.byTooltip('Mostrar detalhes'));
    await tester.pumpAndSettle();

    expect(find.text('Sabores Pizza (3)'), findsOneWidget);
    expect(find.text('1 - (1/3) Mussarela'), findsOneWidget);
    expect(find.text('2 - (1/3) Catupiry Especial'), findsOneWidget);
    expect(find.text('3 - (1/3) Dois Quijos'), findsOneWidget);
    expect(find.text('Meio (1/2)'), findsOneWidget);
    expect(find.text('Meio - (1/4) Catupiry'), findsOneWidget);
    expect(find.text('Meio - (1/4) Goiabada'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

List<MethodCall> _capturarFeedbackHaptico() {
  final chamadas = <MethodCall>[];
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, (methodCall) async {
    if (methodCall.method == 'HapticFeedback.vibrate') {
      chamadas.add(methodCall);
    }
    return null;
  });
  addTearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });
  return chamadas;
}

Finder _textoDoCardRecorrente(String key) {
  return find
      .descendant(
        of: find.byKey(ValueKey(key)),
        matching: find.text('Pizza de Queijos'),
      )
      .first;
}

Modelowordprodutos _pizzaRecorrente({bool meiaBorda = false}) {
  return Modelowordprodutos(
    id: '1',
    iditensvenda: '10673',
    nome: 'Pizza de Queijos',
    codigo: '1',
    estoque: '0',
    tamanho: '',
    foto: '',
    ativo: 'Sim',
    descricao: '',
    valorVenda: '77.00',
    categoria: '47',
    nomeCategoria: 'Pizza de Queijos',
    dataLancado:
        DateTime.now().subtract(const Duration(minutes: 2)).toIso8601String(),
    habilTipo: 'Pacote',
    ingredientes: [],
    quantidade: 1,
    observacao: 'Sem cebola e cortar bem assada',
    opcoesPacotesListaFinal: [
      ModeloOpcoesPacotes(
        id: 9,
        titulo: 'Tamanho Pizza',
        tipo: 1,
        obrigatorio: false,
        dados: [
          ModeloDadosOpcoesPacotes(
            id: '3',
            nome: 'G',
            valor: '58.00',
          ),
        ],
      ),
      ModeloOpcoesPacotes(
        id: 10,
        titulo: 'Sabores Pizza (3)',
        tipo: 1,
        obrigatorio: false,
        dados: [
          ModeloDadosOpcoesPacotes(
            id: '1',
            nome: 'Mussarela',
            valor: '19.00',
            quantimaximaselecao: '1/3',
          ),
          ModeloDadosOpcoesPacotes(
            id: '2',
            nome: 'Catupiry Especial',
            valor: '19.00',
            quantimaximaselecao: '1/3',
          ),
          ModeloDadosOpcoesPacotes(
            id: '3',
            nome: 'Dois Quijos',
            valor: '20.00',
            quantimaximaselecao: '1/3',
          ),
        ],
      ),
      ModeloOpcoesPacotes(
        id: 6,
        titulo: 'Selecione as Bordas',
        tipo: 4,
        obrigatorio: false,
        dados: [
          ModeloDadosOpcoesPacotes(
            id: '10',
            nome: 'Catupiry',
            valor: '12.00',
            somenteMetadeBorda: meiaBorda,
          ),
          ModeloDadosOpcoesPacotes(
            id: '11',
            nome: 'Goiabada',
            valor: '12.00',
            somenteMetadeBorda: meiaBorda,
          ),
        ],
      ),
      ModeloOpcoesPacotes(
        id: 7,
        titulo: 'Selecione os Adicionais',
        tipo: 3,
        obrigatorio: false,
        dados: [
          ModeloDadosOpcoesPacotes(
            id: '20',
            nome: 'Ervilha',
            valor: '3.00',
            quantidade: 1,
          ),
          ModeloDadosOpcoesPacotes(
            id: '21',
            nome: 'Bacon',
            valor: '4.00',
            quantidade: 1,
          ),
        ],
      ),
      ModeloOpcoesPacotes(
        id: 8,
        titulo: 'Selecione os Itens Para Retirar',
        tipo: 4,
        obrigatorio: false,
        dados: [
          ModeloDadosOpcoesPacotes(
            id: '30',
            nome: 'Cebola',
            valor: '0.00',
          ),
        ],
      ),
    ],
  );
}
