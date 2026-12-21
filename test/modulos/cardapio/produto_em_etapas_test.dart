import 'package:app/src/essencial/provedores/usuario/usuario_modelo.dart';
import 'package:app/src/essencial/provedores/usuario/usuario_provedor.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_dados_opcoes_pacotes.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_opcoes_pacotes.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_produto.dart';
import 'package:app/src/modulos/cardapio/paginas/widgets/card_pedido_kit.dart';
import 'package:app/src/modulos/cardapio/provedores/provedor_cardapio.dart';
import 'package:app/src/modulos/produto/paginas/pagina_produto.dart';
import 'package:app/src/essencial/widgets/descricao_etapa.dart';
import 'package:app/src/modulos/produto/provedores/provedor_produto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../suporte/captura_tela.dart';
import 'montagem_pizza_test.dart' as fixture;

class ProdutosEtapasTeste extends fixture.ProdutosTeste {
  final acai = fixture.sabor('acai', 'Acai', '32')
    ..nome = 'Açaí no Copo'
    ..habilTipo = 'Pacote'
    ..tamanhosPizza = []
    ..valorVenda = '32'
    ..opcoesPacotes = [
      ModeloOpcoesPacotes(
        id: 7,
        tipo: 3,
        titulo: 'Selecione os Adicionais',
        obrigatorio: false,
        dados: [
          ModeloDadosOpcoesPacotes(id: 'creme', nome: 'Creme', valor: '6'),
          ModeloDadosOpcoesPacotes(id: 'banana', nome: 'Banana', valor: '3'),
        ],
      ),
      ModeloOpcoesPacotes(
        id: 5,
        tipo: 2,
        titulo: 'Selecione os Acompanhamentos',
        obrigatorio: false,
        dados: [
          ModeloDadosOpcoesPacotes(
              id: 'leite', nome: 'Leite Condensado', valor: '0'),
          ModeloDadosOpcoesPacotes(id: 'po', nome: 'Leite em Pó', valor: '0'),
        ],
      ),
      ModeloOpcoesPacotes(
        id: 4,
        tipo: 1,
        titulo: 'Selecione um Tamanho',
        obrigatorio: true,
        dados: [
          ModeloDadosOpcoesPacotes(id: '500', nome: 'Copo 500ml', valor: '32'),
          ModeloDadosOpcoesPacotes(id: '700', nome: 'Copo 700ml', valor: '45'),
        ],
      ),
    ];

  @override
  Future<Modelowordprodutos?> listarPorId(String id, String tamanho,
      {bool modeloRecorrente = false}) async {
    consultasPorId.add((id, tamanho));
    return Modelowordprodutos.fromMap(acai.toMap());
  }
}

void main() {
  setUpAll(carregarFontesDeTeste);
  late UsuarioProvedor usuario;
  late ProvedorCardapio cardapio;
  late ProdutosEtapasTeste produtos;
  final salvos = <Modelowordprodutos>[];

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    usuario = UsuarioProvedor()
      ..setUsuario(UsuarioModelo(
          empresa: '32', configuracoes: fixture.ConfiguracoesTeste('media')));
    cardapio = ProvedorCardapio(fixture.CategoriasTeste(), usuario);
    produtos = ProdutosEtapasTeste();
    salvos.clear();
    Modular.init(fixture.ModuloTeste(cardapio, usuario, produtos));
  });

  tearDown(() {
    Modular.destroy();
    cardapio.dispose();
    usuario.dispose();
  });

  Future<void> abrir(WidgetTester tester,
      {Size tamanho = const Size(430, 932), double escala = 1}) async {
    tester.view.physicalSize = tamanho;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(RepaintBoundary(
      key: const ValueKey('captura'),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
          fontFamily: 'Roboto',
        ),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(escala)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => PaginaProduto(
                    produto: produtos.acai,
                    inserirEmItensRecorrentes: salvos.add,
                  ),
                ),
              ),
              child: const Text('Abrir produto'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Abrir produto'));
    await tester.pumpAndSettle();
  }

  Future<void> tocar(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> avancar(WidgetTester tester) =>
      tocar(tester, find.byKey(const Key('avancar_etapa_produto')));

  testWidgets('mostra a regra de um sabor e avança ao selecionar', (tester) async {
    produtos.acai.opcoesPacotes = [
      ModeloOpcoesPacotes(
        id: 11,
        tipo: 1,
        titulo: 'Sabores do milkshake',
        obrigatorio: true,
        dados: [ModeloDadosOpcoesPacotes(id: 'morango', nome: 'Morango', valor: '0')],
      ),
      produtos.acai.opcoesPacotes!.first,
    ];
    await abrir(tester, tamanho: const Size(320, 620), escala: 1.3);
    expect(find.text('Escolha 1 sabor'), findsOneWidget);
    expect(find.text('Creme'), findsNothing);
    await tocar(tester, find.text('Morango'));
    expect(find.text('Creme'), findsOneWidget);
  });

  testWidgets('escolhe de dois a três sabores e grava as escolhas', (tester) async {
    produtos.acai.opcoesPacotes = [
      ModeloOpcoesPacotes(
        id: 11,
        tipo: 2,
        titulo: 'Selecione os Sabores',
        obrigatorio: true,
        minimoSelecao: 2,
        limiteSelecao: 3,
        dados: [
          for (final sabor in ['Abacaxi', 'Morango', 'Uva', 'Chocolate'])
            ModeloDadosOpcoesPacotes(id: sabor, nome: sabor, valor: '0'),
        ],
      ),
      produtos.acai.opcoesPacotes!.first,
    ];
    await abrir(tester);
    final provedor = Modular.get<ProvedorProduto>();
    Iterable<String> escolhidos() => provedor.retornarDadosPorID([11], false, '0').map((sabor) => sabor.nome);

    expect(find.text('Escolha de 2 a 3 sabores'), findsOneWidget);
    expect(find.byType(Checkbox), findsNWidgets(4));
    await tocar(tester, find.text('Abacaxi'));
    await avancar(tester);
    expect(find.text('Creme'), findsNothing);
    expect(escolhidos(), ['Abacaxi']);

    await tocar(tester, find.text('Morango'));
    await tocar(tester, find.text('Uva'));
    await tocar(tester, find.text('Chocolate'));
    expect(escolhidos(), ['Abacaxi', 'Morango', 'Uva']);
    await tocar(tester, find.text('Uva'));
    await avancar(tester);
    expect(find.text('Creme'), findsOneWidget);
    await tocar(tester, find.byKey(const Key('adicionar_produto_carrinho')));
    expect(salvos.single.opcoesPacotesListaFinal!
        .firstWhere((grupo) => grupo.id == 11).dados!.map((sabor) => sabor.nome), ['Abacaxi', 'Morango']);
  });

  for (final tipo in ['combo', 'kit']) {
    testWidgets('$tipo abre composição e salva as regras por componente', (tester) async {
      final kit = tipo == 'kit';
      final produto = produtos.acai;
      produto.habilValorKit = kit ? 'Sim' : 'Não';
      produto.opcoesPacotes = [ModeloOpcoesPacotes.fromMap({
        'id': 2, 'tipo': 5, 'titulo': 'Produtos',
        'fluxoCombo': !kit, 'fluxoKit': kit,
        'produtos': [
          {
            'id': '15', 'idVinculoCombo': '31', 'hashVinculoCombo': 'batata',
            'nome': 'Batata Frita', 'quantidade': 1, 'valorVenda': '10',
            'descricao': 'Porção de batata da casa',
            'opcoesPacotes': [{
              'id': 4, 'tipo': 1, 'titulo': 'Tamanho', 'obrigatorio': true,
              'fixoNoCombo': true, 'dadosFixosCombo': [{'id': '200', 'nome': '200 g', 'valor': '20'}],
            }],
          },
          {
            'id': '16', 'idVinculoCombo': '32', 'hashVinculoCombo': 'suco',
            'nome': 'Suco', 'quantidade': 1, 'valorVenda': '5',
            'opcoesPacotes': [
              {
                'id': 4, 'tipo': 1, 'titulo': 'Tamanho', 'obrigatorio': true,
                'fixoNoCombo': true, 'dadosFixosCombo': [{'id': '400', 'nome': '400 ml', 'valor': '27'}],
              },
              {'id': 11, 'tipo': 1, 'titulo': 'Sabores', 'tituloEtapa': 'Sabor do suco', 'obrigatorio': true, 'dados': [{'id': 'uva', 'nome': 'Uva', 'valor': '0'}]},
              {'id': 13, 'tipo': 9, 'titulo': 'Opções', 'tituloEtapa': 'Como preparar?', 'obrigatorio': true, 'limiteSelecao': 1,
                'dados': [{'id': 'agua', 'nome': 'Com água', 'valor': '0'}, {'id': 'leite', 'nome': 'Com leite', 'valor': '3'}]},
            ],
          },
        ],
      })];
      await abrir(tester, tamanho: const Size(320, 720), escala: 1.25);
      final provedor = Modular.get<ProvedorProduto>();
      final inicial = kit ? double.parse(produto.valorVenda) : 15.0;
      expect(provedor.valorVenda, inicial);
      expect(find.text('Produtos no $tipo'), findsOneWidget);
      expect(find.text('Sabor do suco'), findsNothing);
      await tocar(tester, find.byTooltip('Ver detalhes').first);
      expect(find.text('Porção de batata da casa'), findsOneWidget);
      expect(find.text('Personalizar'), findsOneWidget);
      if (kit) {
        await tocar(tester, find.text('Avançar'));
      } else {
        await tocar(tester, find.text('Personalizar'));
      }
      expect(find.text('Sabor do suco'), findsOneWidget);
      expect(find.text('Definido no $tipo'), findsOneWidget);
      expect(find.text('400 ml'), findsOneWidget);
      await tocar(tester, find.text('Avançar'));
      expect(find.text('Confira a seleção em “Sabor do suco”.'), findsOneWidget);
      ScaffoldMessenger.of(tester.element(find.text('Sabor do suco')))
          .removeCurrentSnackBar();
      await tester.pumpAndSettle();
      await tocar(tester, find.text('Uva'));
      expect(find.text('Como preparar?'), findsOneWidget);
      await tocar(tester, find.text('Com leite'));
      expect(provedor.valorVenda, inicial + 3);
      await tocar(tester, find.text(kit ? 'Avançar' : 'Salvar escolhas'));
      expect(find.text('Produtos no $tipo'), findsOneWidget);
      await tocar(tester, find.text(kit ? 'Adicionar ao carrinho' : 'Concluir'));
      expect(salvos, hasLength(1));
      final filhos = salvos.single.opcoesPacotesListaFinal!.single.produtos!;
      expect(filhos.map((item) => item.hashVinculoCombo), ['batata', 'suco']);
      expect(filhos.last.opcoesPacotesListaFinal!.expand((grupo) => grupo.dados!), hasLength(3));
      expect(filhos.last.opcoesPacotesListaFinal!.first.dados!.single.valor, '0.00');
      expect(filhos.last.opcoesPacotesListaFinal!.last.dados!.single.nome, 'Com leite');
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CardPedidoKit(item: filhos.last, somarValores: false),
          ),
        ),
      ));
      await tocar(tester, find.textContaining('Suco'));
      expect(find.text('Como preparar?'), findsOneWidget);
      expect(find.textContaining('Com leite'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
      'Opções entram entre acompanhamentos e adicionais, com troca única e preço',
      (tester) async {
    produtos.acai.opcoesPacotes!.add(ModeloOpcoesPacotes(
        id: 13,
        tipo: 9,
        titulo: 'Opções',
        obrigatorio: true,
        limiteSelecao: 1,
        dados: [
          ModeloDadosOpcoesPacotes(
              id: 'agua',
              nome: 'Com Água',
              valor: '2',
              quantidade: 1,
              estaSelecionado: true),
          ModeloDadosOpcoesPacotes(
              id: 'leiteOpcao', nome: 'Com Leite', valor: '4', quantidade: 1),
        ]));
    await abrir(tester);
    await tocar(tester, find.text('Copo 500ml'));
    await avancar(tester);
    expect(find.text('Leite Condensado'), findsOneWidget);
    expect(find.text('Com Água'), findsNothing);
    await avancar(tester);
    expect(find.text('Com Água'), findsOneWidget);
    expect(find.byType(Radio<bool>), findsNWidgets(2));
    final provedor = Modular.get<ProvedorProduto>();
    expect(provedor.retornarDadosPorID([13], false, '0').single.id, 'agua');
    await tocar(tester, find.text('Com Leite'));
    expect(provedor.retornarDadosPorID([13], false, '0').map((d) => d.id),
        ['leiteOpcao']);
    expect(provedor.valorVenda, 36);
    await avancar(tester);
    expect(find.text('Creme'), findsOneWidget);
    await tocar(tester, find.byKey(const Key('adicionar_produto_carrinho')));
    expect(
        salvos.single.opcoesPacotesListaFinal!
            .firstWhere((g) => g.id == 13)
            .dados!
            .single
            .id,
        'leiteOpcao');
    expect(salvos.single.valorVenda, '36.00');
    expect(tester.takeException(), isNull);
  });

  testWidgets('usa a ordem e os títulos da empresa sem perder escolhas', (tester) async {
    const textoDescricao = 'Todos os ingredientes já estão selecionados e fazem parte do seu pedido.  Desmarque os que você quer retirar. Seu pedido será preparado sem eles.';
    produtos.acai.opcoesPacotes = [
      for (final grupo in produtos.acai.opcoesPacotes!)
        ModeloOpcoesPacotes.fromMap({
          ...grupo.toMap(),
          if (grupo.id == 7) ...{'ordemEtapa': 0, 'tituloEtapa': 'Coberturas', 'descricaoEtapa': '   '},
          if (grupo.id == 5) ...{
            'ordemEtapa': 2,
            'tituloEtapa': 'Complementos da casa',
            'descricaoEtapa': '  $textoDescricao  ',
          },
        }),
      ModeloOpcoesPacotes.fromMap({
        'id': 13,
        'tipo': 9,
        'titulo': 'Opções',
        'ordemEtapa': 1,
        'tituloEtapa': 'Selecione um sabor',
        'obrigatorio': true,
        'limiteSelecao': 1,
        'dados': [{'id': 'chocolate', 'nome': 'Chocolate', 'valor': '0'}],
      }),
    ];
    await abrir(tester, tamanho: const Size(360, 720), escala: 1.4);
    await tocar(tester, find.text('Copo 500ml'));
    await avancar(tester);
    expect(find.text('Coberturas'), findsWidgets);
    final descricao = find.widgetWithText(DescricaoEtapa, textoDescricao);
    expect(descricao, findsNothing);
    expect(find.byType(DescricaoEtapa), findsNothing);
    expect(find.text('Creme'), findsOneWidget);
    await tocar(tester, find.byTooltip('Aumentar Creme'));
    await avancar(tester);
    expect(find.text('Selecione um sabor'), findsWidgets);
    await tocar(tester, find.text('Chocolate'));
    await avancar(tester);
    expect(find.text('Complementos da casa'), findsWidgets);
    expect(descricao, findsOneWidget);
    expect(tester.getBottomLeft(descricao).dy, lessThan(tester.getTopLeft(find.text('Leite Condensado')).dy));
    expect(find.text('Leite Condensado'), findsOneWidget);
    final provedor = Modular.get<ProvedorProduto>();
    expect(provedor.retornarDadosPorID([7], false, '0').single.id, 'creme');
    expect(provedor.retornarDadosPorID([13], false, '0').single.id, 'chocolate');
    expect(provedor.valorVenda, 38);
    expect(produtos.consultasPorId, hasLength(1));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('adicionais e retiradas podem vir antes do cardápio e do tamanho', (tester) async {
    final adicionais = produtos.acai.opcoesPacotes!.firstWhere((grupo) => grupo.id == 7);
    final tamanho = produtos.acai.opcoesPacotes!.firstWhere((grupo) => grupo.id == 4);
    produtos.acai
      ..idCategoriaCardapio = '4'
      ..opcoesPacotes = [
        ModeloOpcoesPacotes.fromMap({...tamanho.toMap(), 'ordemEtapa': 7, 'tituloEtapa': 'Escolha sua porção'}),
        ModeloOpcoesPacotes(
          id: 12, tipo: 8, titulo: 'Cardápio', tituloEtapa: 'Monte seu prato', ordemEtapa: 4,
          obrigatorio: false,
          dados: [ModeloDadosOpcoesPacotes(id: 'arroz', nome: 'Arroz', valor: '0', idCategoriaCardapio: '4')],
        ),
        ModeloOpcoesPacotes(
          id: 8, tipo: 4, titulo: 'Itens para retirar', tituloEtapa: 'Retire o que preferir', ordemEtapa: 2,
          obrigatorio: false, dados: [ModeloDadosOpcoesPacotes(id: 'cebola', nome: 'Cebola', valor: '0')],
        ),
        ModeloOpcoesPacotes.fromMap({...adicionais.toMap(), 'ordemEtapa': 1, 'tituloEtapa': 'Extras da casa'}),
      ];
    await abrir(tester);
    expect(find.text('Extras da casa'), findsWidgets);
    await tocar(tester, find.byTooltip('Aumentar Creme'));
    await avancar(tester);
    expect(find.text('Retire o que preferir'), findsWidgets);
    await tocar(tester, find.text('Cebola'));
    await avancar(tester);
    expect(find.text('Monte seu prato'), findsOneWidget);
    await tocar(tester, find.text('Confirmar'));
    expect(find.text('Escolha sua porção'), findsWidgets);
    await tocar(tester, find.text('Copo 700ml'));
    await tocar(tester, find.byKey(const Key('adicionar_produto_carrinho')));
    expect(salvos.single.valorVenda, '51.00');
    expect(salvos.single.opcoesPacotesListaFinal!.firstWhere((grupo) => grupo.id == 8).dados!.single.id, 'cebola');
    expect(salvos.single.opcoesPacotesListaFinal!.firstWhere((grupo) => grupo.id == 12).dados!.single.id, 'arroz');
    expect(tester.takeException(), isNull);
  });

  testWidgets('separa etapas, conserva escolhas ao voltar e salva uma vez',
      (tester) async {
    await abrir(tester);
    final provedor = Modular.get<ProvedorProduto>();
    expect(find.text('1 de 3'), findsOneWidget);
    expect(find.text('Copo 500ml'), findsOneWidget);
    expect(find.text('Leite Condensado'), findsNothing);
    expect(find.text('Creme'), findsNothing);
    expect(find.byKey(const Key('adicionar_produto_carrinho')), findsNothing);

    await tocar(tester, find.text('Copo 500ml'));
    await tocar(tester, find.byTooltip('Aumentar quantidade do produto'));
    await avancar(tester);
    expect(find.text('2 de 3'), findsOneWidget);
    expect(find.text('Copo 500ml'), findsNothing);
    expect(find.text('Leite Condensado'), findsOneWidget);
    expect(find.text('Creme'), findsNothing);
    await tocar(tester, find.text('Leite em Pó'));
    await avancar(tester);

    expect(find.text('3 de 3'), findsOneWidget);
    expect(find.text('Leite Condensado'), findsNothing);
    await tocar(tester, find.byTooltip('Aumentar Creme'));
    await tocar(tester, find.byTooltip('Aumentar Creme'));
    await tocar(tester, find.byTooltip('Aumentar Banana'));
    expect(provedor.valorVenda, 47);
    expect(provedor.quantidade, 2);

    await tocar(tester, find.byType(BackButton));
    expect(find.text('2 de 3'), findsOneWidget);
    expect(provedor.retornarDadosPorID([5], false, '0').single.id, 'po');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('1 de 3'), findsOneWidget);
    await tocar(tester, find.text('Copo 700ml'));
    expect(provedor.valorVenda, 60);
    await avancar(tester);
    await avancar(tester);
    expect(provedor.retornarDadosPorID([7], false, '0').first.quantidade, 2);
    final obs = find.byKey(const Key('observacao_adicionais_produto'));
    await tester.ensureVisible(obs);
    await tester.enterText(obs, 'Pouco leite');
    await tester.pumpAndSettle();
    await tocar(tester, find.byKey(const Key('adicionar_produto_carrinho')));

    expect(salvos, hasLength(1));
    expect(salvos.single.valorVenda, '60.00');
    expect(salvos.single.quantidade, 2);
    expect(salvos.single.observacao, 'Pouco leite');
    expect(
        salvos.single.opcoesPacotesListaFinal!
            .firstWhere((grupo) => grupo.id == 4)
            .dados!
            .single
            .id,
        '700');
    expect(produtos.consultasPorId, hasLength(1));
    expect(find.text('Abrir produto'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('valida tamanho e impede que toques rapidos pulem etapas',
      (tester) async {
    await abrir(tester);
    await avancar(tester);
    expect(
        find.text('Selecione um tamanho antes de continuar.'), findsOneWidget);
    expect(find.text('1 de 3'), findsOneWidget);
    await tocar(tester, find.text('Copo 500ml'));
    final botao = find.byKey(const Key('avancar_etapa_produto'));
    await tester.tap(botao);
    await tester.pump(const Duration(milliseconds: 30));
    await tester.tap(botao);
    await tester.pumpAndSettle();
    expect(find.text('2 de 3'), findsOneWidget);
    expect(salvos, isEmpty);
    expect(produtos.consultasPorId, hasLength(1));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'pula acompanhamentos inexistentes e limpa busca sem perder escolhas',
      (tester) async {
    produtos.acai.opcoesPacotes!.removeWhere((grupo) => grupo.id == 5);
    await abrir(tester);
    expect(find.text('1 de 2'), findsOneWidget);
    await tocar(tester, find.text('Copo 500ml'));
    await avancar(tester);
    expect(find.text('2 de 2'), findsOneWidget);
    final busca = find.byKey(const ValueKey('pesquisa_opcoes_produto'));
    await tester.ensureVisible(busca);
    await tester.enterText(busca, 'Banana');
    await tester.pumpAndSettle();
    expect(find.text('Creme'), findsNothing);
    await tocar(tester, find.byTooltip('Aumentar Banana'));
    await tocar(tester, find.byType(BackButton));
    await avancar(tester);
    expect(tester.widget<TextField>(busca).controller!.text, isEmpty);
    expect(find.text('Creme'), findsOneWidget);
    expect(Modular.get<ProvedorProduto>().valorVenda, 35);
    expect(produtos.consultasPorId, hasLength(1));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  for (final (largura, escala) in [(320.0, 2.0), (430.0, 1.0), (800.0, 1.3)]) {
    testWidgets('etapas cabem em $largura com escala $escala', (tester) async {
      await abrir(tester, tamanho: Size(largura, 932), escala: escala);
      await capturarTela(tester, 'produto_etapas_tamanho_$largura');
      await tocar(tester, find.text('Copo 500ml'));
      await avancar(tester);
      await capturarTela(tester, 'produto_etapas_acompanhamentos_$largura');
      await avancar(tester);
      await capturarTela(tester, 'produto_etapas_adicionais_$largura');
      expect(find.byKey(const Key('adicionar_produto_carrinho')).hitTestable(),
          findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
