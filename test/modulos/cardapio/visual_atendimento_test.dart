import 'dart:async';

import 'package:app/src/app_widget.dart' as app;
import 'package:app/src/essencial/api/socket/server.dart';
import 'package:app/src/essencial/provedores/usuario/usuario_modelo.dart';
import 'package:app/src/essencial/provedores/usuario/usuario_provedor.dart';
import 'package:app/src/essencial/servicos/modelos/modelo_config_bigchef.dart';
import 'package:app/src/essencial/servicos/servico_config_bigchef.dart';
import 'package:app/src/essencial/utils/nome_cliente_atendimento.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_dados_cardapio.dart';
import 'package:app/src/modulos/cardapio/paginas/pagina_cardapio.dart';
import 'package:app/src/modulos/cardapio/paginas/pagina_detalhes_pedidos.dart';
import 'package:app/src/modulos/cardapio/paginas/widgets/acoes_flutuantes_atendimento.dart';
import 'package:app/src/modulos/cardapio/paginas/widgets/leitor_tag_atendimento.dart';
import 'package:app/src/modulos/cardapio/provedores/provedor_cardapio.dart';
import 'package:app/src/modulos/cardapio/provedores/provedor_carrinho.dart';
import 'package:app/src/modulos/cardapio/provedores/provedor_produtos.dart';
import 'package:app/src/modulos/cardapio/servicos/servico_cardapio.dart';
import 'package:app/src/modulos/cardapio/servicos/servicos_itens_comanda.dart';
import 'package:app/src/modulos/comandas/modelos/modelo_comanda.dart';
import 'package:app/src/modulos/comandas/paginas/pagina_comanda_desocupada.dart';
import 'package:app/src/modulos/comandas/paginas/widgets/card_comanda.dart';
import 'package:app/src/modulos/comandas/provedores/provedor_comandas.dart';
import 'package:app/src/modulos/mesas/modelos/mesa_modelo.dart';
import 'package:app/src/modulos/mesas/paginas/pagina_abrir_mesa.dart';
import 'package:app/src/modulos/mesas/paginas/widgets/card_mesa_ocupada.dart';
import 'package:app/src/modulos/mesas/provedores/provedor_mesas.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../suporte/captura_tela.dart';
import '../atendimento_test.dart' show ConfigBigchefTeste;
import 'finalizacao_carrinhos_test.dart' show ApiFinalizacaoTeste;
import 'montagem_pizza_test.dart'
    show CategoriasTeste, ConfiguracoesTeste, ProdutosTeste;

class ConfigVisual extends ConfiguracoesTeste {
  ConfigVisual() : super('media');
  @override
  String get habilitarVerValorTotalNoApp => 'Sim';
  @override
  String get modaladdmesa => '2';
  @override
  String get modaladdcomanda => '2';
}

class DadosVisual extends Fake implements ServicoCardapio {
  bool falhar = false;
  bool fechamento = false;
  bool transferida = false;
  TipoCardapio? consultado;
  Completer<Modeloworddadoscardapio>? pendente;
  final tags = <(TipoCardapio, String?)>[];
  final consultasDetalhes = <(String, bool)>[];
  Completer<void>? esperarTag;
  bool ocupadoTag = false;
  bool fechamentoTag = false;

  @override
  Future<
      ({
        String id,
        String codigo,
        String nome,
        String idComandaPedido,
        bool ocupado,
        bool sucesso,
        String idCliente,
        bool fechamento
      })> listarIdCodigoQrcode(TipoCardapio tipo, String? codigoQrcode) async {
    tags.add((tipo, codigoQrcode));
    await esperarTag?.future;
    return (
      id: '4',
      codigo: codigoQrcode ?? '',
      nome: '${tipo.nome}: 4',
      idComandaPedido: ocupadoTag ? '104' : '0',
      ocupado: ocupadoTag,
      sucesso: true,
      idCliente: '0',
      fechamento: fechamentoTag,
    );
  }

  @override
  Future<Modeloworddadoscardapio> listarPorId(
      String id, TipoCardapio tipo, String mostraritens,
      {String? codigoQrcode,
      bool semCache = false,
      bool cachePrimeiro = false,
      bool sincronizarCarrinho = true}) async {
    consultado = tipo;
    consultasDetalhes.add((id, sincronizarCarrinho));
    if (falhar) throw StateError('Sem conexao');
    return pendente == null
        ? Modeloworddadoscardapio(
            id: id,
            idComanda: tipo == TipoCardapio.mesa ? '0' : '4',
            idMesa: tipo == TipoCardapio.mesa ? '4' : '0',
            idCliente: '0',
            nomeCliente: 'Sem Cliente',
            observacaoDoPedido: 'Bruno Masson',
            nome: '${tipo.nome}: 4',
            nomeMesa: '',
            status: transferida
                ? 'Transferida'
                : fechamento
                    ? 'Fechamento'
                    : 'Andamento',
            numeroPedido: '46',
            valorTotal: '167.00',
            dataAbertura: DateTime.now()
                .subtract(const Duration(minutes: 13))
                .toIso8601String(),
          )
        : await pendente!.future;
  }
}

class MesasVisual extends Fake implements ProvedorMesas {
  List<String>? abertura;
  List<String>? edicao;
  bool falhar = false;
  @override
  String? get erro => 'Sem conexao';
  @override
  Future<({bool sucesso, String idcomandapedido})> inserirMesaOcupada(
      String idMesa, String idCliente, String obs) async {
    abertura = [idMesa, idCliente, obs];
    if (falhar) throw StateError('Queda');
    return (sucesso: true, idcomandapedido: 'local:mesa-teste');
  }

  @override
  Future<bool> editarMesaOcupada(
      String id, String idMesa, String idCliente, String obs) async {
    edicao = [id, idMesa, idCliente, obs];
    return true;
  }
}

class ComandasVisual extends Fake implements ProvedorComanda {
  List<String>? abertura;
  List<String>? edicao;
  String idAbertura = 'local:comanda-teste';

  @override
  Future<bool> editarComandaOcupada(
      String id, String mesa, String cliente, String obs) async {
    edicao = [id, mesa, cliente, obs];
    return true;
  }

  @override
  Future<({bool sucesso, String idcomandapedido})> inserirComandaOcupada(
      String id, String mesa, String cliente, String obs) async {
    abertura = [id, mesa, cliente, obs];
    return (sucesso: true, idcomandapedido: idAbertura);
  }

  @override
  Future<List<dynamic>> listarClientes(String busca) async => [
        {'id': '9', 'nome': 'Cliente cadastrado'},
      ];
  @override
  Future<List<dynamic>> listarMesas(String busca) async => [
        {'id': '3', 'nome': 'Mesa: 3'},
      ];
}

class ModuloVisual extends Module {
  final dados = DadosVisual();
  final mesas = MesasVisual();
  final comandas = ComandasVisual();
  final server = Server();
  final configBigchef = ConfigBigchefTeste();
  final api = ApiFinalizacaoTeste();
  late final carrinho = ProvedorCarrinho(ServicosItensComanda(api, usuario));
  final usuario = UsuarioProvedor()
    ..setUsuario(UsuarioModelo(
        id: '1',
        empresa: '32',
        nome: 'Atendente',
        configuracoes: ConfigVisual()));
  @override
  void binds(Injector i) {
    i.addInstance<ServicoCardapio>(dados);
    i.addInstance<ProvedorMesas>(mesas);
    i.addInstance<ProvedorComanda>(comandas);
    i.addInstance<Server>(server);
    i.addInstance<UsuarioProvedor>(usuario);
    i.addInstance<ServicoConfigBigchef>(configBigchef);
    i.addInstance<ProvedorCarrinho>(carrinho);
    i.addInstance<ProvedorCardapio>(
        ProvedorCardapio(CategoriasTeste(), usuario));
    i.add<ProvedorProdutos>(() => ProvedorProdutos(ProdutosTeste()));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(carregarFontesDeTeste);
  late ModuloVisual modulo;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    modulo = ModuloVisual();
    Modular.init(modulo);
    app.usuarioProvedor = modulo.usuario;
  });
  tearDown(() {
    modulo.server.dispose();
    modulo.carrinho.dispose();
    modulo.usuario.dispose();
    modulo.api.cliente.close();
    Modular.destroy();
  });

  Future<void> abrir(WidgetTester tester, Widget pagina,
      {Size tela = const Size(393, 852),
      double escala = 1,
      bool escuro = false}) async {
    tester.view.physicalSize = tela;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(RepaintBoundary(
      key: const ValueKey('captura'),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(
              seedColor: Colors.deepPurple,
              brightness: escuro ? Brightness.dark : Brightness.light),
          appBarTheme:
              const AppBarThemeData(actionsPadding: EdgeInsets.only(right: 60)),
        ),
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(escala)),
            child: child!),
        home: Builder(
            builder: (context) => Scaffold(
                  body: TextButton(
                      onPressed: () => Navigator.push(
                          context, MaterialPageRoute(builder: (_) => pagina)),
                      child: const Text('Atendimentos')),
                )),
      ),
    ));
    await tester.tap(find.text('Atendimentos'));
    await tester.pumpAndSettle();
  }

  const canalNfc = MethodChannel('flutter_nfc_kit/method');
  const canalAndroid = MethodChannel('br.com.bigchefgarcom/nfc_atendimento');
  final mensageiro =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  Widget paginaLeitor(TipoCardapio tipo,
          {bool iniciarAutomaticamente = true, String? idPrevisto}) =>
      LeitorTagAtendimento(
        tipo: tipo,
        iniciarAutomaticamente: iniciarAutomaticamente,
        idAtendimentoNaLista: (_) => idPrevisto,
        builder: (context, ler) => Scaffold(
          appBar: AppBar(title: const Text('Lista NFC')),
          floatingActionButton:
              AcoesFlutuantesAtendimento(tagImpressao: tipo.name, lerTag: ler),
          floatingActionButtonLocation:
              FloatingActionButtonLocation.centerFloat,
          body: TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) =>
                  Scaffold(appBar: AppBar(title: const Text('Outra tela'))),
            )),
            child: const Text('Abrir outra tela'),
          ),
        ),
      );

  for (final tipo in [TipoCardapio.comanda, TipoCardapio.mesa]) {
    testWidgets('NFC Android abre ${tipo.nome} livre e aguarda ao voltar',
        (tester) async {
      modulo.configBigchef.resposta =
          ModeloConfigBigchef.fromMap({'autenticarcomtag': 'Sim'});
      mensageiro.setMockMethodCallHandler(canalNfc, (_) async => 'available');
      addTearDown(() => mensageiro.setMockMethodCallHandler(canalNfc, null));
      Completer<String?>? sessao;
      var inicios = 0;
      var encerramentos = 0;
      mensageiro.setMockMethodCallHandler(canalAndroid, (chamada) async {
        if (chamada.method == 'ler') {
          inicios++;
          return (sessao = Completer<String?>()).future;
        }
        encerramentos++;
        if (sessao?.isCompleted == false) sessao!.complete(null);
        return null;
      });
      addTearDown(
          () => mensageiro.setMockMethodCallHandler(canalAndroid, null));

      await abrir(tester, paginaLeitor(tipo));
      expect(inicios, 1);
      final botaoTag = find.byType(FloatingActionButton);
      final botaoImpressao =
          find.byKey(ValueKey('botao_pendencias_impressao_${tipo.name}'));
      final materialTag =
          find.descendant(of: botaoTag, matching: find.byType(Material));
      final tag = tester.getRect(materialTag);
      final impressao = tester.getRect(botaoImpressao);
      expect(tester.getSize(materialTag).height,
          tester.getSize(botaoImpressao).height);
      expect(tester.widget<Material>(materialTag).color!.a,
          tester.widget<Material>(botaoImpressao).color!.a);
      expect(tag.right, closeTo(393 - 16, 1));
      expect(tag.bottom, closeTo(impressao.bottom, 0.01));
      expect(tag.width, greaterThan(100));
      expect(impressao.left, closeTo(16, 1));
      sessao!.complete('004');
      await tester.pumpAndSettle();
      expect(modulo.dados.tags, [(tipo, '004')]);
      expect(find.byType(PaginaComandaDesocupada), findsOneWidget);
      expect(inicios, 1);
      expect(encerramentos, 0);
      await tester.tap(find.text('Abrir ${tipo.nome.toLowerCase()}'));
      await tester.pumpAndSettle();
      final detalhes = tester.widget<PaginaDetalhesPedido>(
          find.byType(PaginaDetalhesPedido));
      expect(detalhes.tipo, tipo);
      expect(detalhes.idComandaPedido, 'local:${tipo.name}-teste');
      expect(find.byType(PaginaCardapio), findsNothing);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      expect(inicios, 1);
      await tester.tap(find.byTooltip('Ler tag NFC'));
      await tester.pumpAndSettle();
      expect(inicios, 2);
      await tester.tap(find.text('Abrir outra tela'));
      await tester.pumpAndSettle();
      expect(sessao!.isCompleted, true);
      await tester.pump(const Duration(seconds: 2));
      expect(inicios, 2);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      expect(inicios, 2);
      await tester.tap(find.byTooltip('Ler tag NFC'));
      await tester.pumpAndSettle();
      expect(inicios, 3);
      modulo.dados.esperarTag = Completer<void>();
      sessao!.complete('005');
      await tester.pump();
      await tester.tap(find.text('Abrir outra tela'));
      await tester.pumpAndSettle();
      modulo.dados.esperarTag!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Outra tela'), findsOneWidget);
      expect(find.byType(PaginaComandaDesocupada), findsNothing);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      expect(inicios, 3);
      await tester.tap(find.byTooltip('Ler tag NFC'));
      await tester.pumpAndSettle();
      final antesDeSuspender = inicios;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(sessao!.isCompleted, true);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(inicios, antesDeSuspender + 1);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(sessao!.isCompleted, true);
      final antes = inicios;
      await tester.pump(const Duration(seconds: 2));
      expect(inicios, antes);
    }, variant: const TargetPlatformVariant({TargetPlatform.android}));

    testWidgets('tag abre os detalhes de ${tipo.nome} e aguarda ao voltar',
        (tester) async {
      modulo.configBigchef.resposta = ModeloConfigBigchef.fromMap({
        'autenticarcomtag': 'Sim',
        'permitirfinalizarmesa': 'Sim',
        'permitirfinalizarcomanda': 'Sim',
      });
      modulo.dados.ocupadoTag = true;
      modulo.dados.esperarTag = Completer<void>();
      final idPrevisto = tipo == TipoCardapio.mesa ? '103' : '104';
      mensageiro.setMockMethodCallHandler(canalNfc, (_) async => 'available');
      final leitura = Completer<String?>();
      var inicios = 0;
      mensageiro.setMockMethodCallHandler(canalAndroid, (chamada) async {
        if (chamada.method != 'ler') return null;
        inicios++;
        return leitura.future;
      });
      addTearDown(() {
        mensageiro.setMockMethodCallHandler(canalNfc, null);
        mensageiro.setMockMethodCallHandler(canalAndroid, null);
      });
      await abrir(tester, paginaLeitor(tipo, idPrevisto: idPrevisto));
      leitura.complete('004');
      await tester.pumpAndSettle();
      expect(modulo.dados.consultasDetalhes, [(idPrevisto, false)]);
      expect(find.byType(PaginaDetalhesPedido), findsNothing);
      modulo.dados.esperarTag!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(PaginaCardapio), findsNothing);
      final tela = find.byType(PaginaDetalhesPedido);
      final detalhes = tester.widget<PaginaDetalhesPedido>(tela);
      expect(detalhes.idComandaPedido, '104');
      expect(detalhes.tipo, tipo);
      expect(tipo == TipoCardapio.mesa ? detalhes.idMesa : detalhes.idComanda,
          '4');
      expect(find.text('Adicionar Produtos'), findsOneWidget);
      expect(find.text('Finalizar Conta'), findsOneWidget);
      expect(modulo.dados.consultasDetalhes, [
        (idPrevisto, false),
        if (idPrevisto != '104') ('104', true),
      ]);
      expect(tester.takeException(), isNull);
      Navigator.of(tester.element(tela)).pop();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byTooltip('Ler tag NFC'), findsOneWidget);
      expect(inicios, 1);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }, variant: const TargetPlatformVariant({TargetPlatform.android}));
  }

  testWidgets('iPhone aguarda o botão de tag no retorno e após Cancelar',
      (tester) async {
    modulo.configBigchef.resposta =
        ModeloConfigBigchef.fromMap({'autenticarcomtag': 'Sim'});
    Completer<String>? sessao;
    Completer<void>? fecharJanela;
    var inicios = 0;
    mensageiro.setMockMethodCallHandler(canalNfc, (chamada) async {
      if (chamada.method == 'getNFCAvailability') return 'available';
      if (chamada.method == 'poll') {
        inicios++;
        return (sessao = Completer<String>()).future;
      }
      if (chamada.method == 'readNDEF') {
        return '[{"identifier":"","payload":"027074303034","type":"54","typeNameFormat":"nfcWellKnown"}]';
      }
      if (sessao?.isCompleted == false) {
        sessao!.completeError(PlatformException(code: '406'));
      }
      await fecharJanela?.future;
      return null;
    });
    addTearDown(() => mensageiro.setMockMethodCallHandler(canalNfc, null));
    await abrir(tester,
        paginaLeitor(TipoCardapio.comanda, iniciarAutomaticamente: false),
        tela: const Size(320, 568), escala: 2);
    expect(inicios, 0);
    final botao = find.byType(FloatingActionButton);
    final impressao =
        find.byKey(const ValueKey('botao_pendencias_impressao_comanda'));
    expect(tester.getSize(botao).height, tester.getSize(impressao).height);
    expect(tester.getRect(botao).right, closeTo(304, 1));
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Ler tag NFC'));
    await tester.pumpAndSettle();
    expect(inicios, 1);
    sessao!.completeError(PlatformException(code: '409'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    expect(inicios, 1);
    await tester.tap(find.byTooltip('Ler tag NFC'));
    await tester.pumpAndSettle();
    expect(inicios, 2);
    fecharJanela = Completer<void>();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    sessao!.complete(
        '{"type":"mifare_ultralight","id":"01","standard":"ISO 14443-3 (Type A)","ndefAvailable":true}');
    await tester.pumpAndSettle();
    expect(modulo.dados.tags, [(TipoCardapio.comanda, '004')]);
    expect(find.byType(PaginaComandaDesocupada), findsNothing);
    fecharJanela.complete();
    await tester.pumpAndSettle();
    expect(find.byType(PaginaComandaDesocupada), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(inicios, 2);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 500));
    expect(inicios, 2);
    await tester.tap(find.byTooltip('Ler tag NFC'));
    await tester.pumpAndSettle();
    expect(inicios, 3);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    expect(sessao!.isCompleted, true);
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

  for (final tipo in [TipoCardapio.mesa, TipoCardapio.comanda]) {
    testWidgets('$tipo transferida nao oferece lancamento ou fechamento',
        (tester) async {
      modulo.dados.transferida = true;
      await abrir(
          tester, PaginaDetalhesPedido(idComandaPedido: '104', tipo: tipo));
      expect(find.text('Atendimento transferido'), findsOneWidget);
      expect(find.text('Histórico de transferências'), findsOneWidget);
      expect(find.text('Adicionar Produtos'), findsNothing);
      expect(find.text('Fechar conta'), findsNothing);
      expect(find.text('Reabrir'), findsNothing);
      expect(tester.takeException(), isNull);
    });
    for (final (tela, escala, escuro) in [
      (const Size(393, 852), 1.0, false),
      (const Size(320, 568), 2.0, false),
      (const Size(800, 1024), 1.3, true),
    ]) {
      for (final detalhes in [false, true]) {
        testWidgets(
            '${tipo.name} detalhes=$detalhes ${tela.width} fonte=$escala',
            (tester) async {
          await abrir(
              tester,
              detalhes
                  ? PaginaDetalhesPedido(idComandaPedido: '104', tipo: tipo)
                  : PaginaComandaDesocupada(
                      id: '4', nome: '${tipo.nome}: 4', tipo: tipo),
              tela: tela,
              escala: escala,
              escuro: escuro);
          expect(tester.takeException(), isNull);
          await capturarTela(tester,
              'etapa3_${tipo.name}_${detalhes ? 'detalhes' : 'abertura'}_${tela.width.toInt()}');
          if (detalhes) {
            expect(find.text('Bruno Masson'), findsOneWidget);
            await tester.scrollUntilVisible(
                find.text('Adicionar Produtos'), 120,
                scrollable: find.byType(Scrollable).last);
            expect(find.text('Adicionar Produtos'), findsOneWidget);
          } else {
            if (tipo == TipoCardapio.comanda) {
              await tester.scrollUntilVisible(find.text('Selecionar mesa'), 120,
                  scrollable: find.byType(Scrollable).last);
            }
            expect(find.text('Selecionar mesa'),
                tipo == TipoCardapio.comanda ? findsOneWidget : findsNothing);
          }
          await tester.pumpWidget(const SizedBox());
        });
      }
    }

    testWidgets('abrir ${tipo.name} aguarda a configuração e abre os produtos',
        (tester) async {
      final consulta = Completer<ModeloConfigBigchef?>();
      modulo.configBigchef.consultaPendente = consulta;
      modulo.configBigchef.salva = ModeloConfigBigchef.fromMap({
        'abrircomandadireto': 'Não',
        'abrirmesadireto': 'Não',
      });
      modulo.comandas.idAbertura = '105';
      await abrir(
          tester,
          PaginaComandaDesocupada(
              id: '4', nome: '${tipo.nome}: 4', tipo: tipo));
      await tester.enterText(find.byType(TextField), 'Bruno Masson');
      await tester.tap(find.widgetWithText(FilledButton, 'Abrir ${tipo.name}'));
      await tester.pump();
      expect(find.byType(PaginaComandaDesocupada), findsOneWidget);
      consulta.complete(ModeloConfigBigchef.fromMap({
        'abrircomandadireto': tipo == TipoCardapio.comanda ? 'Sim' : 'Não',
        'abrirmesadireto': tipo == TipoCardapio.mesa ? 'Sim' : 'Não',
      }));
      await tester.pumpAndSettle();
      expect(
          tipo == TipoCardapio.mesa
              ? modulo.mesas.abertura
              : modulo.comandas.abertura,
          tipo == TipoCardapio.mesa
              ? ['4', '0', 'Bruno Masson']
              : ['4', '0', '0', 'Bruno Masson']);
      final cardapio =
          tester.widget<PaginaCardapio>(find.byType(PaginaCardapio));
      expect(cardapio.tipo, tipo);
      expect(cardapio.idComanda, tipo == TipoCardapio.comanda ? '4' : '0');
      expect(cardapio.idMesa, tipo == TipoCardapio.mesa ? '4' : '0');
      expect(modulo.carrinho.contexto?.idAtendimento,
          tipo == TipoCardapio.mesa ? 'local:mesa-teste' : '105');
      expect(tester.testTextInput.isVisible, isFalse);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Atendimentos'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('abertura usa a configuração salva se a consulta estiver lenta',
      (tester) async {
    final consulta = Completer<ModeloConfigBigchef?>();
    modulo.configBigchef.consultaPendente = consulta;
    modulo.configBigchef.salva =
        ModeloConfigBigchef.fromMap({'abrircomandadireto': 'Sim'});
    await abrir(
      tester,
      const PaginaComandaDesocupada(
          id: '4', nome: 'Comanda: 4', tipo: TipoCardapio.comanda),
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Abrir comanda'));
    await tester.pumpAndSettle();
    expect(find.byType(PaginaCardapio), findsOneWidget);
    expect(modulo.carrinho.contexto?.idAtendimento, 'local:comanda-teste');
    expect(consulta.isCompleted, isFalse);
    consulta.complete(null);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('abertura respeita Abrir Mesa Direto desativado', (tester) async {
    modulo.configBigchef.resposta = ModeloConfigBigchef.fromMap({
      'abrircomandadireto': 'Sim',
      'abrirmesadireto': 'Não',
    });
    await abrir(
      tester,
      const PaginaComandaDesocupada(
          id: '4', nome: 'Mesa: 4', tipo: TipoCardapio.mesa),
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Abrir mesa'));
    await tester.pumpAndSettle();
    expect(find.text('Atendimentos'), findsOneWidget);
    expect(find.byType(PaginaCardapio), findsNothing);
  });

  for (final tipo in [TipoCardapio.mesa, TipoCardapio.comanda]) {
    testWidgets('abertura de ${tipo.name} foca nome observacao ao abrir',
        (tester) async {
      await abrir(
          tester,
          PaginaComandaDesocupada(
              id: '4', nome: '${tipo.nome}: 4', tipo: tipo));
      final campo = tester.widget<TextField>(
          find.byKey(const Key('observacao_abertura_atendimento')));
      expect(campo.focusNode?.hasFocus, isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('pagina dedicada de mesa foca observacao ao abrir',
      (tester) async {
    await abrir(tester, const PaginaAbrirMesa(id: '4', nome: 'Mesa: 4'));
    final campo = tester
        .widget<TextField>(find.byKey(const Key('observacao_abertura_mesa')));
    expect(campo.focusNode?.hasFocus, isTrue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('seleciona mesa apos abertura do teclado da busca',
      (tester) async {
    await abrir(
        tester,
        const PaginaComandaDesocupada(
            id: '4', nome: 'Comanda: 4', tipo: TipoCardapio.comanda));

    await tester.tap(find.text('Selecionar mesa'));
    await tester.pumpAndSettle();
    expect(find.text('Mesa: 3'), findsOneWidget);

    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Mesa: 3'));
    await tester.pumpAndSettle();

    expect(find.text('Mesa: 3'), findsOneWidget);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Abrir comanda'));
    await tester.pumpAndSettle();
    expect(modulo.comandas.abertura, ['4', '3', '0', '']);
    expect(tester.takeException(), isNull);
  });

  for (final tipo in [TipoCardapio.comanda, TipoCardapio.mesa]) {
    final mesa = tipo == TipoCardapio.mesa;
    final editar = 'Editar ${tipo.nome}';
    Future<void> abrirMenu(WidgetTester tester,
        {bool ocupada = true, bool fechamento = false}) async {
      final pedido = ocupada ? '104' : null;
      final card = mesa
          ? CardMesaOcupada(
              item: MesaModelo(
                id: '4',
                nome: 'Mesa: 4',
                codigo: '4',
                ativo: 'Sim',
                mesaOcupada: ocupada,
                idComandaPedido: pedido,
                fechamento: fechamento,
                nomeCliente: null,
                dataAbertura: null,
                horaAbertura: null,
              ),
            )
          : CardComanda(
              itemComanda: ModeloComanda(
                id: '4',
                nome: 'Comanda: 4',
                codigo: '4',
                ativo: 'Sim',
                comandaOcupada: ocupada,
                idComandaPedido: pedido,
                fechamento: fechamento,
              ),
            );
      await abrir(tester, Scaffold(body: ListView(children: [card])),
          tela: const Size(320, 640));
      await tester.tap(find.byTooltip('Opções da ${tipo.nome.toLowerCase()}'));
      await tester.pumpAndSettle();
    }

    testWidgets('$editar pelo cartão salva e retorna direto à lista',
        (tester) async {
      await abrirMenu(tester);
      expect(tester.getTopLeft(find.text(editar)).dy,
          greaterThan(tester.getTopLeft(find.text('Abrir ${tipo.nome}')).dy));
      expect(tester.getTopLeft(find.text(editar)).dy,
          lessThan(tester.getTopLeft(find.text('Transferir / Juntar')).dy));
      await tester.tap(find.text(editar));
      await tester.pumpAndSettle();
      final form = tester.widget<PaginaComandaDesocupada>(
          find.byType(PaginaComandaDesocupada));
      expect(form.tipo, tipo);
      expect(form.id, '4');
      expect(form.idComandaPedido, '104');
      expect(modulo.dados.consultado, tipo);
      expect(find.text('Bruno Masson'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Nova observação');
      await tester.tap(find.widgetWithText(FilledButton, 'Salvar alterações'));
      await tester.pumpAndSettle();
      expect(mesa ? modulo.mesas.edicao : modulo.comandas.edicao,
          ['104', mesa ? '4' : '0', '0', 'Nova observação']);
      expect(modulo.mesas.abertura, isNull);
      expect(modulo.comandas.abertura, isNull);
      expect(find.byType(mesa ? CardMesaOcupada : CardComanda), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('$editar não aparece em cartão livre', (tester) async {
      await abrirMenu(tester, ocupada: false);
      expect(find.text(editar), findsNothing);
      expect(find.text('Transferir / Juntar'), findsOneWidget);
    });

    testWidgets('$editar fica bloqueado em fechamento', (tester) async {
      await abrirMenu(tester, fechamento: true);
      final item = tester
          .widget<MenuItemButton>(find.widgetWithText(MenuItemButton, editar));
      expect(item.onPressed, isNull);
    });

    testWidgets('$editar verifica se o atendimento ainda está aberto',
        (tester) async {
      await abrirMenu(tester);
      modulo.dados.fechamento = true;
      await tester.tap(find.text(editar));
      await tester.pumpAndSettle();
      expect(find.text('Reabra a conta para editar o atendimento.'),
          findsOneWidget);
      expect(find.text('Salvar alterações'), findsNothing);
    });

    testWidgets('$editar recusa o atendimento transferido para outro cartão',
        (tester) async {
      await abrirMenu(tester);
      modulo.dados.pendente = Completer<Modeloworddadoscardapio>()
        ..complete(Modeloworddadoscardapio(
          id: '104',
          idMesa: mesa ? '9' : '0',
          idComanda: mesa ? '0' : '9',
          status: 'Andamento',
        ));
      await tester.tap(find.text(editar));
      await tester.pumpAndSettle();
      expect(find.textContaining('O atendimento mudou.'), findsOneWidget);
      expect(find.text('Salvar alterações'), findsNothing);
    });
  }

  testWidgets(
      'editar mesa abre formulario correto e atualiza detalhes ao voltar',
      (tester) async {
    await abrir(
        tester,
        const PaginaDetalhesPedido(
            idComandaPedido: '104', tipo: TipoCardapio.mesa));
    await tester.tap(find.text('Editar Mesa'));
    await tester.pumpAndSettle();
    final form = tester
        .widget<PaginaComandaDesocupada>(find.byType(PaginaComandaDesocupada));
    expect(form.id, '4');
    expect(form.idComandaPedido, '104');
    expect(modulo.dados.consultado, TipoCardapio.mesa);
    expect(find.text('Bruno Masson'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Cliente mesa 4');
    await tester.tap(find.widgetWithText(FilledButton, 'Salvar alterações'));
    await tester.pumpAndSettle();
    expect(modulo.mesas.edicao, ['104', '4', '0', 'Cliente mesa 4']);
    expect(find.byType(PaginaDetalhesPedido), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('formulario permite repetir consulta e salvar apos falha',
      (tester) async {
    modulo.dados.falhar = true;
    await abrir(
        tester,
        const PaginaComandaDesocupada(
            id: '4',
            idComandaPedido: '104',
            nome: 'Mesa: 4',
            tipo: TipoCardapio.mesa));
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Salvar alterações'), findsNothing);
    modulo.dados.falhar = false;
    await tester.tap(find.text('Tentar novamente'));
    await tester.pumpAndSettle();
    expect(find.text('Salvar alterações'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('erro na abertura libera botao para nova tentativa',
      (tester) async {
    modulo.mesas.falhar = true;
    await abrir(
        tester,
        const PaginaComandaDesocupada(
            id: '4', nome: 'Mesa: 4', tipo: TipoCardapio.mesa));
    await tester.tap(find.widgetWithText(FilledButton, 'Abrir mesa'));
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(
        tester
            .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Abrir mesa'))
            .onPressed,
        isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('conta em fechamento oferece reabertura', (tester) async {
    modulo.dados.fechamento = true;
    await abrir(
        tester,
        const PaginaDetalhesPedido(
            idComandaPedido: '104', tipo: TipoCardapio.comanda));
    expect(find.text('Reabrir'), findsOneWidget);
    expect(find.text('Fechar conta'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  test('nome do preparo prioriza cadastro e usa observacao quando ausente', () {
    expect(nomeClienteAtendimento(null, ' Bruno Masson '), 'Bruno Masson');
    expect(nomeClienteAtendimento('Sem Cliente', 'Bruno'), 'Bruno');
    expect(nomeClienteAtendimento('sem cliente', 'Bruno'), 'Bruno');
    expect(nomeClienteAtendimento('Ana', 'Sem cebola'), 'Ana');
    expect(nomeClienteAtendimento('', '', vazio: ''), '');
  });
}
