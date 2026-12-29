import 'dart:convert';

import 'package:app/src/essencial/api/socket/server.dart';
import 'package:app/src/essencial/servicos/modelos/modelo_config_bigchef.dart';
import 'package:app/src/essencial/utils/dados_impressao_preparo.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_dados_opcoes_pacotes.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_opcoes_pacotes.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_produto.dart';
import 'package:app/src/modulos/cardapio/modelos/montagem_ingrediente_cardapio.dart';
import 'package:app/src/modulos/cardapio/paginas/pagina_cardapio.dart';
import 'package:app/src/modulos/cardapio/paginas/widgets/detalhes_pedido_venda.dart';
import 'package:app/src/modulos/cardapio/servicos/servico_edicao_pedido.dart';
import 'package:app/src/modulos/delivery/paginas/pagina_detalhes_delivery.dart';
import 'package:app/src/modulos/delivery/paginas/pagina_novo_delivery.dart';
import 'package:app/src/modulos/delivery/servicos/impressao_delivery.dart';
import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../essencial/utils/impressao_preparo_test.dart' as imp;
import '../../suporte/captura_tela.dart';
import 'delivery_test.dart';

Modelowordprodutos pizzaDetalhada({String item = '99'}) => imp.produto(
    id: '101', nome: 'Mussarela', computador: 'COZINHA')
  ..iditensvenda = item
  ..versaoEdicao = 'versao-$item'
  ..nomeCategoria = 'Pizza de Queijos'
  ..valorVenda = '85.00'
  ..observacao = 'Sem cebola, cortar em oito pedaços.'
  ..opcoesPacotesListaFinal = [
    ModeloOpcoesPacotes(
        id: 9,
        titulo: 'Tamanho Pizza',
        obrigatorio: false,
        dados: [ModeloDadosOpcoesPacotes(id: '2', nome: 'G', valor: '60')]),
    ModeloOpcoesPacotes(
        id: 10,
        titulo: 'Sabores Pizza (3)',
        obrigatorio: false,
        dados: [
          for (final (id, nome) in [
            ('101', 'Mussarela'),
            ('102', 'Catupiry Especial'),
            ('103', 'Dois Queijos')
          ])
            ModeloDadosOpcoesPacotes(
                id: id, nome: nome, valor: '20', quantimaximaselecao: '1/3')
        ]),
    ModeloOpcoesPacotes(id: 6, titulo: 'Bordas', obrigatorio: false, dados: [
      for (final nome in ['Cheddar', 'Goiabada'])
        ModeloDadosOpcoesPacotes(id: '4', nome: nome, valor: '6')
    ]),
    ModeloOpcoesPacotes(
        id: 7,
        titulo: 'Adicionais',
        obrigatorio: false,
        dados: [
          ModeloDadosOpcoesPacotes(
              id: '5', nome: 'Mussarela', valor: '10', quantidade: 1),
          ModeloDadosOpcoesPacotes(
              id: '6', nome: 'Milho', valor: '3', quantidade: 1)
        ]),
  ];

Modelowordprodutos almocoComAlteracoes() =>
    imp.produto(id: '436', nome: 'Almoço Livre', computador: 'COZINHA')
      ..idCategoriaCardapio = '3'
      ..opcoesPacotesListaFinal = [
        ModeloOpcoesPacotes(
          id: 12,
          titulo: 'Ingredientes do Cardápio',
          tipo: 8,
          obrigatorio: false,
          dados: [
            for (final (id, nome) in [('20', 'Feijão'), ('21', 'Frango')])
              ModeloDadosOpcoesPacotes(
                id: id,
                nome: nome,
                idCategoriaCardapio: '3',
                montagemCardapio: MontagemIngredienteCardapio(
                  nomeOriginal: nome,
                  acao: AcaoIngredienteCardapio.sem,
                ),
              ),
          ],
        ),
      ];

void main() {
  setUpAll(carregarFontesDeTeste);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('prepara exibicao sem mudar o produto original nem duplicar valores',
      () {
    final original = pizzaDetalhada();
    final antes = jsonEncode(original.toMap());
    final exibicao = produtoParaDetalhesPedido(original);
    expect(exibicao.nome, 'Pizza de Queijos');
    expect(exibicao.valorVenda, '85.00');
    expect(exibicao.opcoesPacotesListaFinal![1].dados!.first.nome,
        '(1/3) Mussarela');
    expect(
        exibicao.opcoesPacotesListaFinal![1].dados!.first.quantimaximaselecao,
        isNull);
    expect(jsonEncode(original.toMap()), antes);
  });

  test('duas pizzas do mesmo produto nao trocam as montagens', () {
    final primeira = pizzaDetalhada(item: '1')..observacao = 'Primeira';
    final segunda = pizzaDetalhada(item: '2')..observacao = 'Segunda';
    final pedido = pedidoTeste(campos: {
      'produtos': [segunda.toMap(), primeira.toMap()]
    });
    final resultado = ImpressaoDelivery.produtosComDetalhesDoPedido(pedido, [
      imp.produto(id: '101')..iditensvenda = '1',
      imp.produto(id: '101')..iditensvenda = '2',
    ]);
    expect(resultado.map((p) => p.observacao), ['Primeira', 'Segunda']);
    expect(resultado.map((p) => p.versaoEdicao), ['versao-1', 'versao-2']);
  });

  test('comprovante mantém a categoria do produto quando faltam dados no pedido', () {
    final base = imp.produto(id: '17')..categoria = '65';
    final local = imp.produto(id: '17')..categoria = '66';
    String categoria(String id, String valor) {
      final pedido = pedidoTeste(campos: {
        'produtos': [(imp.produto(id: id)..categoria = valor).toMap()]
      });
      final item = ImpressaoDelivery.produtosComDetalhesDoPedido(
        pedido, [base], detalhesLocais: [local],
      ).single;
      return item.toMap(paraImpressao: true)['categoria'];
    }

    expect(categoria('17', '70'), '70');
    expect(categoria('17', ''), '65');
    expect(categoria('18', ''), isEmpty);
    base.categoria = '';
    expect(categoria('17', '0'), '66');
  });

  test('no combo só completa a categoria dos itens presentes pelo ID', () {
    Modelowordprodutos combo(List<Modelowordprodutos> itens) =>
        imp.produto(id: '14')..opcoesPacotesListaFinal = [
          ModeloOpcoesPacotes(
            id: 2, titulo: 'Combos', fluxoCombo: true, obrigatorio: false,
            dados: [], produtos: itens,
          ),
        ];
    final pedido = pedidoTeste(campos: {
      'produtos': [combo([
        imp.produto(id: '13')..categoria = '89',
        imp.produto(id: '17')..categoria = '65',
      ]).toMap()]
    });
    final atualizado = combo([
      imp.produto(id: '17')..categoria = '',
      imp.produto(id: '16')..categoria = '67',
    ]);
    final produto = ImpressaoDelivery.produtosComDetalhesDoPedido(pedido, [atualizado]).single;
    final itens = produto.opcoesPacotesListaFinal!.single.produtos!;
    expect(itens.map((p) => (p.id, p.categoria)), [('17', '65'), ('16', '67')]);
  });

  test('recupera montagem local quando API antiga devolve opcoes vazias', () {
    final produtoApi =
        imp.produto(id: '436', nome: 'Almoço Livre', computador: 'COZINHA')
          ..iditensvenda = '900'
          ..valorVenda = '45.00'
          ..opcoesPacotesListaFinal = [];
    final local = almocoComAlteracoes()..valorVenda = '999.00';
    final pedido = pedidoTeste(campos: {
      'produtos': [produtoApi.toMap()]
    });

    final resultado = ImpressaoDelivery.produtosComDetalhesDoPedido(
      pedido,
      [produtoApi],
      detalhesLocais: [local],
    ).single;

    expect(resultado.valorVenda, '45.00');
    expect(resultado.destinoDeImpressao?.nomedopc, 'COZINHA');
    final ingredientes = resultado.opcoesPacotesListaFinal!.single.dados!;
    expect(ingredientes.map((item) => item.nome), ['Feijão', 'Frango']);
    expect(
      ingredientes.map((item) => item.montagemCardapio?.acao),
      everyElement(AcaoIngredienteCardapio.sem),
    );
  });

  test('preparo usa montagem local quando as duas consultas omitem detalhes',
      () async {
    final servidor = imp.ServidorTeste();
    Modular.init(imp.ModuloImpressaoTeste(servidor));
    addTearDown(Modular.destroy);
    final produtoApi =
        imp.produto(id: '436', nome: 'Almoço Livre', computador: 'COZINHA')
          ..iditensvenda = '900'
          ..opcoesPacotesListaFinal = [];
    final s = ServicoDeliveryTeste()
      ..produtosCardapio = [produtoApi]
      ..produtosLocais = [almocoComAlteracoes()]
      ..atual = pedidoTeste(campos: {
        'produtos': [produtoApi.toMap()]
      });

    await ImpressaoDelivery.imprimir(s, servidor, s.atual, preparo: true);

    final produto =
        ((servidor.mensagens.single['produtos'] as List).single as Map);
    expect(jsonEncode(produto), contains('Feijão'));
    expect(jsonEncode(produto), contains('Frango'));
    expect(jsonEncode(produto), contains('sem'));
  });

  test('preparo une cardapio local quando API devolve apenas adicionais', () {
    final produtoApi =
        imp.produto(id: '436', nome: 'Almoço Livre', computador: 'COZINHA')
          ..iditensvenda = '900'
          ..opcoesPacotesListaFinal = [
            imp.adicionais(['Ovo']),
          ];
    final local = almocoComAlteracoes()..iditensvenda = '900';
    final pedido = pedidoTeste(campos: {
      'produtos': [produtoApi.toMap()]
    });

    final resultado = ImpressaoDelivery.produtosComDetalhesDoPedido(
      pedido,
      [produtoApi],
      detalhesLocais: [local],
    ).single;
    final ids = resultado.opcoesPacotesListaFinal!.map((grupo) => grupo.id);
    expect(ids, containsAll(<int>[7, 12]));

    final preparo = DadosImpressaoPreparo.produto(resultado);
    final json = jsonEncode(preparo);
    expect(json, contains('Sem   - Feijão'));
    expect(json, contains('Sem   - Frango'));
    expect(json, contains('Ovo'));
  });

  test('preparo recompõe tamanho sabores bordas e adicionais da pizza', () {
    final completa = pizzaDetalhada(item: '901');
    final produtoApi = Modelowordprodutos.fromMap(completa.toMap())
      ..opcoesPacotesListaFinal = [
        completa.opcoesPacotesListaFinal![0],
      ];
    final produtoResumo = Modelowordprodutos.fromMap(completa.toMap())
      ..opcoesPacotesListaFinal = [
        completa.opcoesPacotesListaFinal![3],
      ];
    final pedido = pedidoTeste(campos: {
      'produtos': [produtoResumo.toMap()]
    });

    final resultado = ImpressaoDelivery.produtosComDetalhesDoPedido(
      pedido,
      [produtoApi],
      detalhesLocais: [completa],
    ).single;
    final grupos = resultado.opcoesPacotesListaFinal!;
    expect(grupos.map((grupo) => grupo.id).toSet(), <int>{9, 10, 6, 7});

    final preparo = jsonEncode(DadosImpressaoPreparo.produto(resultado));
    for (final detalhe in [
      'Tamanho Pizza',
      'Mussarela',
      'Catupiry Especial',
      'Dois Queijos',
      'Cheddar',
      'Goiabada',
      'Milho',
    ]) {
      expect(preparo, contains(detalhe));
    }
  });

  test('edicao envia ID do item e versao, sem alterar pagamentos', () async {
    final s = ServicoDeliveryTeste();
    final original = pizzaDetalhada();
    final alterado = Modelowordprodutos.fromMap(original.toMap())
      ..quantidade = 2;
    for (final tipo in [TipoCardapio.delivery, TipoCardapio.balcao]) {
      await ServicoEdicaoPedido(s)
          .salvarProduto(tipo, '25', original, alterado);
      final (rota, dados) = s.gravacoes.last;
      expect(rota, 'pedidos/editar.php');
      expect(dados['tipo'], tipo.nome);
      expect(dados['original']['versaoEdicao'], 'versao-99');
      expect(dados['produto']['iditensvenda'], '99');
      expect(dados['produto']['quantidade'], 2);
      expect(dados.containsKey('pagamento'), isFalse);
    }
  });

  test('reenvia preparo completo e comprovante resumido do entregador',
      () async {
    final servidor = imp.ServidorTeste();
    Modular.init(imp.ModuloImpressaoTeste(servidor));
    addTearDown(Modular.destroy);
    final s = ServicoDeliveryTeste()..produtosCardapio = [pizzaDetalhada()];
    final pedido = pedidoTeste(campos: {
      'produtos': [pizzaDetalhada().toMap()],
      'valorVenda': '89.00',
      'valordaentrega': '4.00',
      'somaValorHistorico': '88.00'
    });
    await ImpressaoDelivery.imprimir(s, servidor, pedido, ambos: true);
    expect(servidor.mensagens.map((m) => m['tipoImpressao']), ['1', '3']);
    final preparo = jsonEncode(servidor.mensagens.first['produtos']);
    final entregador = jsonEncode(servidor.mensagens.last['produtos']);
    final item = (servidor.mensagens.last['produtos'] as List).single;
    expect(item['valorVenda'], '85.00');
    expect(item['quantidade'], 1);
    for (final sabor in [
      'Mussarela',
      'Catupiry Especial',
      'Dois Queijos',
    ]) {
      expect(preparo, contains(sabor));
      expect(entregador, contains(sabor));
    }
    for (final detalhe in [
      'Cheddar',
      'Goiabada',
      'Milho',
      'Sem cebola',
    ]) {
      expect(preparo, contains(detalhe));
      expect(entregador, isNot(contains(detalhe)));
    }
    expect(servidor.mensagens.last['total'], '89.00');
    expect(servidor.mensagens.last['somaValorHistorico'], '88.00');
    expect(servidor.mensagens.last['valorentrega'], '4.00');
  });

  test('balcao reenvia um comprovante completo e preparo por destino',
      () async {
    final servidor = imp.ServidorTeste();
    Modular.init(imp.ModuloImpressaoTeste(servidor));
    addTearDown(Modular.destroy);
    final pedido = pedidoTeste(campos: {
      'tipodeentrega': '3',
      'produtos': [
        pizzaDetalhada().toMap(),
        imp.produto(computador: 'BAR').toMap()
      ],
      'valorVenda': '135'
    });
    await ServicoEdicaoPedido(ServicoDeliveryTeste()).reimprimirBalcao(
      servidor,
      pedido,
      configuracao: ModeloConfigBigchef.fromMap(
          {'imprimirpreparocomprovanteconsumacao': 'Não'}),
    );
    expect(servidor.mensagens.where((m) => m['tipoImpressao'] == '1'),
        hasLength(2));
    final comprovante =
        servidor.mensagens.singleWhere((m) => m['tipoImpressao'] == '2');
    expect(comprovante['tipo'], 'Balcão');
    expect(comprovante['produtos'], hasLength(2));
    expect(comprovante['total'], '135.00');
  });

  test('balcao incorpora preparo no comprovante quando configurado', () async {
    final servidor = imp.ServidorTeste();
    Modular.init(imp.ModuloImpressaoTeste(servidor));
    addTearDown(Modular.destroy);
    final pedido = pedidoTeste(campos: {
      'tipodeentrega': '3',
      'produtos': [pizzaDetalhada().toMap()],
      'valorVenda': '85'
    });

    await ServicoEdicaoPedido(ServicoDeliveryTeste()).reimprimirBalcao(
      servidor,
      pedido,
      configuracao: ModeloConfigBigchef.fromMap(
          {'imprimirpreparocomprovanteconsumacao': 'Sim'}),
    );

    expect(servidor.mensagens, hasLength(1));
    expect(servidor.mensagens.single['tipoImpressao'], '2');
    final item = (servidor.mensagens.single['produtos'] as List).single;
    expect(item['valorVenda'], '85.00');
    expect(item['quantidade'], 1);
    expect(jsonEncode(servidor.mensagens.single['produtos']),
        contains('Catupiry Especial'));
  });

  test('balcao mantem preparo avulso quando essa foi a unica opcao escolhida',
      () async {
    final servidor = imp.ServidorTeste();
    Modular.init(imp.ModuloImpressaoTeste(servidor));
    addTearDown(Modular.destroy);
    final pedido = pedidoTeste(campos: {
      'tipodeentrega': '3',
      'produtos': [pizzaDetalhada().toMap()],
    });

    await ServicoEdicaoPedido(ServicoDeliveryTeste()).reimprimirBalcao(
      servidor,
      pedido,
      preparo: true,
      comprovante: false,
      configuracao: ModeloConfigBigchef.fromMap(
          {'imprimirpreparocomprovanteconsumacao': 'Sim'}),
    );

    expect(servidor.mensagens, hasLength(1));
    expect(servidor.mensagens.single['tipoImpressao'], '1');
  });

  testWidgets('detalhes normais do delivery oferecem edicao e opcoes da pizza',
      (tester) async {
    final s = ServicoDeliveryTeste();
    s.atual = pedidoTeste(campos: {
      'produtos': [pizzaDetalhada().toMap()],
      'idVenda': '100'
    });
    s.produtosCardapio = [imp.produto(id: '101')..iditensvenda = '99'];
    await tester.pumpWidget(
        MaterialApp(home: PaginaDetalhesDelivery(servico: s, id: '25')));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Editar pedido'), findsOneWidget);
    expect(find.text('Editar Produto'), findsOneWidget);
    expect(
        find.text(
            '(1/3) Mussarela\n(1/3) Catupiry Especial\n(1/3) Dois Queijos'),
        findsOneWidget);
    await tester.ensureVisible(find.byTooltip('Ver detalhes'));
    await tester.tap(find.byTooltip('Ver detalhes'));
    await tester.pumpAndSettle();
    expect(find.text('(1/3) Catupiry Especial'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Delivery aberto reflete cancelamento de outro terminal',
      (tester) async {
    final servidor = Server();
    Modular.init(imp.ModuloImpressaoTeste(servidor));
    addTearDown(Modular.destroy);
    addTearDown(servidor.dispose);
    final servico = ServicoDeliveryTeste();
    await tester.pumpWidget(MaterialApp(
        home: PaginaDetalhesDelivery(servico: servico, id: '25')));
    await tester.pumpAndSettle();
    expect(find.text('Adicionar produtos'), findsOneWidget);

    servico.atual = pedidoTeste(campos: {'status': 'Cancelado'});
    await servidor.onData({'tipo': 'Comanda'});
    await tester.pump(const Duration(milliseconds: 750));
    expect(find.text('Adicionar produtos'), findsOneWidget);

    await servidor.onData({'tipo': 'Delivery'});
    await tester.pumpAndSettle();
    expect(find.text('Adicionar produtos'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  for (final retirar in [false, true]) {
    testWidgets(
        'detalhes do combo usam a configuração da empresa, retirar $retirar',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      ModeloOpcoesPacotes acompanhamento(String nome, {String? removido}) =>
          ModeloOpcoesPacotes(
            id: 5,
            tipo: 2,
            titulo: 'Acompanhamentos',
            obrigatorio: false,
            dados: [ModeloDadosOpcoesPacotes(id: '1', nome: nome)],
            retirarAcompanhamentos: [
              if (removido != null)
                ModeloDadosOpcoesPacotes(id: '2', nome: removido),
            ],
          );
      final dog = imp.produto(
          id: '31', nome: 'Dog Alcatra', imprimirCodigo: 'Não')
        ..idVinculoCombo = '1'
        ..opcoesPacotesListaFinal = [
          acompanhamento('Pão', removido: 'Tomate'),
          ModeloOpcoesPacotes(
              id: 7,
              tipo: 3,
              titulo: 'Adicionais',
              obrigatorio: false,
              dados: [
                ModeloDadosOpcoesPacotes(id: '4', nome: 'Cheddar', valor: '5')
              ]),
        ];
      final batata =
          imp.produto(id: '32', nome: 'Batata Frita', imprimirCodigo: 'Não')
            ..idVinculoCombo = '2'
            ..opcoesPacotesListaFinal = [acompanhamento('Maionese')];
      final suco = imp.produto(id: '33', nome: 'Suco', imprimirCodigo: 'Não')
        ..idVinculoCombo = '3'
        ..opcoesPacotesListaFinal = [
          ModeloOpcoesPacotes(
            id: 13,
            tipo: 9,
            titulo: 'Opções',
            tituloEtapa: 'Título antigo',
            descricaoEtapa: 'Descrição antiga',
            obrigatorio: true,
            dados: [ModeloDadosOpcoesPacotes(id: '5', nome: 'Com Água')],
          ),
        ];
      final combo = imp.produto(id: '79', nome: 'Combo Econômico')
        ..opcoesPacotesListaFinal = [
          ModeloOpcoesPacotes(
              id: 2,
              titulo: 'Produtos no combo',
              obrigatorio: false,
              dados: [],
              produtos: [dog, batata, suco],
              fluxoCombo: true),
        ];
      final original = jsonEncode(combo.toMap());
      final configuracao = ModeloConfigBigchef.fromMap({
        'tipo_impressao_acompanhamento': retirar ? 'retirar' : 'mostrar',
        'etapas_personalizacao': jsonEncode([
          {
            'id': 13,
            'titulo': 'Selecione o Sabor',
            'descricao': 'Escolha a base do suco.'
          },
        ]),
      });
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(colorSchemeSeed: Colors.deepPurple),
        home: RepaintBoundary(
          key: const ValueKey('captura'),
          child: Scaffold(
            bottomNavigationBar: const RodapeTotalPedidoVenda(total: 123),
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: DetalhesPedidoVenda(
                tipo: TipoCardapio.delivery,
                numero: '3',
                cliente: 'Cliente de teste',
                modalidade: 'Entrega',
                endereco: 'Rua de teste, 169',
                produtos: [combo],
                total: 123,
                recebido: 123,
                configuracao: configuracao,
                editarPedido: () {},
                editarProduto: (_) {},
              ),
            ),
          ),
        ),
      ));
      Future<void> tocar(Finder alvo) async {
        await tester.ensureVisible(alvo);
        await tester.pumpAndSettle();
        await tester.tap(alvo);
        await tester.pumpAndSettle();
      }

      await tocar(find.byTooltip('Ver detalhes'));
      await tocar(find.text('Dog Alcatra'));
      expect(find.text('Retirar - Tomate'),
          retirar ? findsOneWidget : findsNothing);
      expect(find.text('Pão'), retirar ? findsNothing : findsOneWidget);
      expect(find.text('Cheddar'), findsOneWidget);
      if (retirar) {
        await capturarTela(tester, 'detalhes_delivery_combo_retiradas');
      }
      if (!retirar) await tocar(find.text('Batata Frita'));
      expect(find.text('Maionese'), retirar ? findsNothing : findsOneWidget);
      await tocar(find.text('Suco'));
      expect(find.text('Selecione o Sabor'), findsOneWidget);
      expect(find.text('Escolha a base do suco.'), findsOneWidget);
      expect(find.text('Com Água'), findsOneWidget);
      expect(find.text('Título antigo'), findsNothing);
      expect(jsonEncode(combo.toMap()), original);
      expect(tester.takeException(), isNull);
    });
  }

  for (final (largura, altura, escala) in [
    (430.0, 932.0, 1.0),
    (820.0, 1180.0, 1.0),
    (320.0, 568.0, 1.6)
  ]) {
    testWidgets(
        'detalhes recolhidos e expandidos sem sobreposicao $largura/$escala',
        (tester) async {
      tester.view.physicalSize = Size(largura, altura);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Modelowordprodutos? editado;
      final produto = pizzaDetalhada();
      await tester.pumpWidget(MaterialApp(
          theme: ThemeData(colorSchemeSeed: Colors.deepPurple),
          builder: (_, child) => MediaQuery(
              data: MediaQueryData(
                  size: Size(largura, altura),
                  textScaler: TextScaler.linear(escala)),
              child: child!),
          home: RepaintBoundary(
              key: const ValueKey('captura'),
              child: Scaffold(
                  appBar: AppBar(title: const Text('Detalhes do Delivery')),
                  bottomNavigationBar: const RodapeTotalPedidoVenda(total: 89),
                  body: SingleChildScrollView(
                      padding: const EdgeInsets.all(12),
                      child: DetalhesPedidoVenda(
                          tipo: TipoCardapio.delivery,
                          numero: '123',
                          cliente: 'Bruno Masson',
                          telefone: '(44) 99921-3336',
                          modalidade: 'Entrega',
                          endereco:
                              'Rua Luiz Roncalha, 169, Jardim Italia, Santa Fe',
                          produtos: [produto],
                          total: 89,
                          recebido: 88,
                          entrega: 4,
                          editarPedido: () {},
                          editarProduto: (p) => editado = p))))));
      await tester.pumpAndSettle();
      expect(find.text('(1/3) Mussarela').hitTestable(), findsNothing);
      await capturarTela(tester, 'detalhes_pedido_${largura}_fechado');
      await tester.ensureVisible(find.byTooltip('Ver detalhes'));
      await tester.tap(find.byTooltip('Ver detalhes'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Sabores Pizza (3)'));
      await tester.pumpAndSettle();
      expect(find.text('(1/3) Mussarela').hitTestable(), findsOneWidget);
      await capturarTela(tester, 'detalhes_pedido_${largura}_aberto');
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Editar Produto'));
      await tester.tap(find.text('Editar Produto'));
      expect(identical(editado, produto), isTrue);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('editar dados salva sem criar outro pedido ou abrir cardapio',
      (tester) async {
    Map<String, dynamic>? dados;
    bool? retornou;
    final s = ServicoDeliveryTeste();
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => Scaffold(
                body: TextButton(
                    onPressed: () async {
                      retornou = await Navigator.push<bool>(
                          context,
                          MaterialPageRoute(
                              builder: (_) => PaginaNovoDelivery(
                                  servico: s,
                                  editarPedido: pedidoTeste(campos: {
                                    'tipodeentrega': '3',
                                    'idCliente': '0'
                                  }),
                                  permitirEntrega: false,
                                  aoSalvarEdicao: (valor) async {
                                    dados = valor;
                                  })));
                    },
                    child: const Text('Abrir edição'))))));
    await tester.tap(find.text('Abrir edição'));
    await tester.pumpAndSettle();
    expect(find.text('Entrega'), findsNothing);
    await tester.enterText(find.byType(TextField).last, 'Retirar sem talheres');
    await tester.tap(find.text('Salvar alterações'));
    await tester.pumpAndSettle();
    expect(dados!['observacao'], 'Retirar sem talheres');
    expect(dados!['tipoentrega'], '3');
    expect(dados!['taxa'], '0.00');
    expect(s.gravacoes, isEmpty);
    expect(retornou, isTrue);
    expect(find.text('Abrir edição'), findsOneWidget);
  });
}
