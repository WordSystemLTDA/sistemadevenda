import 'dart:async';
import 'dart:convert';

import 'package:app/src/essencial/api/socket/server.dart';
import 'package:app/src/essencial/provedores/usuario/usuario_modelo.dart';
import 'package:app/src/essencial/provedores/usuario/usuario_provedor.dart';
import 'package:app/src/essencial/servicos/servico_config_bigchef.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_dados_cardapio.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_dados_opcoes_pacotes.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_destino_impressao.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_nome_lancamento.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_opcoes_pacotes.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_produto.dart';
import 'package:app/src/modulos/cardapio/paginas/pagina_cardapio.dart';
import 'package:app/src/modulos/cardapio/paginas/pagina_detalhes_pedidos.dart';
import 'package:app/src/modulos/cardapio/servicos/servico_cardapio.dart';
import 'package:app/src/modulos/comandas/provedores/provedor_comandas.dart';
import 'package:app/src/modulos/mesas/provedores/provedor_mesas.dart';
import 'package:app/src/essencial/widgets/visual_atendimento.dart';
import 'package:app/src/modulos/finalizar_pagamento/modelos/bancos_ativos_pdv_modelo.dart';
import 'package:app/src/modulos/finalizar_pagamento/paginas/pagina_finalizar_conta_atendimento.dart';
import 'package:app/src/modulos/finalizar_pagamento/servicos/servico_finalizar_pagamento.dart';
import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:flutter_test/flutter_test.dart';

import '../cardapio/detalhes_atendimento_test.dart' show ConfigDetalhesTeste;

// Simula somente a volta do cardápio. A seleção, o cálculo e o fluxo de
// confirmação até o serviço de pagamento usam as páginas reais.
class _RetornoCardapio extends NavigatorObserver {
  final VoidCallback? adicionar;
  _RetornoCardapio(this.adicionar);

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute == null || route is! MaterialPageRoute) return;
    final pagina = route.builder(navigator!.context);
    if (pagina is! PaginaCardapio) return;
    Future.microtask(() {
      if (adicionar != null) {
        adicionar!();
        pagina.aoConfirmarAdicao!();
      }
      navigator!.removeRoute(route);
    });
  }
}

class _CardapioFinalizacaoFake extends Fake implements ServicoCardapio {
  String? senhaCancelamento;
  int leiturasFinalizadas = 0;
  bool divisaoPersistida = false;
  int quantidadeDivisao = 3;
  int pessoasPagasDivisao = 1;
  String totalInicial = '85.00';
  String pagoInicial = '20.00';
  int quantidadeInicial = 2;
  String statusInicial = 'Andamento';
  String? numeroPedido = '44';
  bool comBrinde = false;
  bool comAdicional = false;

  Modeloworddadoscardapio _atendimento({
    required String id,
    required TipoCardapio tipo,
    String status = 'Andamento',
    bool pagamentoCompleto = false,
  }) {
    return Modeloworddadoscardapio(
      id: id,
      idComanda: tipo == TipoCardapio.comanda ? '3' : '0',
      idMesa: tipo == TipoCardapio.mesa ? '3' : '0',
      idCliente: '8',
      nome: '${tipo.nome}: 3',
      nomeMesa: tipo == TipoCardapio.mesa ? 'Mesa: 3' : '',
      nomeCliente: 'Cliente teste',
      nomeEmpresa: 'Restaurante teste',
      celularEmpresa: '(44) 99999-0000',
      cnpjEmpresa: '00.000.000/0001-00',
      enderecoEmpresa: 'Rua do Restaurante, 10',
      dataAbertura: '2026-09-24T18:00:00',
      numeroPedido: numeroPedido,
      status: status,
      valorTotal: divisaoPersistida ? '123.00' : totalInicial,
      codigoCupom: pagamentoCompleto && numeroPedido == '44' ? 'QUINTA16' : null,
      descontoCupom: pagamentoCompleto && numeroPedido == '44' ? '7.00' : null,
      valorDesconto: pagamentoCompleto && numeroPedido == '44' ? '7.00' : null,
      somaValorHistorico: pagamentoCompleto
          ? '85.00'
          : (divisaoPersistida ? '37.00' : pagoInicial),
      quantidadePessoas:
          divisaoPersistida ? quantidadeDivisao : quantidadeInicial,
      valorBaseDivisao: divisaoPersistida ? '111.00' : null,
      pessoasPagasDivisao: divisaoPersistida ? pessoasPagasDivisao : 0,
      nomelancamento: [
        ModeloNomeLancamento(nome: 'Dinheiro', valor: '20.00'),
        if (pagamentoCompleto)
          ModeloNomeLancamento(nome: 'Dinheiro', valor: '65.00'),
      ],
      produtos: [
        if (comAdicional)
          Modelowordprodutos.fromMap({
            'id': '100',
            'iditensvenda': '79',
            'nome': 'Coca',
            'valorVenda': '8.00',
            'valorTotalVendas': '8.00',
            'quantidade': 1,
          }),
        if (comBrinde)
          Modelowordprodutos.fromMap({
            'id': '17',
            'iditensvenda': '99',
            'codigo': '17',
            'nome': 'Brinde · Batata Frita · 200 g',
            'observacao': 'Brinde · Batata Frita · 200 g',
            'valorVenda': '0.00',
            'quantidade': 1,
            'brindePendentePreparo': false,
          }),
        Modelowordprodutos(
          id: '100',
          iditensvenda: '77',
          nome: 'Água Tônica',
          codigo: '100',
          estoque: '0',
          tamanho: '',
          foto: '',
          ativo: 'Sim',
          descricao: '',
          valorVenda: '6.00',
          valorTotalVendas: '18.00',
          valorPago: '6.00',
          categoria: '1',
          nomeCategoria: 'Bebidas',
          habilTipo: '',
          ingredientes: const [],
          quantidade: 3,
        ),
        Modelowordprodutos(
          id: '1',
          iditensvenda: '78',
          nome: 'Pizza de Queijos',
          codigo: '1',
          estoque: '0',
          tamanho: 'Grande',
          foto: '',
          ativo: 'Sim',
          descricao: '',
          valorVenda: '47.00',
          valorTotalVendas: '47.00',
          categoria: '2',
          nomeCategoria: 'Pizzas',
          habilTipo: '',
          ingredientes: const [],
          quantidade: 1,
          opcoesPacotesListaFinal: [
            ModeloOpcoesPacotes(
              id: 10,
              titulo: 'Sabores',
              obrigatorio: true,
              dados: [
                ModeloDadosOpcoesPacotes(
                  id: '1',
                  nome: 'Mussarela',
                  quantimaximaselecao: '1/2',
                  valor: '0',
                ),
                ModeloDadosOpcoesPacotes(
                  id: '2',
                  nome: 'Catupiry Especial',
                  quantimaximaselecao: '1/2',
                  valor: '0',
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  @override
  Future<Modeloworddadoscardapio> listarPorId(
      String id, TipoCardapio tipo, String mostraritens,
      {String? codigoQrcode,
      bool semCache = false,
      bool cachePrimeiro = false,
      bool sincronizarCarrinho = true}) async {
    return _atendimento(id: id, tipo: tipo, status: statusInicial);
  }

  @override
  Future<Modeloworddadoscardapio> listarFinalizadoParaImpressao(
      String id, TipoCardapio tipo) async {
    leiturasFinalizadas++;
    return _atendimento(
      id: id,
      tipo: tipo,
      status: 'Finalizada',
      pagamentoCompleto: true,
    );
  }

  @override
  Future<
      ({
        bool sucesso,
        String mensagem,
        ModeloDestinoImpressao? destinoCaixa,
      })> cancelarItemFinalizado({
    required TipoCardapio tipo,
    required Modeloworddadoscardapio atendimento,
    required Modelowordprodutos produto,
    required String idMesa,
    required String idComanda,
    required String senhaAdmin,
  }) async {
    senhaCancelamento = senhaAdmin;
    return (
      sucesso: false,
      mensagem: 'Cancelamento simulado.',
      destinoCaixa: null,
    );
  }
}

class _ComandasFake extends Fake implements ProvedorComanda {
  String? liberada;
  @override
  void marcarAtendimentoFinalizado(String idAtendimento, {String? idRecurso}) {
    liberada = idRecurso;
  }
}

class _MesasFake extends Fake implements ProvedorMesas {
  String? liberada;
  @override
  void marcarAtendimentoFinalizado(String idAtendimento, {String? idRecurso}) {
    liberada = idRecurso;
  }
}

class _ServidorFinalizacaoFake extends Fake
    with ChangeNotifier
    implements Server {
  final mensagens = <Map<String, dynamic>>[];

  @override
  bool write(String message) => true;

  @override
  Future<void> enviarImpressoes(List<String> novasMensagens) async {
    mensagens.addAll(novasMensagens.map(
        (mensagem) => Map<String, dynamic>.from(jsonDecode(mensagem) as Map)));
  }
}

class _PagamentoFinalizacaoFake extends Fake
    implements ServicoFinalizarPagamento {
  int pagamentos = 0;
  double? ultimoValorAPagar;
  double? ultimoValorOriginal;
  int? ultimaQuantidadePessoas;
  int? ultimaBase;
  List<Map<String, dynamic>>? formasRecebimento;
  Completer<void>? consultaBancos;

  @override
  Future<BancosAtivosPdvModelo> listarBancos() async {
    await consultaBancos?.future;
    return BancosAtivosPdvModelo(
        formasRecebimento: formasRecebimento,
        idBancoPix: '0',
        idBancoOpcao2: '0',
        idBancoOpcao3: '0',
        idBancoOpcao4: '0',
        idBancoOpcao5: '0',
        ativoBancoPix: 'Não',
        ativoBancoOpcao2: 'Não',
        ativoBancoOpcao3: 'Não',
        ativoBancoOpcao4: 'Não',
        ativoBancoOpcao5: 'Não',
        nomeBancoPix: '',
        nomeBancoOpcao2: '',
        nomeBancoOpcao3: '',
        nomeBancoOpcao4: '',
        nomeBancoOpcao5: '',
        pixdinamicopix: 'Não',
        pixdinamicoopcao2: 'Não',
        pixdinamicoopcao3: 'Não',
        pixdinamicoopcao4: 'Não',
        pixdinamicoopcao5: 'Não',
      );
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
    int taxaClienteCentavos = 0,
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
    int? baseDivisaoInicialCentavos,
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
    Map<String, String>? cobrancasC6,
    bool enviarChavePixDelivery = false,
  }) async {
    pagamentos++;
    ultimoValorAPagar = valorAPagar;
    ultimoValorOriginal = valorOriginal;
    ultimaQuantidadePessoas = quantidadePessoas;
    ultimaBase = baseDivisaoInicialCentavos;
    return (
      sucesso: true,
      mensagem: 'Pagamento registrado.',
      finalizou: true,
      idVenda: '900',
      totalPago: valorAPagar,
    );
  }
}

class _ModuloFinalizacao extends Module {
  final _PagamentoFinalizacaoFake pagamento;
  final _CardapioFinalizacaoFake cardapio;
  final _ServidorFinalizacaoFake servidor;
  _ModuloFinalizacao(this.pagamento, this.cardapio, this.servidor);

  @override
  void binds(Injector i) {
    i.addInstance<ProvedorComanda>(_ComandasFake());
    i.addInstance<ProvedorMesas>(_MesasFake());
    i.addInstance<ServicoConfigBigchef>(ConfigDetalhesTeste()
      ..permitirMesa = 'Sim'
      ..permitirComanda = 'Sim');
    i.addInstance<ServicoCardapio>(cardapio);
    i.addInstance<ServicoFinalizarPagamento>(pagamento);
    i.addInstance<Server>(servidor);
    i.addInstance<UsuarioProvedor>(UsuarioProvedor()
      ..setUsuario(UsuarioModelo(id: '7', empresa: '9', nome: 'Operador')));
  }
}

void main() {
  late _PagamentoFinalizacaoFake pagamento;
  late _CardapioFinalizacaoFake cardapio;
  late _ServidorFinalizacaoFake servidor;
  setUp(() {
    pagamento = _PagamentoFinalizacaoFake();
    cardapio = _CardapioFinalizacaoFake();
    servidor = _ServidorFinalizacaoFake();
    Modular.init(_ModuloFinalizacao(pagamento, cardapio, servidor));
  });
  tearDown(() {
    servidor.dispose();
    Modular.destroy();
  });

  for (final tipo in [TipoCardapio.comanda, TipoCardapio.mesa]) {
    testWidgets(
        '${tipo.nome} quitada libera o atendimento e volta à lista de origem',
        (tester) async {
      final lista = tipo == TipoCardapio.comanda ? 'Comandas' : 'Mesas';
      tester.view.physicalSize = const Size(368, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      bool? retorno;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                      onPressed: () async {
                        retorno = await Navigator.of(context)
                            .push<bool>(MaterialPageRoute(
                          builder: (_) => PaginaDetalhesPedido(
                              idComandaPedido: '138', tipo: tipo),
                        ));
                      },
                      child: Text(lista),
                    ))),
      ));
      await tester.tap(find.text(lista));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
          find.text('Finalizar Conta').hitTestable(), 120);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Finalizar Conta'));
      await tester.pumpAndSettle();
      for (final chave in [
        'avancar_finalizacao_atendimento',
        'avancar_acrescimos_atendimento',
        'avancar_forma_pagamento_atendimento',
        'finalizar_pagamento_atendimento',
      ]) {
        await tester.tap(find.byKey(ValueKey(chave)));
        await tester.pumpAndSettle();
      }
      expect(pagamento.pagamentos, 0);
      expect(find.text('${tipo.nome}: 3'), findsOneWidget);
      await tester.tap(find.text('Confirmar'));
      await tester.pumpAndSettle();
      expect(find.text('Conta finalizada'), findsOneWidget);
      expect(retorno, isNull);
      if (tipo == TipoCardapio.mesa) {
        await tester.binding.handlePopRoute();
      } else {
        await tester.tap(find.text('Concluir'));
      }
      await tester.pumpAndSettle();
      expect(retorno, isTrue);
      expect(find.text(lista), findsOneWidget);
      expect((Modular.get<ProvedorComanda>() as _ComandasFake).liberada,
          tipo == TipoCardapio.comanda ? '3' : null);
      expect((Modular.get<ProvedorMesas>() as _MesasFake).liberada,
          tipo == TipoCardapio.mesa ? '3' : null);
      expect(pagamento.pagamentos, 1);
      expect(servidor.mensagens, hasLength(1));
    });
  }

  testWidgets(
      'Delivery sem pagamento recebe sem repetir o comprovante de consumo',
      (tester) async {
    cardapio.statusInicial = 'Finalizado';
    cardapio.pagoInicial = '0.00';
    bool? retorno;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                      onPressed: () async => retorno =
                          await Navigator.push<bool>(
                              context,
                              MaterialPageRoute(
                                  builder: (_) =>
                                      const PaginaFinalizarContaAtendimento(
                                        idAtendimento: '138',
                                        idComanda: '0',
                                        idMesa: '0',
                                        tipo: TipoCardapio.delivery,
                                      ))),
                      child: const Text('Receber Delivery'),
                    )))));
    await tester.tap(find.text('Receber Delivery'));
    await tester.pumpAndSettle();
    for (final chave in [
      'avancar_finalizacao_atendimento',
      'avancar_acrescimos_atendimento',
      'avancar_forma_pagamento_atendimento',
      'finalizar_pagamento_atendimento'
    ]) {
      final botao = find.byKey(ValueKey(chave));
      await tester.ensureVisible(botao);
      await tester.tap(botao);
      await tester.pumpAndSettle();
    }
    expect(retorno, isNull);
    expect(pagamento.pagamentos, 0);
    // A leitura seguinte representa o saldo confirmado pela API apos o POST.
    cardapio.pagoInicial = '85.00';
    await tester.tap(find.widgetWithText(FilledButton, 'Confirmar'));
    await tester.pumpAndSettle();
    expect(pagamento.pagamentos, 1);
    expect(retorno, isNull);
    await tester.tap(find.widgetWithText(FilledButton, 'Concluir'));
    await tester.pumpAndSettle();
    expect(retorno, isTrue);
    expect(find.text('Receber Delivery'), findsOneWidget);
    expect(pagamento.ultimoValorAPagar, 85);
    expect(cardapio.leiturasFinalizadas, 0);
    expect(servidor.mensagens, isEmpty);
    expect(tester.takeException(), isNull);
  });

  for (final caso in ['saldo pendente', 'cancelado', 'quitado']) {
    testWidgets('recebimento normal de Delivery encerrado: $caso',
        (tester) async {
      cardapio.statusInicial = caso == 'cancelado' ? 'Cancelado' : 'Finalizado';
      cardapio.pagoInicial = caso == 'quitado' ? '85.00' : '20.00';
      await tester.pumpWidget(const MaterialApp(
          home: PaginaFinalizarContaAtendimento(
        idAtendimento: '138',
        idComanda: '0',
        idMesa: '0',
        tipo: TipoCardapio.delivery,
      )));
      await tester.pumpAndSettle();
      if (caso == 'saldo pendente') {
        expect(find.textContaining('65,00'), findsWidgets);
        expect(find.text('Esta conta não está mais aberta para recebimento.'),
            findsNothing);
        await tester
            .tap(find.byKey(const ValueKey('avancar_finalizacao_atendimento')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('avancar_acrescimos_atendimento')),
            findsOneWidget);
      } else {
        expect(find.text('Esta conta não está mais aberta para recebimento.'),
            findsOneWidget);
        expect(find.byKey(const ValueKey('avancar_finalizacao_atendimento')),
            findsNothing);
      }
      expect(pagamento.pagamentos, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  }

  Future<void> abrir(WidgetTester tester,
      {Size tamanho = const Size(430, 1000),
      double escala = 1,
      NavigatorObserver? retorno,
      TipoCardapio tipo = TipoCardapio.comanda}) async {
    tester.view.physicalSize = tamanho;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [if (retorno != null) retorno],
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(escala)),
          child: child!,
        ),
        home: PaginaFinalizarContaAtendimento(
            idAtendimento: '138',
            idComanda: tipo == TipoCardapio.comanda ? '3' : '0',
            idMesa: tipo == TipoCardapio.mesa ? '3' : '0',
            tipo: tipo),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final tipo in [
    TipoCardapio.mesa,
    TipoCardapio.comanda,
    TipoCardapio.balcao,
    TipoCardapio.delivery,
  ]) {
    testWidgets('${tipo.nome} divide 88 antes da Coca e envia 52 de 96', (tester) async {
      cardapio
        ..totalInicial = '88.00'
        ..pagoInicial = '0.00'
        ..quantidadeInicial = 1;
      await abrir(tester, tipo: tipo, retorno: _RetornoCardapio(() {
        cardapio..totalInicial = '96.00'..comAdicional = true;
      }));
      await tester.tap(find.text('Por pessoa'));
      await tester.pumpAndSettle();
      expect(find.textContaining('44,00'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('adicionar_produtos_finalizacao')));
      await tester.pumpAndSettle();
      expect(find.textContaining('52,00'), findsWidgets);
      for (final chave in [
        'avancar_finalizacao_atendimento',
        'avancar_acrescimos_atendimento',
        'avancar_forma_pagamento_atendimento',
        'finalizar_pagamento_atendimento',
      ]) {
        await tester.tap(find.byKey(ValueKey(chave)));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.widgetWithText(FilledButton, 'Confirmar'));
      await tester.pumpAndSettle();
      expect(pagamento.ultimoValorAPagar, 52);
      expect(pagamento.ultimoValorOriginal, 96);
      expect(pagamento.ultimaBase, 8800);
      expect(pagamento.ultimaQuantidadePessoas, 2);
    });

    testWidgets('${tipo.nome} soma o novo item à seleção por produto', (tester) async {
      await abrir(tester, tipo: tipo, tamanho: const Size(500, 1900), retorno: _RetornoCardapio(() {
        cardapio..totalInicial = '93.00'..comAdicional = true;
      }));
      await tester.tap(find.text('Por produtos'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selecionar_77')));
      await tester.pumpAndSettle();
      expect(find.textContaining('12,00'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('adicionar_produtos_finalizacao')));
      await tester.pumpAndSettle();
      expect(find.textContaining('20,00'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('selecionar_79')));
      await tester.pumpAndSettle();
      expect(find.textContaining('12,00'), findsWidgets);
    });

    testWidgets('${tipo.nome} exibe as formas Pix autorizadas pela API',
        (tester) async {
      pagamento.formasRecebimento = [
        {
          'id': '442',
          'nome': 'Pix - Caixa',
          'ativo': 'Sim',
          'ativoDelivery': 'Não'
        },
        {'id': '443', 'nome': 'Pix', 'ativo': 'Sim', 'ativoDelivery': 'Sim'},
      ];
      await abrir(tester, tipo: tipo);
      for (final chave in [
        'avancar_finalizacao_atendimento',
        'avancar_acrescimos_atendimento',
      ]) {
        await tester.tap(find.byKey(ValueKey(chave)));
        await tester.pumpAndSettle();
      }
      expect(find.text('Dinheiro'), findsOneWidget);
      expect(find.text('Conta'), findsOneWidget);
      expect(find.text('Débito'), findsOneWidget);
      expect(find.text('Crédito'), findsOneWidget);
      expect(find.text('Pix - Caixa'), findsOneWidget);
      expect(find.text('Pix'), findsOneWidget);
    });
  }

  for (final tipo in TipoCardapio.values) {
    testWidgets('${tipo.nome} exibe o brinde enviado sem incluí-lo na cobrança',
        (tester) async {
      cardapio.comBrinde = true;
      await abrir(tester, tipo: tipo, tamanho: const Size(360, 900));
      expect(find.textContaining('65,00'), findsWidgets);
      await tester.tap(find.text('Por produtos'));
      await tester.pumpAndSettle();
      final lista = find.descendant(
          of: find.byType(ListView), matching: find.byType(Scrollable));
      final brinde = find.byKey(const ValueKey('produto_finalizacao_99'));
      await tester.scrollUntilVisible(brinde, 150, scrollable: lista.first);
      Finder noBrinde(Finder texto) =>
          find.descendant(of: brinde, matching: texto);
      expect(noBrinde(find.text('Brinde')), findsOneWidget);
      expect(noBrinde(find.text('Batata Frita · 200 g')), findsOneWidget);
      expect(noBrinde(find.textContaining('Observação: Brinde')), findsNothing);
      expect(noBrinde(find.textContaining('0,00')), findsWidgets);
      expect(noBrinde(find.text('Pago')), findsNothing);
      expect(find.byKey(const ValueKey('selecionar_99')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('exibe saldo, divisao por pessoa e selecao por produto',
      (tester) async {
    await abrir(tester);

    expect(find.text('Finalizar Conta'), findsOneWidget);
    expect(find.textContaining('65,00'), findsWidgets);
    expect(find.text('Forma de pagamento'), findsNothing);
    expect(find.text('Adicionar mais produtos'), findsOneWidget);

    await tester.tap(find.text('Por pessoa'));
    await tester.pumpAndSettle();
    expect(find.text('Quantidade de pessoas'), findsOneWidget);
    expect(find.textContaining('Valor por pessoa:'), findsOneWidget);
    expect(find.textContaining('22,50'), findsWidgets);

    await tester.tap(find.text('Por produtos'));
    await tester.pumpAndSettle();
    final lista = find.descendant(
        of: find.byType(ListView), matching: find.byType(Scrollable));
    await tester.scrollUntilVisible(find.text('Água Tônica'), 160,
        scrollable: lista.first);
    await tester.drag(lista.first, const Offset(0, -120));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('selecionar_77')));
    await tester.pumpAndSettle();
    expect(find.textContaining('12,00'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('conferir_77')));
    await tester.pumpAndSettle();
    expect(find.text('Conferido'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Movimentos realizados'), 180,
        scrollable: lista.first);
    expect(find.text('Movimentos realizados'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('voltar sem adicionar mantém a cobrança e a quantidade escolhida', (tester) async {
    cardapio..quantidadeInicial = 1..totalInicial = '88.00'..pagoInicial = '0';
    await abrir(tester, retorno: _RetornoCardapio(null));
    await tester.tap(find.text('Por pessoa'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('adicionar_produtos_finalizacao')));
    await tester.pumpAndSettle();
    expect(find.textContaining('44,00'), findsWidgets);
    await tester.tap(find.text('Conta inteira'));
    await tester.pumpAndSettle();
    expect(find.text('Quantidade de pessoas'), findsNothing);
    expect(find.textContaining('88,00'), findsWidgets);
    expect(pagamento.pagamentos, 0);
  });

  testWidgets('nova divisao cobra dez por pessoa depois de quarenta pagos',
      (tester) async {
    cardapio
      ..totalInicial = '60.00'
      ..pagoInicial = '40.00'
      ..quantidadeInicial = 1;
    await abrir(tester);
    await tester.tap(find.text('Por pessoa'));
    await tester.pumpAndSettle();
    expect(find.textContaining('10,00'), findsWidgets);

    for (final chave in [
      'avancar_finalizacao_atendimento',
      'avancar_acrescimos_atendimento',
      'avancar_forma_pagamento_atendimento',
      'finalizar_pagamento_atendimento',
    ]) {
      await tester.tap(find.byKey(ValueKey(chave)));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.widgetWithText(FilledButton, 'Confirmar'));
    await tester.pumpAndSettle();
    expect(pagamento.ultimoValorAPagar, 10);
    expect(pagamento.ultimoValorOriginal, 60);
    expect(pagamento.ultimaQuantidadePessoas, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('cobra produto novo somente da pessoa atual', (tester) async {
    cardapio.divisaoPersistida = true;
    await abrir(tester);

    expect(find.text('Quantidade de pessoas'), findsOneWidget);
    expect(find.textContaining('49,00'), findsWidgets);
    expect(find.textContaining('Divisão iniciada'), findsOneWidget);

    await tester.tap(find.text('Conta inteira'));
    await tester.pumpAndSettle();
    expect(find.textContaining('não pode ser desativada'), findsOneWidget);
    expect(find.text('Quantidade de pessoas'), findsOneWidget);
    expect(find.textContaining('49,00'), findsWidgets);
  });

  testWidgets('mostra pessoas pagas e restantes na divisao', (tester) async {
    cardapio
      ..divisaoPersistida = true
      ..quantidadeDivisao = 5
      ..pessoasPagasDivisao = 2;
    await abrir(tester);

    final progresso = find.byKey(const ValueKey('progresso_divisao_pessoas'));
    expect(progresso, findsOneWidget);
    expect(find.descendant(of: progresso, matching: find.text('Pessoas pagas')),
        findsOneWidget);
    expect(find.descendant(of: progresso, matching: find.text('2 de 5')),
        findsOneWidget);
    expect(find.descendant(of: progresso, matching: find.text('Faltam pagar')),
        findsOneWidget);
    expect(find.descendant(of: progresso, matching: find.text('3')),
        findsOneWidget);
  });

  testWidgets('troca Pix por Conta antes de confirmar e confere o vencimento',
      (tester) async {
    pagamento.formasRecebimento = [
      {'id': '443', 'nome': 'Pix', 'ativo': 'Sim', 'ativoDelivery': 'Sim'},
    ];
    await abrir(tester);
    Future<void> tocar(Finder alvo) async {
      await tester.ensureVisible(alvo);
      await tester.pumpAndSettle();
      await tester.tap(alvo);
      await tester.pumpAndSettle();
    }

    await tocar(find.byKey(const ValueKey('avancar_finalizacao_atendimento')));
    await tocar(find.byKey(const ValueKey('avancar_acrescimos_atendimento')));
    final avancar =
        find.byKey(const ValueKey('avancar_forma_pagamento_atendimento'));
    await tocar(find.text('Pix'));
    await tocar(avancar);
    await tocar(find.text('Finalizar'));
    await tocar(find.text('Trocar forma de pagamento'));
    expect(find.text('Forma de Pagamento'), findsOneWidget);
    await tocar(find.text('Conta'));
    await tocar(avancar);
    final vencimento =
        tester.widget<ListTile>(find.byType(ListTile)).subtitle! as Text;
    await tocar(find.text('Finalizar'));
    expect(find.text('Vencimento'), findsOneWidget);
    expect(find.text(vencimento.data!), findsOneWidget);
    expect(find.text('Pix'), findsNothing);
    expect(pagamento.pagamentos, 0);
    await tocar(find.text('Confirmar'));
    expect(pagamento.pagamentos, 1);
  });

  testWidgets('dinheiro fica disponivel enquanto os bancos ainda carregam',
      (tester) async {
    final liberar = pagamento.consultaBancos = Completer<void>();
    pagamento.formasRecebimento = [
      {'id': '443', 'nome': 'Pix', 'ativo': 'Sim', 'ativoDelivery': 'Sim'},
    ];
    await abrir(tester);
    await tester.tap(find.byKey(const ValueKey('avancar_finalizacao_atendimento')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('avancar_acrescimos_atendimento')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Dinheiro'), findsOneWidget);
    expect(find.text('Pix'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('avancar_forma_pagamento_atendimento')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Método de Pagamento'), findsOneWidget);
    expect(pagamento.pagamentos, 0);
    liberar.complete();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Pix'), findsOneWidget);
    expect(pagamento.pagamentos, 0);
  });

  testWidgets('segue conferencia, ajustes, forma e metodo de pagamento',
      (tester) async {
    await abrir(tester, tamanho: const Size(320, 700), escala: 1.5);

    await tester
        .tap(find.byKey(const ValueKey('avancar_finalizacao_atendimento')));
    await tester.pumpAndSettle();
    expect(find.text('Acréscimo e Descontos'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'tela de ajustes');

    await tester
        .tap(find.byKey(const ValueKey('avancar_acrescimos_atendimento')));
    await tester.pumpAndSettle();
    expect(find.text('Forma de Pagamento'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'tela de formas');

    await tester
        .tap(find.byKey(const ValueKey('avancar_forma_pagamento_atendimento')));
    await tester.pumpAndSettle();
    expect(find.text('Método de Pagamento'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'tela do método');
    expect(find.text('Valor recebido'), findsOneWidget);
    expect(find.text('Finalizar'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mantem a tela utilizavel em aparelho estreito e fonte grande',
      (tester) async {
    await abrir(tester, tamanho: const Size(320, 568), escala: 2);
    expect(find.text('Finalizar Conta'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('abre detalhes de pizza e exige senha Admin para excluir',
      (tester) async {
    await abrir(tester);

    final lista = find.descendant(
        of: find.byType(ListView), matching: find.byType(Scrollable));
    await tester.scrollUntilVisible(find.byTooltip('Ver detalhes'), 180,
        scrollable: lista.first);
    await tester.drag(lista.first, const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(find.text('Sabores').hitTestable(), findsNothing);

    await tester.tap(find.byTooltip('Ver detalhes'));
    await tester.pumpAndSettle();
    expect(find.text('Sabores').hitTestable(), findsOneWidget);
    expect(find.text('(1/2) Mussarela').hitTestable(), findsOneWidget);
    expect(find.text('(1/2) Catupiry Especial').hitTestable(), findsOneWidget);

    final excluir = find.byKey(const ValueKey('excluir_78'));
    final conferir = find.byKey(const ValueKey('conferir_78'));
    expect((tester.getCenter(excluir).dy - tester.getCenter(conferir).dy).abs(),
        lessThan(1));

    final cardProduto = find.byKey(const ValueKey('produto_finalizacao_78'));
    final cardVisual =
        find.descendant(of: cardProduto, matching: find.byType(Card)).first;
    final corAntes = tester.widget<Card>(cardVisual).color;
    await tester.tap(conferir);
    await tester.pumpAndSettle();
    final contextoCard = tester.element(cardProduto);
    final corVerdeEsperada = Color.alphaBlend(
      VisualAtendimento.verde(contextoCard).withValues(alpha: 0.14),
      Theme.of(contextoCard).colorScheme.surface,
    );
    expect(tester.widget<Card>(cardVisual).color, corVerdeEsperada);
    expect(tester.widget<Card>(cardVisual).color, isNot(corAntes));
    expect(find.text('Conferido'), findsOneWidget);

    await tester.tap(excluir);
    await tester.pumpAndSettle();
    expect(find.text('Digite a senha Admin para confirmar o cancelamento.'),
        findsOneWidget);

    await tester.tap(find.text('Confirmar exclusão'));
    await tester.pump();
    expect(find.text('Informe a senha Admin.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'senha-admin');
    await tester.tap(find.text('Confirmar exclusão'));
    await tester.pumpAndSettle();
    expect(cardapio.senhaCancelamento, 'senha-admin');
    expect(find.text('Cancelamento simulado.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('confirma o movimento somente na ultima tela', (tester) async {
    await abrir(tester);

    await tester
        .tap(find.byKey(const ValueKey('avancar_finalizacao_atendimento')));
    await tester.pumpAndSettle();
    expect(pagamento.pagamentos, 0);

    await tester
        .tap(find.byKey(const ValueKey('avancar_acrescimos_atendimento')));
    await tester.pumpAndSettle();
    expect(pagamento.pagamentos, 0);

    await tester
        .tap(find.byKey(const ValueKey('avancar_forma_pagamento_atendimento')));
    await tester.pumpAndSettle();
    expect(pagamento.pagamentos, 0);

    await tester
        .tap(find.byKey(const ValueKey('finalizar_pagamento_atendimento')));
    await tester.pumpAndSettle();
    expect(find.text('Confirmar recebimento'), findsOneWidget);
    expect(pagamento.pagamentos, 0);

    await tester.tap(find.widgetWithText(FilledButton, 'Confirmar'));
    await tester.pumpAndSettle();
    expect(pagamento.pagamentos, 1);
    expect(find.text('Conta finalizada'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final caso in [
    for (final tipo in [TipoCardapio.comanda, TipoCardapio.mesa])
      for (final numeroPedido in [null, '0', '44'])
        (tipo: tipo, numeroPedido: numeroPedido),
  ]) {
    final tipo = caso.tipo;
    testWidgets(
        'finalização de ${tipo.name} salva consumo com número ${caso.numeroPedido}',
        (tester) async {
      cardapio.numeroPedido = caso.numeroPedido;
      tester.view.physicalSize = const Size(430, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
        home: PaginaFinalizarContaAtendimento(
          idAtendimento: '138',
          idComanda: tipo == TipoCardapio.comanda ? '3' : '0',
          idMesa: tipo == TipoCardapio.mesa ? '3' : '0',
          tipo: tipo,
        ),
      ));
      await tester.pumpAndSettle();

      await tester
          .tap(find.byKey(const ValueKey('avancar_finalizacao_atendimento')));
      await tester.pumpAndSettle();
      await tester
          .tap(find.byKey(const ValueKey('avancar_acrescimos_atendimento')));
      await tester.pumpAndSettle();
      await tester.tap(
          find.byKey(const ValueKey('avancar_forma_pagamento_atendimento')));
      await tester.pumpAndSettle();
      await tester
          .tap(find.byKey(const ValueKey('finalizar_pagamento_atendimento')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Confirmar'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Concluir'));
      await tester.pumpAndSettle();

      expect(cardapio.leiturasFinalizadas, 1);
      expect(servidor.mensagens, hasLength(1));
      final impressao = servidor.mensagens.single;
      expect(impressao['tipoImpressao'], '2');
      expect(impressao['protocoloImpressao'], 2);
      expect(impressao['tipo'], tipo.nome);
      expect(impressao.containsKey('nomedopc'), isFalse);
      expect(impressao['somaValorHistorico'], '85.00');
      expect(impressao['local'], '${tipo.nome}: 3');
      expect(impressao['comanda'], '${tipo.nome}: 3');
      expect(impressao['numeroPedido'], caso.numeroPedido == '44' ? '44' : '');
      expect(impressao['codigo_cupom'], caso.numeroPedido == '44' ? 'QUINTA16' : null);
      expect(impressao['desconto_cupom'], caso.numeroPedido == '44' ? '7.00' : null);
      expect(impressao['idEmpresa'], '9');
      expect(tester.takeException(), isNull);
    });
  }
}
