import 'package:app/src/essencial/provedores/usuario/usuario_provedor.dart';
import 'package:app/src/essencial/tema/theme.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_opcoes_pacotes.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_produto.dart';
import 'package:app/src/modulos/cardapio/provedores/provedor_cardapio.dart';
import 'package:app/src/modulos/produto/paginas/widgets/card_kit.dart';
import 'package:app/src/modulos/produto/paginas/widgets/composicao_produto.dart';
import 'package:app/src/modulos/produto/provedores/provedor_produto.dart';
import 'package:app/src/modulos/produto/uteis/composicao_venda.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../suporte/captura_tela.dart';
import 'montagem_pizza_test.dart' show CategoriasTeste;

void main() {
  setUpAll(carregarFontesDeTeste);

  Future<void> montarCombo(
    WidgetTester tester,
    ModeloOpcoesPacotes catalogo, {
    required VoidCallback aoConcluir,
    double escala = 1,
  }) async {
    final usuario = UsuarioProvedor();
    final cardapio = ProvedorCardapio(CategoriasTeste(), usuario);
    final provedor = ProvedorProduto(cardapio, usuario);
    final observacao = TextEditingController();
    addTearDown(() {
      observacao.dispose();
      provedor.dispose();
      cardapio.dispose();
      usuario.dispose();
    });
    final selecao = ModeloOpcoesPacotes.fromMap(catalogo.toMap());
    ComposicaoVenda.iniciar(selecao, null);
    provedor.opcoesPacotesListaFinal = [selecao];
    provedor.calcularValorVenda(false, '0');

    await tester.pumpWidget(RepaintBoundary(
      key: const ValueKey('captura'),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: escala == 1 ? lightTheme : darkTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(escala)),
          child: child!,
        ),
        home: ComposicaoProduto(
          produto: Modelowordprodutos.fromMap({'nome': 'Combo Econômico'}),
          catalogo: catalogo,
          provedor: provedor,
          observacao: observacao,
          baseHostImagens: 'http://cozinha',
          aoConcluir: aoConcluir,
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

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

    final botoesDetalhes = find.byTooltip('Ver detalhes');
    expect(botoesDetalhes, findsNWidgets(2));
    expect(find.textContaining('1,5× Roleta Grande'), findsOneWidget);
    expect(tester.getTopLeft(find.byType(CardKit).first).dy,
        lessThan(tester.getTopLeft(find.byType(CardKit).last).dy));
    expect(find.text('Porção com 50 salgados'), findsNothing);

    await tester.tap(botoesDetalhes.first);
    await tester.pumpAndSettle();
    expect(find.text('Porção com 50 salgados'), findsOneWidget);
    expect(find.text('Coxinha'), findsOneWidget);
    expect(find.byTooltip('Ocultar detalhes'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mantém a foto do item na personalização e resume as escolhas',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(368, 800);
    addTearDown(tester.view.reset);

    // Simula a miniatura já disponível no aparelho, sem consultar a rede.
    const url =
        'http://cozinha/sistema/apis_restaurantes/imagens/produtos/dog.jpg';
    final imagem = (await tester.runAsync(
        () => createTestImage(width: 140, height: 90, cache: false)))!;
    final foto = ResizeImage.resizeIfNeeded(
        114, null, const CachedNetworkImageProvider(url));
    final chave = await foto.obtainKey(ImageConfiguration.empty);
    final cache = PaintingBinding.instance.imageCache;
    cache.putIfAbsent(
        chave,
        () => OneFrameImageStreamCompleter(
            Future.value(ImageInfo(image: imagem))));
    addTearDown(() => cache.evict(chave));

    final catalogo = ModeloOpcoesPacotes.fromMap({
      'id': 2,
      'fluxoCombo': true,
      'produtos': [
        {
          'id': '1',
          'nome': 'Dog Burguer Bacon',
          'foto': 'produtos/dog.jpg',
          'valorVenda': '32',
          'opcoesPacotes': [
            {
              'id': 5,
              'tipo': 2,
              'titulo': 'Selecione os Acompanhamentos',
              'dados': [
                {'id': '1', 'nome': 'Alface', 'estaSelecionado': true},
                {'id': '2', 'nome': 'Tomate', 'estaSelecionado': true},
              ],
            },
          ],
        },
        {
          'id': '2',
          'nome': 'Batata Frita',
          'foto': 'produtos/sem-foto.png?v=2',
          'valorVenda': '15',
          'opcoesPacotes': [
            {
              'id': 4,
              'titulo': 'Selecione um Tamanho',
              'fixoNoCombo': true,
              'dadosFixosCombo': [
                {'id': '1', 'nome': '200 g'},
              ],
            },
            {
              'id': 5,
              'tipo': 2,
              'titulo': 'Molhos',
              'dados': [
                {'id': '3', 'nome': 'Ketchup'},
              ],
            },
          ],
        },
        {'id': '3', 'nome': 'Refrigerante', 'valorVenda': '8'},
      ],
    });
    await montarCombo(tester, catalogo, aoConcluir: () {});
    void conferirFoto() {
      final miniatura = find.byType(CachedNetworkImage);
      expect(tester.widget<CachedNetworkImage>(miniatura).imageUrl, url);
      final pixels =
          find.descendant(of: miniatura, matching: find.byType(RawImage));
      expect(tester.widget<RawImage>(pixels).image, isNotNull);
    }

    conferirFoto();
    expect(find.byIcon(Icons.restaurant_outlined), findsNWidgets(2));
    expect(find.text('Detalhes'), findsNWidgets(2));
    expect(find.text('200 g'), findsOneWidget);
    await tester.tap(find.text('Detalhes').last);
    await tester.pumpAndSettle();
    expect(find.text('Tamanho'), findsOneWidget);
    expect(find.text('200 g'), findsOneWidget);
    expect(find.text('Selecione um Tamanho'), findsNothing);

    await tester.tap(find.text('Personalizar').first);
    await tester.pumpAndSettle();
    expect(find.text('Item 1 de 3'), findsOneWidget);
    conferirFoto();
    await tester.tap(find.text('Tomate'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salvar escolhas'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Detalhes').first);
    await tester.pumpAndSettle();
    expect(find.text('Acompanhamentos'), findsOneWidget);
    expect(find.text('Alface'), findsOneWidget);
    expect(find.text('Tomate'), findsNothing);
    expect(find.textContaining('55,00'), findsOneWidget);

    await tester.ensureVisible(find.text('Personalizar').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Personalizar').last);
    await tester.pumpAndSettle();
    expect(find.text('Item 2 de 3'), findsOneWidget);
    expect(find.text('Batata Frita'), findsOneWidget);
    expect(find.byIcon(Icons.restaurant_outlined), findsOneWidget);
    expect(find.byType(CachedNetworkImage), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final (largura, escala) in [(393.0, 1.0), (320.0, 2.0)]) {
    testWidgets(
        'acompanhamentos e ações são legíveis em ${largura}px, ${escala}x',
        (tester) async {
      await tester.binding.setSurfaceSize(Size(largura, 852));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var conclusoes = 0;
      final nomes = [
        'Pão',
        'Salsicha',
        'Tomate',
        'Alface',
        'Alcatra',
        'Presunto',
        'Mussarela',
        'Batata Palha',
      ];
      final catalogo = ModeloOpcoesPacotes.fromMap({
        'id': 2,
        'titulo': 'Produtos',
        'fluxoCombo': true,
        'produtos': [
          for (final (id, nome, valor, titulo, fixos) in [
            (1, 'Dog Alcatra', '40', 'Acompanhamentos', nomes),
            (2, 'Batata Frita', '5', 'Tamanho', ['Média']),
            (3, 'Suco', '5', 'Tamanho', ['400 ML']),
          ])
            {
              'id': '$id',
              'nome': nome,
              'quantidade': 1,
              'valorVenda': valor,
              'opcoesPacotes': [
                {
                  'id': id == 1 ? 5 : 4,
                  'titulo': titulo,
                  'fixoNoCombo': true,
                  'dadosFixosCombo': [
                    for (final (indice, item) in fixos.indexed)
                      {'id': '$indice', 'nome': item, 'valor': '0'},
                  ],
                },
                {
                  'id': id == 3 ? 11 : (id == 2 ? 5 : 7),
                  'tipo': id == 3 ? 1 : 2,
                  'titulo': id == 3
                      ? 'Sabor do suco'
                      : (id == 2 ? 'Guarnições' : 'Adicionais'),
                  'obrigatorio': id == 3,
                  'dados': [
                    {
                      'id': 'opcao',
                      'nome': id == 3 ? 'Uva' : 'Queijo',
                      'valor': '0'
                    },
                  ],
                },
                if (id == 3)
                  {
                    'id': 13,
                    'tipo': 9,
                    'titulo': 'Como preparar?',
                    'obrigatorio': true,
                    'limiteSelecao': 1,
                    'dados': [
                      {
                        'id': 'agua',
                        'nome': 'Com água',
                        'estaSelecionado': true
                      },
                      {'id': 'leite', 'nome': 'Com leite'},
                    ],
                  },
              ],
            },
        ],
      });
      await montarCombo(tester, catalogo,
          escala: escala, aoConcluir: () => conclusoes++);
      final dog = find.byType(CardKit).first;
      Finder noDog(String nome) =>
          find.descendant(of: dog, matching: find.text(nome));
      for (final nome in nomes) {
        expect(noDog(nome), findsOneWidget);
      }
      expect(tester.getTopLeft(noDog(nomes.last)).dy,
          greaterThan(tester.getTopLeft(noDog(nomes.first)).dy));
      expect(find.byType(OutlinedButton), findsNothing);
      await capturarTela(tester, 'combo_${largura.toInt()}_${escala.toInt()}x');

      final detalhes =
          find.descendant(of: dog, matching: find.byTooltip('Ver detalhes'));
      await tester.tap(detalhes);
      await tester.pumpAndSettle();
      expect(noDog('Acompanhamentos'), findsOneWidget);
      expect(noDog(nomes.first), findsOneWidget);
      expect(find.byTooltip('Ocultar detalhes'), findsOneWidget);
      await capturarTela(tester, 'combo_detalhes_${largura.toInt()}');
      await tester.ensureVisible(noDog('Personalizar'));
      await tester.pumpAndSettle();
      await tester.tap(noDog('Personalizar'));
      await tester.pumpAndSettle();
      expect(find.text('Adicionais'), findsOneWidget);

      Future<void> avancar() async {
        await tester.tap(find.text('Avançar'));
        await tester.pumpAndSettle();
      }

      Future<void> voltar() async {
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
      }

      void conferirEtapa(
          String progresso, String produto, String titulo, String informacao) {
        final nome = find.text(produto);
        final etapa = find.text(titulo);
        expect(find.text(progresso), findsOneWidget);
        expect(nome, findsOneWidget);
        expect(etapa, findsOneWidget);
        expect(find.text(informacao), findsOneWidget);
        expect(
            tester.getTopLeft(nome).dy, lessThan(tester.getTopLeft(etapa).dy));
        expect(tester.widget<Text>(nome).style!.fontSize!,
            greaterThan(tester.widget<Text>(etapa).style!.fontSize!));
      }

      await voltar();
      await avancar();
      conferirEtapa('Item 1 de 3', 'Dog Alcatra', 'Adicionais',
          'Etapa 1 de 1 · Opcional');
      await capturarTela(tester, 'combo_adicionais_${largura.toInt()}');
      await avancar();
      conferirEtapa('Item 2 de 3', 'Batata Frita', 'Guarnições',
          'Acompanhamentos · Etapa 1 de 1 · Opcional');
      await voltar();
      expect(find.text('Dog Alcatra'), findsOneWidget);
      await avancar();
      await avancar();
      conferirEtapa(
          'Item 3 de 3', 'Suco', 'Sabor do suco', 'Etapa 1 de 2 · Obrigatória');
      await tester.ensureVisible(find.text('Uva'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Uva'));
      await tester.pumpAndSettle();
      await avancar();
      conferirEtapa('Item 3 de 3', 'Suco', 'Como preparar?',
          'Opções · Etapa 2 de 2 · Obrigatória');
      await avancar();
      expect(find.text('Produtos no combo'), findsOneWidget);
      expect(noDog('Conferido'), findsOneWidget);
      expect(find.text('Escolha obrigatória'), findsNothing);
      expect(conclusoes, 0);
      await tester.tap(find.text('Concluir'));
      await tester.pumpAndSettle();
      expect(conclusoes, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
