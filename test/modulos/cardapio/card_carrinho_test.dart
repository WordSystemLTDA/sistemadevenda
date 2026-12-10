import 'package:app/src/essencial/api/dio_cliente.dart';
import 'package:app/src/essencial/provedores/usuario/usuario_provedor.dart';
import 'package:app/src/essencial/provedores/usuario/usuario_modelo.dart';
import 'package:app/src/essencial/servicos/modelos/modelo_config_bigchef.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_dados_opcoes_pacotes.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_opcoes_pacotes.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_produto.dart';
import 'package:app/src/modulos/cardapio/modelos/montagem_ingrediente_cardapio.dart';
import 'package:app/src/modulos/cardapio/modelos/observacao_produto.dart';
import 'package:app/src/modulos/cardapio/paginas/widgets/card_carrinho.dart';
import 'package:app/src/modulos/cardapio/paginas/widgets/card_produto_acompanhar.dart';
import 'package:app/src/modulos/cardapio/paginas/pagina_cardapio.dart';
import 'package:app/src/modulos/cardapio/provedores/provedor_carrinho.dart';
import 'package:app/src/modulos/cardapio/servicos/servicos_itens_comanda.dart';
import 'package:brasil_fields/brasil_fields.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class DioClienteTeste extends Fake implements DioCliente {}

class ModuloCarrinhoTeste extends Module {
  final ProvedorCarrinho carrinho;
  final UsuarioProvedor? usuario;

  ModuloCarrinhoTeste(this.carrinho, {this.usuario});

  @override
  void binds(Injector i) {
    i.addInstance<ProvedorCarrinho>(carrinho);
    if (usuario != null) i.addInstance<UsuarioProvedor>(usuario!);
  }
}

Modelowordprodutos produtoCarrinho({double quantidade = 1}) {
  return Modelowordprodutos(
    id: '1010',
    nome: 'Coca Cola 2L',
    codigo: '1010',
    estoque: '0',
    tamanho: '',
    foto: '',
    ativo: 'Sim',
    descricao: '',
    valorVenda: '10',
    categoria: 'Bebidas',
    nomeCategoria: 'Bebidas',
    habilTipo: '',
    ingredientes: [],
    quantidade: quantidade,
  );
}

Future<void> carregarCard(
  WidgetTester tester, {
  required Modelowordprodutos item,
  required Future<bool> Function(bool increase) setarQuantidade,
  VoidCallback? aoExcluirItem,
  Future<void> Function()? aoPersonalizarNovoCombo,
}) async {
  await tester.pumpWidget(MaterialApp(
    theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple)),
    home: Scaffold(
      body: Center(
        child: CardCarrinho(
          item: item,
          index: 0,
          idComanda: '3',
          idMesa: '0',
          value: '',
          setarQuantidade: setarQuantidade,
          aoExcluirItem: aoExcluirItem ?? () {},
          aoPersonalizarNovoCombo: aoPersonalizarNovoCombo,
        ),
      ),
    ),
  ));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(Modular.destroy);

  for (final retiradasSalvas in [true, false]) {
    testWidgets('carrinho aplica o modo dos acompanhamentos ($retiradasSalvas)',
        (tester) async {
      final usuario = UsuarioProvedor()
        ..setUsuario(UsuarioModelo(empresa: '32'))
        ..setConfigBigChef(ModeloConfigBigchef.fromMap({
          'tipo_impressao_acompanhamento': 'retirar',
          'etapas_personalizacao':
              '[{"id":5,"titulo":"Selecione os Acompanhamentos","descricao":"Desmarque os que você quer retirar."}]',
        }));
      final carrinho =
          ProvedorCarrinho(ServicosItensComanda(DioClienteTeste(), usuario));
      addTearDown(carrinho.dispose);
      addTearDown(usuario.dispose);
      Modular.init(ModuloCarrinhoTeste(carrinho, usuario: usuario));

      final mantido = ModeloDadosOpcoesPacotes(id: '1', nome: 'Leite em Pó');
      final retirado =
          ModeloDadosOpcoesPacotes(id: '2', nome: 'Leite Condensado');
      final item = produtoCarrinho()
        ..nome = 'Copo de Açaí'
        ..valorVenda = '42.00'
        ..opcoesPacotes = [
          ModeloOpcoesPacotes(
              id: 5,
              titulo: 'Acompanhamentos',
              obrigatorio: false,
              dados: [mantido, retirado]),
        ]
        ..opcoesPacotesListaFinal = [
          ModeloOpcoesPacotes(
              id: 5,
              titulo: 'Acompanhamentos',
              obrigatorio: false,
              dados: [mantido],
              retirarAcompanhamentos: retiradasSalvas ? [retirado] : null),
        ];
      await carregarCard(tester,
          item: Modelowordprodutos.fromJson(item.toJson()),
          setarQuantidade: (_) async => false);
      await tester.tap(find.text('Copo de Açaí'));
      await tester.pumpAndSettle();

      expect(find.text('Retirar - Leite Condensado'), findsOneWidget);
      expect(find.text('Selecione os Acompanhamentos'), findsOneWidget);
      expect(find.text('Desmarque os que você quer retirar.'), findsNothing);
      expect(find.text('Leite em Pó'), findsNothing);
      expect(find.text('Leite Condensado'), findsNothing);
      expect(find.text(42.0.obterReal()), findsWidgets);

      usuario.setConfigBigChef(ModeloConfigBigchef.fromMap({
        'tipo_impressao_acompanhamento': 'mostrar',
      }));
      await tester.pumpAndSettle();
      expect(find.text('Leite em Pó'), findsOneWidget);
      expect(find.text('Retirar - Leite Condensado'), findsNothing);
      expect(find.text('Leite Condensado'), findsNothing);
    });
  }

  testWidgets(
      'detalhes do carrinho usam o nome atual da etapa para itens salvos',
      (tester) async {
    final usuario = UsuarioProvedor()
      ..setUsuario(UsuarioModelo(empresa: '32'));
    final carrinho =
        ProvedorCarrinho(ServicosItensComanda(DioClienteTeste(), usuario));
    addTearDown(carrinho.dispose);
    Modular.init(ModuloCarrinhoTeste(carrinho, usuario: usuario));
    final item = produtoCarrinho()
      ..opcoesPacotesListaFinal = [
        ModeloOpcoesPacotes.fromMap({
          'id': 13,
          'titulo': 'Opções',
          'tituloEtapa': 'Título anterior',
          'dados': [{'id': '1', 'nome': 'Abacaxi', 'valor': '0'}],
        }),
      ];
    await carregarCard(tester, item: item, setarQuantidade: (_) async => false);
    await tester.tap(find.text(item.nome));
    await tester.pumpAndSettle();
    expect(find.text('Título anterior'), findsOneWidget);
    usuario.setConfigBigChef(ModeloConfigBigchef.fromMap({
      'etapas_personalizacao': '[{"id":13,"titulo":"Selecione o Sabor"}]',
    }));
    await tester.pumpAndSettle();
    expect(find.text('Selecione o Sabor'), findsOneWidget);
    expect(find.textContaining('Abacaxi'), findsOneWidget);
    expect(item.opcoesPacotesListaFinal!.single.titulo, 'Opções');
    usuario.setConfigBigChef(ModeloConfigBigchef.fromMap({'etapas_personalizacao': ''}));
    await tester.pumpAndSettle();
    expect(find.text('Opções'), findsOneWidget);
    expect(find.text('Título anterior'), findsNothing);
  });

  testWidgets('confirma antes de aumentar e diminuir quantidade',
      (tester) async {
    final carrinho = ProvedorCarrinho(ServicosItensComanda(DioClienteTeste(),
        UsuarioProvedor()..setUsuario(UsuarioModelo(empresa: '32'))));
    addTearDown(carrinho.dispose);
    Modular.init(ModuloCarrinhoTeste(carrinho));
    final item = produtoCarrinho();
    var alteracoes = 0;

    await carregarCard(
      tester,
      item: item,
      setarQuantidade: (increase) async {
        alteracoes++;
        item.quantidade = item.quantidade! + (increase ? 1 : -1);
        return true;
      },
    );

    await tester.tap(find.byTooltip('Aumentar quantidade'));
    await tester.pumpAndSettle();
    expect(find.text('Adicionar mais uma unidade?'), findsOneWidget);
    expect(find.text('Atual'), findsOneWidget);
    expect(find.text('Nova'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    final acoes = tester
        .getRect(find.byKey(const ValueKey('confirmacao_carrinho_acoes')));
    final botaoAdicionar =
        tester.getRect(find.byKey(const ValueKey('confirmacao_carrinho_acao')));
    expect((botaoAdicionar.right - acoes.right).abs(), lessThan(1));
    final campoNova = tester
        .getRect(find.byKey(const ValueKey('quantidade_confirmacao_Nova')));
    final numeroNova = tester.getRect(find.text('2'));
    expect((numeroNova.center.dx - campoNova.center.dx).abs(), lessThan(1));

    await tester
        .tap(find.byKey(const ValueKey('confirmacao_carrinho_cancelar')));
    await tester.pumpAndSettle();
    expect(alteracoes, 0);
    expect(item.quantidade, 1);

    await tester.tap(find.byTooltip('Aumentar quantidade'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirmacao_carrinho_acao')));
    await tester.pumpAndSettle();
    expect(alteracoes, 1);
    expect(item.quantidade, 2);

    await tester.tap(find.byTooltip('Diminuir quantidade'));
    await tester.pumpAndSettle();
    expect(find.text('Diminuir uma unidade?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('confirmacao_carrinho_acao')));
    await tester.pumpAndSettle();
    expect(alteracoes, 2);
    expect(item.quantidade, 1);
    expect(find.byTooltip('Excluir item'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('aumentar combo permite repetir, personalizar ou cancelar',
      (tester) async {
    final carrinho = ProvedorCarrinho(ServicosItensComanda(DioClienteTeste(),
        UsuarioProvedor()..setUsuario(UsuarioModelo(empresa: '32'))));
    addTearDown(carrinho.dispose);
    Modular.init(ModuloCarrinhoTeste(carrinho));
    final item = produtoCarrinho()
      ..nome = 'Combo da casa'
      ..habilTipo = 'Pacote'
      ..opcoesPacotesListaFinal = [
        ModeloOpcoesPacotes.fromMap({'id': 2, 'fluxoCombo': true}),
      ];
    final escolhas = item.opcoesPacotesListaFinal;
    var novasPersonalizacoes = 0;
    await carregarCard(
      tester,
      item: item,
      setarQuantidade: (aumentar) async {
        expect(aumentar, isTrue);
        item.quantidade = item.quantidade! + 1;
        return true;
      },
      aoPersonalizarNovoCombo: () async => novasPersonalizacoes++,
    );

    Future<void> escolher([String? acao]) async {
      await tester.tap(find.byTooltip('Aumentar quantidade'));
      await tester.pumpAndSettle();
      expect(find.text('Combo igual ou diferente?'), findsOneWidget);
      if (acao == null) {
        expect(tester.getCenter(find.text('Diferente')).dx,
            lessThan(tester.getCenter(find.text('Igual')).dx));
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      } else {
        await tester.tap(find.text(acao));
      }
      await tester.pumpAndSettle();
    }

    await escolher('Cancelar');
    expect(item.quantidade, 1);
    expect(novasPersonalizacoes, 0);
    await escolher('Diferente');
    expect(item.quantidade, 1);
    expect(novasPersonalizacoes, 1);
    await escolher();
    expect(item.quantidade, 2);
    expect(item.opcoesPacotesListaFinal, same(escolhas));
    expect(novasPersonalizacoes, 1);

    item
      ..habilTipo = 'kit'
      ..opcoesPacotesListaFinal = [
        ModeloOpcoesPacotes.fromMap({'id': 2, 'fluxoKit': true}),
      ];
    await tester.tap(find.byTooltip('Aumentar quantidade'));
    await tester.pumpAndSettle();
    expect(find.text('Adicionar mais uma unidade?'), findsOneWidget);
    expect(find.text('Combo igual ou diferente?'), findsNothing);
  });

  testWidgets('produto por peso exibe gramas e total proporcional',
      (tester) async {
    final carrinho = ProvedorCarrinho(ServicosItensComanda(DioClienteTeste(),
        UsuarioProvedor()..setUsuario(UsuarioModelo(empresa: '32'))));
    addTearDown(carrinho.dispose);
    Modular.init(ModuloCarrinhoTeste(carrinho));
    final item = produtoCarrinho(quantidade: 0.2)
      ..nome = 'Almoço por KG'
      ..codigo = '200'
      ..valorVenda = '45'
      ..ativarEdQtd = 'Sim';

    await carregarCard(
      tester,
      item: item,
      setarQuantidade: (_) async => false,
    );

    expect(find.text('200 g'), findsOneWidget);
    expect(find.textContaining('9,00'), findsOneWidget);
    expect(find.byTooltip('Excluir item'), findsOneWidget);
    expect(find.byTooltip('Aumentar quantidade'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pizza exibe sabores no lugar do nome generico no carrinho',
      (tester) async {
    final carrinho = ProvedorCarrinho(ServicosItensComanda(DioClienteTeste(),
        UsuarioProvedor()..setUsuario(UsuarioModelo(empresa: '32'))));
    addTearDown(carrinho.dispose);
    Modular.init(ModuloCarrinhoTeste(carrinho));
    final item = produtoCarrinho()
      ..nome = 'Pizza de Queijos'
      ..codigo = '2'
      ..opcoesPacotesListaFinal = [
        ModeloOpcoesPacotes(
          id: 10,
          titulo: 'Sabores Pizza (2)',
          obrigatorio: false,
          dados: [
            ModeloDadosOpcoesPacotes(
              id: '2',
              nome: 'Catupiry Especial',
              codigo: '2',
              imprimirCodigoProdutoPreparo: 'Sim',
              valor: '28.50',
              quantimaximaselecao: '1/2',
            ),
            ModeloDadosOpcoesPacotes(
              id: '3',
              nome: 'Dois Quijos',
              codigo: '3',
              imprimirCodigoProdutoPreparo: 'Sim',
              valor: '30.00',
              quantimaximaselecao: '1/2',
            ),
          ],
        ),
      ];

    const nomePizza = '2 - (1/2) Catupiry Especial\n3 - (1/2) Dois Quijos';
    await carregarCard(
      tester,
      item: item,
      setarQuantidade: (increase) async {
        item.quantidade = item.quantidade! + (increase ? 1 : -1);
        return true;
      },
    );

    expect(find.text(nomePizza), findsOneWidget);
    expect(find.text('Pizza de Queijos'), findsNothing);

    await tester.tap(find.byTooltip('Mostrar detalhes'));
    await tester.pumpAndSettle();
    expect(find.text('2 - (1/2) Catupiry Especial'), findsOneWidget);
    expect(find.text('3 - (1/2) Dois Quijos'), findsOneWidget);

    await tester.tap(find.byTooltip('Aumentar quantidade'));
    await tester.pumpAndSettle();
    expect(find.text(nomePizza), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('detalhes da comanda exibem o mesmo nome da pizza do carrinho',
      (tester) async {
    final item = produtoCarrinho()
      ..nome = 'Pizza de Queijos'
      ..codigo = '2'
      ..opcoesPacotesListaFinal = [
        ModeloOpcoesPacotes(
          id: 10,
          titulo: 'Sabores Pizza (2)',
          obrigatorio: false,
          dados: [
            ModeloDadosOpcoesPacotes(
              id: '1',
              nome: 'Mussarela',
              codigo: '1',
              imprimirCodigoProdutoPreparo: 'Sim',
              valor: '33.50',
              quantimaximaselecao: '1/2',
            ),
            ModeloDadosOpcoesPacotes(
              id: '6',
              nome: 'Mineira',
              codigo: '6',
              imprimirCodigoProdutoPreparo: 'Sim',
              valor: '33.50',
              quantimaximaselecao: '1/2',
            ),
          ],
        ),
      ];
    const nomePizza = '1 - (1/2) Mussarela\n6 - (1/2) Mineira';

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CardProdutoAcompanhar(
          item: item,
          dados: null,
          idComanda: '3',
          idComandaPedido: '138',
          idMesa: '0',
          value: '',
          setarQuantidade: (_) {},
          tipo: TipoCardapio.comanda,
        ),
      ),
    ));

    expect(find.text(nomePizza), findsOneWidget);
    expect(find.text('Pizza de Queijos'), findsNothing);
    expect(tester.widget<Text>(find.text(nomePizza)).maxLines, 2);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('carrinho indica meia borda nos detalhes da pizza',
      (tester) async {
    final carrinho = ProvedorCarrinho(ServicosItensComanda(DioClienteTeste(),
        UsuarioProvedor()..setUsuario(UsuarioModelo(empresa: '32'))));
    addTearDown(carrinho.dispose);
    Modular.init(ModuloCarrinhoTeste(carrinho));
    final item = produtoCarrinho()
      ..nome = 'Pizza de Queijos'
      ..codigo = '2'
      ..valorVenda = '59.50'
      ..opcoesPacotesListaFinal = [
        ModeloOpcoesPacotes(
          id: 10,
          titulo: 'Sabores Pizza (2)',
          obrigatorio: false,
          dados: [
            ModeloDadosOpcoesPacotes(
              id: '1',
              nome: 'Mussarela',
              valor: '28.50',
              quantimaximaselecao: '1/2',
            ),
            ModeloDadosOpcoesPacotes(
              id: '2',
              nome: 'Catupiry Especial',
              valor: '28.50',
              quantimaximaselecao: '1/2',
            ),
          ],
        ),
        ModeloOpcoesPacotes(
          id: 6,
          titulo: 'Selecione as Bordas',
          obrigatorio: false,
          dados: [
            ModeloDadosOpcoesPacotes(
              id: '10',
              nome: 'Chocolate ao Leite',
              valor: '2.50',
              valorOriginal: '5.00',
              somenteMetadeBorda: true,
            ),
          ],
        ),
      ];

    await carregarCard(
      tester,
      item: item,
      setarQuantidade: (increase) async {
        item.quantidade = item.quantidade! + (increase ? 1 : -1);
        return true;
      },
    );

    await tester.tap(find.byTooltip('Mostrar detalhes'));
    await tester.pumpAndSettle();

    expect(find.text('Meio (1/2)'), findsOneWidget);
    expect(find.text('Meio - (1/2) Chocolate ao Leite'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('carrinho exibe montagem do cardapio para conferencia',
      (tester) async {
    tester.view.physicalSize = const Size(800, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final carrinho = ProvedorCarrinho(ServicosItensComanda(DioClienteTeste(),
        UsuarioProvedor()..setUsuario(UsuarioModelo(empresa: '32'))));
    addTearDown(carrinho.dispose);
    Modular.init(ModuloCarrinhoTeste(carrinho));
    final item = produtoCarrinho()
      ..nome = 'Almoço Livre'
      ..codigo = '151'
      ..valorVenda = '50.00'
      ..idCategoriaCardapio = '9'
      ..observacao = 'Tirar a Cebola'
      ..opcoesPacotesListaFinal = [
        ModeloOpcoesPacotes(
          id: 12,
          titulo: 'Observação',
          tipo: 8,
          obrigatorio: false,
          dados: [
            ModeloDadosOpcoesPacotes(
              id: '1',
              nome: 'Arroz (SEPARADO)',
              valor: '5.00',
              idCategoriaCardapio: '9',
              montagemCardapio: const MontagemIngredienteCardapio(
                nomeOriginal: 'Arroz',
                acao: AcaoIngredienteCardapio.normal,
                separado: true,
                valorEmbalagemSeparada: '5.00',
              ),
            ),
            ModeloDadosOpcoesPacotes(
              id: '2',
              nome: 'SEM Salada',
              valor: '0',
              idCategoriaCardapio: '9',
              montagemCardapio: const MontagemIngredienteCardapio(
                nomeOriginal: 'Salada',
                acao: AcaoIngredienteCardapio.sem,
              ),
            ),
            ModeloDadosOpcoesPacotes(
              id: '3',
              nome: 'TROCAR Carne de Panela POR 1x Ovo',
              valor: '0',
              idCategoriaCardapio: '9',
              montagemCardapio: const MontagemIngredienteCardapio(
                nomeOriginal: 'Carne de Panela',
                acao: AcaoIngredienteCardapio.trocar,
                destinoNome: 'Ovo',
              ),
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
              id: '4',
              nome: 'Ovo',
              valor: '1',
              quantidade: 1,
            ),
          ],
        ),
        montarGrupoObservacaoProduto('Tirar a Cebola'),
      ];

    await carregarCard(
      tester,
      item: item,
      setarQuantidade: (increase) async {
        item.quantidade = item.quantidade! + (increase ? 1 : -1);
        return true;
      },
    );

    await tester.tap(find.byTooltip('Mostrar detalhes'));
    await tester.pumpAndSettle();

    expect(find.text('Cardápio:'), findsOneWidget);
    expect(find.text('Arroz - Embalar Separado'), findsOneWidget);
    expect(find.text(5.0.obterReal()), findsOneWidget);
    expect(find.text('Sem - Salada'), findsOneWidget);
    expect(find.text('Trocar - Carne de Panela por 1x Ovo'), findsOneWidget);
    expect(find.text('Sem'), findsNothing);
    expect(find.text('Adicionais:'), findsOneWidget);
    expect(find.text('(1x) Ovo'), findsOneWidget);
    expect(find.text('Observação:'), findsOneWidget);
    expect(find.text('Tirar a Cebola'), findsOneWidget);
    expect(find.textContaining('SEM Salada'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('carrinho oculta grupo de cardapio quando tudo esta normal',
      (tester) async {
    final carrinho = ProvedorCarrinho(ServicosItensComanda(DioClienteTeste(),
        UsuarioProvedor()..setUsuario(UsuarioModelo(empresa: '32'))));
    addTearDown(carrinho.dispose);
    Modular.init(ModuloCarrinhoTeste(carrinho));
    final item = produtoCarrinho()
      ..nome = 'Almoço Livre'
      ..opcoesPacotesListaFinal = [
        ModeloOpcoesPacotes(
          id: 12,
          titulo: 'Ingredientes do Cardápio',
          tipo: 8,
          obrigatorio: false,
          dados: [
            ModeloDadosOpcoesPacotes(
              id: '1',
              nome: 'Arroz',
              valor: '0',
              idCategoriaCardapio: '9',
              montagemCardapio: const MontagemIngredienteCardapio(
                nomeOriginal: 'Arroz',
              ),
            ),
          ],
        ),
      ];

    await carregarCard(
      tester,
      item: item,
      setarQuantidade: (_) async => true,
    );

    expect(find.byTooltip('Mostrar detalhes'), findsNothing);
    expect(find.text('Ingredientes do Cardápio'), findsNothing);
    expect(find.text('Arroz'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('lixeira exclui item somente depois da confirmacao',
      (tester) async {
    final carrinho = ProvedorCarrinho(ServicosItensComanda(DioClienteTeste(),
        UsuarioProvedor()..setUsuario(UsuarioModelo(empresa: '32'))));
    addTearDown(carrinho.dispose);
    Modular.init(ModuloCarrinhoTeste(carrinho));
    final item = produtoCarrinho();
    await carrinho.selecionarAtendimento(
        tipo: 'comanda', idAtendimento: '10673', idRecurso: '3');
    await carrinho.inserir(item, 'Comanda', '0', '3', '10', '', item.id,
        item.nome, item.quantidade, '');
    var excluiu = false;

    await carregarCard(
      tester,
      item: carrinho.itensCarrinho.listaComandosPedidos.single,
      setarQuantidade: (_) async => true,
      aoExcluirItem: () => excluiu = true,
    );

    await tester.tap(find.byTooltip('Excluir item'));
    await tester.pumpAndSettle();
    expect(find.text('Excluir item?'), findsOneWidget);

    await tester
        .tap(find.byKey(const ValueKey('confirmacao_carrinho_cancelar')));
    await tester.pumpAndSettle();
    expect(excluiu, isFalse);
    expect(carrinho.itensCarrinho.listaComandosPedidos, hasLength(1));

    await tester.tap(find.byTooltip('Excluir item'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirmacao_carrinho_acao')));
    await tester.pumpAndSettle();
    expect(excluiu, isTrue);
    expect(carrinho.itensCarrinho.listaComandosPedidos, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
