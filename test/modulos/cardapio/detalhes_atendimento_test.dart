import 'dart:async';
import 'dart:io';

import 'package:app/src/essencial/api/socket/fila_impressao.dart';
import 'package:app/src/essencial/api/socket/server.dart';
import 'package:app/src/essencial/provedores/usuario/usuario_provedor.dart';
import 'package:app/src/essencial/servicos/modelos/modelo_config_bigchef.dart';
import 'package:app/src/essencial/servicos/servico_config_bigchef.dart';
import 'package:app/src/essencial/widgets/tempo_aberto.dart';
import 'package:app/src/essencial/sincronizacao/banco_local.dart';
import 'package:app/src/essencial/sincronizacao/sincronizador.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_dados_opcoes_pacotes.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_dados_cardapio.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_destino_impressao.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_opcoes_pacotes.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_produto.dart';
import 'package:app/src/modulos/cardapio/paginas/pagina_cardapio.dart';
import 'package:app/src/modulos/cardapio/paginas/pagina_detalhes_pedidos.dart';
import 'package:app/src/modulos/cardapio/servicos/servico_cardapio.dart';
import 'package:app/src/modulos/comandas/provedores/provedor_comandas.dart';
import 'package:app/src/modulos/comandas/modelos/modelo_comandas.dart';
import 'package:app/src/modulos/mesas/provedores/provedor_mesas.dart';
import 'package:app/src/modulos/mesas/modelos/mesas_model.dart';
import 'package:app/src/modulos/finalizar_pagamento/paginas/pagina_finalizar_conta_atendimento.dart';
import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _SincronizadorSemConsultaRecente extends Fake implements Sincronizador {
  _SincronizadorSemConsultaRecente(this.banco);
  @override
  final BancoLocal banco;
  @override
  String get escopo => '["https://api.exemplo/","2","1"]';
  @override
  bool get online => false;
  @override
  Future<void> configurar() async {}
}

class CardapioDetalhesTeste extends Fake implements ServicoCardapio {
  bool falhar = false;
  bool falharConexao = false;
  bool permitirFechamento = false;
  String statusAtendimento = 'Andamento';
  Completer<void>? consultaPendente;
  String? nomeMesa;
  List<Modelowordprodutos>? produtosCompletos;
  Completer<({bool sucesso, String mensagem})>? fechamentoPendente;
  int leituras = 0;
  int fechamentos = 0;
  final List<String> consultasItens = [];
  final List<bool> consultasCachePrimeiro = [];
  final List<bool> consultasSemCache = [];
  final List<bool> consultasSincronizarCarrinho = [];
  @override
  Future<Modeloworddadoscardapio> listarPorId(
      String id, TipoCardapio tipo, String mostraritens,
      {String? codigoQrcode,
      bool semCache = false,
      bool cachePrimeiro = false,
      bool sincronizarCarrinho = true}) async {
    leituras++;
    consultasItens.add(mostraritens);
    consultasCachePrimeiro.add(cachePrimeiro);
    consultasSemCache.add(semCache);
    consultasSincronizarCarrinho.add(sincronizarCarrinho);
    final statusConsultado = statusAtendimento;
    final pendente = consultaPendente;
    consultaPendente = null;
    if (pendente != null) await pendente.future;
    if (falharConexao) {
      throw DioException(
          requestOptions: RequestOptions(path: 'cardapio/listar_por_id.php'),
          type: DioExceptionType.connectionError);
    }
    if (falhar) throw Exception('Queda de conexao');
    return Modeloworddadoscardapio(
        id: '104',
        idComanda: tipo == TipoCardapio.comanda ? '4' : '0',
        idMesa: tipo == TipoCardapio.mesa ? '4' : '0',
        status: statusConsultado,
        nome: '${tipo.nome}: 4',
        nomeMesa: nomeMesa,
        nomeCliente: 'Cliente teste',
        nomeEmpresa: 'Restaurante teste',
        celularEmpresa: '(44) 90000-0001',
        cnpjEmpresa: '12.345.678/0001-90',
        dataAbertura: '2026-09-12T16:00:00',
        numeroPedido: '30',
        valorTotal: '85.00',
        valorTaxaServico: mostraritens == 'Sim' ? '4.00' : null,
        valorDesconto: mostraritens == 'Sim' ? '5.00' : null,
        valorAcrescimo: mostraritens == 'Sim' ? '1.00' : null,
        produtos: mostraritens == 'Sim'
            ? produtosCompletos ??
                [
                  Modelowordprodutos(
                    id: '8',
                    nome: 'Produto teste',
                    codigo: '8',
                    estoque: '0',
                    tamanho: '',
                    foto: '',
                    ativo: 'Sim',
                    descricao: '',
                    valorVenda: '85.00',
                    categoria: '1',
                    nomeCategoria: 'Cozinha',
                    habilTipo: '',
                    ingredientes: const [],
                    quantidade: 1,
                    observacao: 'Sem cebola',
                    opcoesPacotesListaFinal: [
                      ModeloOpcoesPacotes(
                        id: 6,
                        titulo: 'Selecione as Bordas',
                        obrigatorio: false,
                        dados: [
                          ModeloDadosOpcoesPacotes(
                            id: '1',
                            nome: 'Cheddar',
                            valor: '6.00',
                            valorOriginal: '12.00',
                            somenteMetadeBorda: true,
                          ),
                          ModeloDadosOpcoesPacotes(
                            id: '2',
                            nome: 'Catupiry',
                            valor: '6.00',
                            valorOriginal: '12.00',
                            somenteMetadeBorda: true,
                          ),
                        ],
                      ),
                    ],
                    destinoDeImpressao: ModeloDestinoImpressao(
                      nome: '1',
                      nomeDaImpressora: 'Cozinha',
                      tamanhoDoPapel: '80',
                      nomedopc: 'computador-cozinha',
                    ),
                  ),
                ]
            : null);
  }

  @override
  Future<({bool sucesso, String mensagem})> fecharAbrirComanda(
      String id, String status) async {
    fechamentos++;
    if (fechamentoPendente != null) {
      final resultado = await fechamentoPendente!.future;
      if (resultado.sucesso) statusAtendimento = status;
      return resultado;
    }
    if (permitirFechamento) {
      statusAtendimento = status;
      return (sucesso: true, mensagem: 'Conta em fechamento.');
    }
    return (sucesso: false, mensagem: 'Fechamento recusado');
  }
}

class ComandasDetalhesTeste extends Fake implements ProvedorComanda {
  @override
  Future<List<ModeloComandas>> listarComandas(String pesquisa,
          {bool mostrarCarregamento = true}) async =>
      [];
}

class MesasDetalhesTeste extends Fake implements ProvedorMesas {
  @override
  Future<List<MesasModel>> listarMesas(String pesquisa,
          {bool mostrarCarregamento = true}) async =>
      [];
}

class ServidorDetalhesTeste extends Server {
  final List<String> mensagens = [];
  bool falharImpressao = false;
  Completer<void>? impressaoPendente;

  @override
  bool write(String message) => true;

  @override
  Future<void> enviarImpressoes(List<String> novasMensagens) async {
    if (falharImpressao) throw StateError('Falha ao salvar a impressao');
    final pendente = impressaoPendente;
    if (pendente != null) await pendente.future;
    mensagens.addAll(novasMensagens);
  }
}

Modelowordprodutos produtoConsumoTeste(
        String nome, String valor, String? computador) =>
    Modelowordprodutos(
      id: nome,
      nome: nome,
      codigo: nome,
      estoque: '0',
      tamanho: '',
      foto: '',
      ativo: 'Sim',
      descricao: '',
      valorVenda: valor,
      categoria: '1',
      nomeCategoria: 'Produtos',
      habilTipo: '',
      ingredientes: [],
      quantidade: 1,
      destinoDeImpressao: computador == null
          ? null
          : ModeloDestinoImpressao(
              nome: '1',
              nomeDaImpressora: 'Preparo',
              tamanhoDoPapel: '80',
              nomedopc: computador,
            ),
    );

class ConfigDetalhesTeste extends Fake implements ServicoConfigBigchef {
  String permitirMesa = 'Não';
  String permitirComanda = 'Não';

  @override
  Future<ModeloConfigBigchef?> listar({bool forcarAtualizacao = false}) async =>
      ModeloConfigBigchef.fromMap({
        'permitir_finalizar_mesa': permitirMesa,
        'permitir_finalizar_comanda': permitirComanda,
      });
}

class ModuloDetalhesTeste extends Module {
  final servico = CardapioDetalhesTeste();
  final servidor = ServidorDetalhesTeste();
  final config = ConfigDetalhesTeste();
  @override
  void binds(Injector i) {
    i.addInstance<ServicoCardapio>(servico);
    i.addInstance<Server>(servidor);
    i.addInstance<ProvedorComanda>(ComandasDetalhesTeste());
    i.addInstance<ProvedorMesas>(MesasDetalhesTeste());
    i.addInstance<UsuarioProvedor>(UsuarioProvedor());
    i.addInstance<ServicoConfigBigchef>(config);
  }
}

void main() {
  late ModuloDetalhesTeste modulo;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    modulo = ModuloDetalhesTeste();
    Modular.init(modulo);
  });
  tearDown(() {
    modulo.servidor.dispose();
    Modular.destroy();
  });

  Future<void> abrir(WidgetTester tester,
      {bool fecharDireto = false,
      TipoCardapio tipo = TipoCardapio.comanda}) async {
    tester.view.physicalSize = const Size(430, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
        home: PaginaDetalhesPedido(
            idComandaPedido: '104',
            tipo: tipo,
            abrirModalFecharDireto: fecharDireto)));
    await tester.pumpAndSettle();
  }

  testWidgets('avisos simultâneos atualizam os detalhes após a leitura em voo',
      (tester) async {
    await abrir(tester);
    final leituras = modulo.servico.leituras;
    final respostaAntiga = Completer<void>();
    modulo.servico.consultaPendente = respostaAntiga;
    await modulo.servidor.onData({'tipo': 'Comanda'});
    await tester.pump(const Duration(milliseconds: 750));
    expect(modulo.servico.leituras, leituras + 1);

    modulo.servico.statusAtendimento = 'Fechamento';
    for (var i = 0; i < 12; i++) {
      await modulo.servidor.onData({'tipo': 'Comanda'});
    }
    expect(modulo.servico.leituras, leituras + 1);
    respostaAntiga.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 750));
    await tester.pumpAndSettle();

    expect(modulo.servico.leituras, leituras + 2);
    expect(find.text('Reabrir'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('falha inicial termina carregamento e permite tentar novamente',
      (tester) async {
    modulo.servico.falhar = true;
    await abrir(tester);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Tentar novamente'), findsWidgets);
    expect(find.byType(SnackBar), findsNothing);
    modulo.servico.falhar = false;
    await tester.tap(find.widgetWithText(OutlinedButton, 'Tentar novamente'));
    await tester.pumpAndSettle();
    expect(find.text('Comanda: 4'), findsOneWidget);
    expect(tester.widget<TempoAberto>(find.byType(TempoAberto)).dataAbertura,
        '2026-09-12T16:00:00');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('primeira abertura prioriza o retrato salvo no aparelho',
      (tester) async {
    await abrir(tester);
    expect(modulo.servico.consultasCachePrimeiro, [true]);
    expect(find.text('Comanda: 4'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'queda do servidor local aguarda recuperação sem exibir tentar novamente',
      (tester) async {
    sqfliteFfiInit();
    final armazenamento = (await tester.runAsync(() async {
      final pasta = await Directory.systemTemp.createTemp('detalhe-offline-');
      final banco = await BancoLocal.abrir(
          factory: databaseFactoryFfi, path: '${pasta.path}/dados.db');
      return (pasta: pasta, banco: banco);
    }))!;
    Sincronizador.instancia =
        _SincronizadorSemConsultaRecente(armazenamento.banco);
    addTearDown(() async {
      Sincronizador.instancia = null;
      await armazenamento.banco.db.close();
      await armazenamento.pasta.delete(recursive: true);
    });

    modulo.servico.falharConexao = true;
    tester.view.physicalSize = const Size(430, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(
        home: PaginaDetalhesPedido(
            idComandaPedido: '104', tipo: TipoCardapio.comanda)));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));

    expect(find.text('Tentar novamente'), findsNothing);
    expect(find.text('Abrindo os dados salvos no aparelho…'), findsOneWidget);
    expect(
        find.text('A tela será atualizada automaticamente.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'falha de atualizacao preserva atendimento sem exibir notificacao',
      (tester) async {
    await abrir(tester);
    expect(find.text('Comanda: 4'), findsOneWidget);

    modulo.servico.falhar = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(find.text('Comanda: 4'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(
        find.text('Não foi possível atualizar o atendimento.'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'fechamento recusado nao tenta imprimir nem acessar dados incompletos',
      (tester) async {
    await abrir(tester, fecharDireto: true);
    await tester.tap(find.widgetWithText(FilledButton, 'Fechar'));
    await tester.pumpAndSettle();
    expect(modulo.servico.fechamentos, 1);
    expect(find.text('Fechamento recusado'), findsOneWidget);
    expect(modulo.servidor.filaImpressao.itens, isEmpty);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('atualizacao nao reabre confirmacao direta cancelada',
      (tester) async {
    await abrir(tester, fecharDireto: true);
    expect(find.byType(Dialog), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(modulo.servico.leituras, 2);
    expect(find.byType(Dialog), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  for (final tipo in [TipoCardapio.comanda, TipoCardapio.mesa]) {
    testWidgets(
        '${tipo.name} imprime a consumacao completa sem alterar a conta',
        (tester) async {
      const titulo = 'Imprimir comprovante de consumação';
      modulo.servico.permitirFechamento = true;
      modulo.servico.produtosCompletos = [
        produtoConsumoTeste('Acai', '32', 'cozinha'),
        produtoConsumoTeste('Agua', '5', 'bar'),
        produtoConsumoTeste('Sorvete', '48', null),
      ];
      await abrir(tester, tipo: tipo);
      final acao = find.text(titulo);
      await tester.scrollUntilVisible(acao, 120);
      expect(
          tester.getTopLeft(acao).dy,
          greaterThan(tester
              .getTopLeft(find.text('Reimprimir comprovante de preparo'))
              .dy));
      final botao =
          tester.widget<ListTile>(find.widgetWithText(ListTile, titulo));
      final pendente = Completer<void>();
      modulo.servidor.impressaoPendente = pendente;
      await tester.tap(acao);
      botao.onTap!();
      expect(modulo.servico.consultasItens, ['Não', 'Sim']);
      modulo.servidor.impressaoPendente = null;
      pendente.complete();
      await tester.pumpAndSettle();

      expect(find.byType(Dialog), findsNothing);
      expect(modulo.servico.fechamentos, 0);
      expect(modulo.servico.statusAtendimento, 'Andamento');
      expect(find.text('Em andamento'), findsOneWidget);
      expect(modulo.servico.consultasItens, ['Não', 'Sim']);
      expect(modulo.servico.consultasSemCache, [false, true]);
      expect(modulo.servico.consultasSincronizarCarrinho.last, isFalse);
      expect(modulo.servidor.mensagens, hasLength(1));
      final reimpressao =
          ImpressaoPendente(modulo.servidor.mensagens.single).dados;
      expect(reimpressao['celularEmpresa'], '(44) 90000-0001');
      expect(reimpressao['cnpjEmpresa'], '12.345.678/0001-90');

      await tester.scrollUntilVisible(find.text('Fechar conta'), 120);
      await tester.tap(find.text('Fechar conta'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Fechar'));
      await tester.pumpAndSettle();
      expect(modulo.servico.fechamentos, 1);
      expect(modulo.servidor.mensagens, hasLength(2));
      final fechamento =
          ImpressaoPendente(modulo.servidor.mensagens.last).dados;
      expect(reimpressao['idRequisicao'], isNot(fechamento['idRequisicao']));
      expect(
        Map.of(reimpressao)
          ..remove('idRequisicao')
          ..remove('permanencia'),
        Map.of(fechamento)
          ..remove('idRequisicao')
          ..remove('permanencia'),
      );

      await tester.ensureVisible(acao);
      await tester.tap(acao);
      await tester.pumpAndSettle();
      expect(modulo.servidor.mensagens, hasLength(3));
      expect(modulo.servico.fechamentos, 1);
      expect(find.text('Em fechamento'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets(
        '${tipo.name} fecha e envia consumo completo ao caixa sem pagamento',
        (tester) async {
      modulo.servico.permitirFechamento = true;
      modulo.servico.produtosCompletos = [
        produtoConsumoTeste('Acai', '32', 'cozinha'),
        produtoConsumoTeste('Agua', '5', 'bar'),
        produtoConsumoTeste('Sorvete', '48', null),
      ];
      await abrir(tester, tipo: tipo);
      await tester.scrollUntilVisible(find.text('Fechar conta'), 120);
      await tester.tap(find.text('Fechar conta'));
      await tester.pumpAndSettle();
      final botao = tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Fechar'));
      botao.onPressed!();
      botao.onPressed!();
      await tester.pumpAndSettle();

      expect(modulo.servico.fechamentos, 1);
      expect(modulo.servico.consultasItens, ['Não', 'Sim', 'Não']);
      expect(modulo.servico.consultasSemCache, [false, true, false]);
      expect(modulo.servidor.mensagens, hasLength(1));
      final dados = ImpressaoPendente(modulo.servidor.mensagens.single).dados;
      expect(dados['tipo'], tipo.nome);
      expect(dados['tipoImpressao'], '2');
      expect(dados['protocoloImpressao'], 2);
      expect(dados.containsKey('nomedopc'), isFalse);
      expect((dados['produtos'] as List).map((item) => item['nome']),
          ['Acai', 'Agua', 'Sorvete']);
      expect(dados['total'], '85.00');
      expect(dados['valortaxadeservico'], '4.00');
      expect(dados['valordesconto'], '5.00');
      expect(dados['valoracrescimo'], '1.00');
      expect(dados['nomelancamento'], isEmpty);
      expect(dados['somaValorHistorico'], '0');
      expect(dados['local'], '${tipo.nome}: 4');
      expect(dados['comanda'], '${tipo.nome}: 4');
      expect(dados['nomeCliente'], 'Cliente teste');
      expect(find.text('Em fechamento'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('${tipo.name} falha na consulta nao fecha nem imprime',
        (tester) async {
      await abrir(tester, tipo: tipo);
      modulo.servico.falhar = true;
      await tester.scrollUntilVisible(find.text('Fechar conta'), 120);
      await tester.tap(find.text('Fechar conta'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Fechar'));
      await tester.pumpAndSettle();
      expect(modulo.servico.fechamentos, 0);
      expect(modulo.servidor.mensagens, isEmpty);
      expect(find.textContaining('Não foi possível fechar a conta'),
          findsOneWidget);
      expect(find.text('Em andamento'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('${tipo.name} nao fecha conta com itens incompletos',
        (tester) async {
      modulo.servico.produtosCompletos = [];
      await abrir(tester, tipo: tipo);
      await tester.scrollUntilVisible(find.text('Fechar conta'), 120);
      await tester.tap(find.text('Fechar conta'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Fechar'));
      await tester.pumpAndSettle();
      expect(modulo.servico.fechamentos, 0);
      expect(modulo.servidor.mensagens, isEmpty);
      expect(find.textContaining('carregar os itens da conta para impressão'),
          findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('${tipo.name} informa falha na fila sem repetir fechamento',
        (tester) async {
      modulo.servico.permitirFechamento = true;
      modulo.servidor.falharImpressao = true;
      await abrir(tester, tipo: tipo);
      await tester.scrollUntilVisible(find.text('Fechar conta'), 120);
      await tester.tap(find.text('Fechar conta'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Fechar'));
      await tester.pumpAndSettle();
      expect(modulo.servico.fechamentos, 1);
      expect(find.text('Em fechamento'), findsOneWidget);
      expect(
          find.textContaining(
              'não foi possível salvar o comprovante de consumo'),
          findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('${tipo.name} conserva impressao se sair durante o fechamento',
        (tester) async {
      final pendente = Completer<({bool sucesso, String mensagem})>();
      modulo.servico.fechamentoPendente = pendente;
      await abrir(tester, tipo: tipo);
      await tester.scrollUntilVisible(find.text('Fechar conta'), 120);
      await tester.tap(find.text('Fechar conta'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Fechar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(modulo.servico.fechamentos, 1);
      expect(modulo.servidor.mensagens, isEmpty);
      await tester.pumpWidget(const SizedBox());
      pendente.complete((sucesso: true, mensagem: 'Conta em fechamento.'));
      await tester.pumpAndSettle();
      expect(modulo.servidor.mensagens, hasLength(1));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        '${tipo.name} consulta a API antes de escolher offline pela ultima sincronizacao',
        (tester) async {
      sqfliteFfiInit();
      final armazenamento = (await tester.runAsync(() async {
        final pasta =
            await Directory.systemTemp.createTemp('recebimento-atual-');
        final banco = await BancoLocal.abrir(
            factory: databaseFactoryFfi, path: '${pasta.path}/dados.db');
        return (pasta: pasta, banco: banco);
      }))!;
      final banco = armazenamento.banco;
      Sincronizador.instancia = _SincronizadorSemConsultaRecente(banco);
      addTearDown(() async {
        Sincronizador.instancia = null;
        await banco.db.close();
        await armazenamento.pasta.delete(recursive: true);
      });
      modulo.config.permitirMesa = 'Sim';
      modulo.config.permitirComanda = 'Sim';
      await abrir(tester, tipo: tipo);
      await tester.scrollUntilVisible(find.text('Finalizar Conta'), 120);
      await tester.tap(find.text('Finalizar Conta'));
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      final pagina = tester.widget<PaginaFinalizarContaAtendimento>(
          find.byType(PaginaFinalizarContaAtendimento));
      expect(pagina.offline, isFalse);
      expect(modulo.servico.consultasItens, ['Não', 'Não', 'Sim']);
      expect(
          find.textContaining('preparar o recebimento offline'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets(
        '${tipo.name} confirma e reimprime os itens completos do preparo',
        (tester) async {
      if (tipo == TipoCardapio.comanda) modulo.servico.nomeMesa = 'Mesa: 2';
      await abrir(tester, tipo: tipo);

      final acao = find.text('Reimprimir comprovante de preparo');
      await tester.ensureVisible(acao);
      await tester.tap(acao);
      await tester.pumpAndSettle();

      expect(
          find.text('Todos os itens atuais da ${tipo.nome.toLowerCase()} '
              'serão enviados novamente para preparo. Deseja continuar?'),
          findsOneWidget);
      expect(modulo.servidor.filaImpressao.itens, isEmpty);

      final dialogo = tester.getRect(find.byType(Dialog));
      final cancelar =
          tester.getRect(find.widgetWithText(TextButton, 'Cancelar'));
      final reimprimir =
          tester.getRect(find.widgetWithText(FilledButton, 'Reimprimir'));
      expect(cancelar.center.dx, greaterThan(dialogo.center.dx));
      expect(dialogo.right - reimprimir.right, lessThanOrEqualTo(64));

      await tester.tap(find.widgetWithText(FilledButton, 'Reimprimir'));
      await tester.pumpAndSettle();

      expect(modulo.servico.consultasItens, ['Não', 'Sim']);
      expect(find.text('Reimpressão do comprovante de preparo solicitada.'),
          findsOneWidget);
      expect(modulo.servidor.mensagens, hasLength(1));
      final impressao =
          ImpressaoPendente(modulo.servidor.mensagens.single).dados;
      expect(impressao['tipo'], tipo.nome);
      expect(impressao['tipoImpressao'], '1');
      expect(impressao['comanda'], 'REIMPRESSÃO - ${tipo.nome}: 4');
      expect(impressao['local'],
          tipo == TipoCardapio.mesa ? 'Mesa: 4' : 'Mesa: 2');
      expect(impressao['numeroPedido'], '30');
      expect(impressao['nomedopc'], 'computador-cozinha');
      final produtoImpresso = (impressao['produtos'] as List).single as Map;
      expect(produtoImpresso['observacao'], 'Sem cebola');
      final grupoBordas =
          (produtoImpresso['opcoesPacotesListaFinal'] as List).single as Map;
      expect(grupoBordas['titulo'], 'Bordas (2)');
      expect(
        (grupoBordas['dados'] as List).map((borda) => borda['nome']),
        ['(1/2) Cheddar', '(1/2) Catupiry'],
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('consumacao sem itens ou com falha na fila preserva a conta',
      (tester) async {
    modulo.servico.produtosCompletos = [];
    await abrir(tester);
    final acao = find.text('Imprimir comprovante de consumação');
    await tester.scrollUntilVisible(acao, 120);
    await tester.tap(acao);
    await tester.pumpAndSettle();
    expect(find.text('Não há itens para imprimir neste atendimento.'),
        findsOneWidget);

    modulo.servico.produtosCompletos = null;
    modulo.servidor.falharImpressao = true;
    await tester.tap(acao);
    await tester.pumpAndSettle();
    expect(find.textContaining('Não foi possível solicitar a impressão'),
        findsOneWidget);
    expect(modulo.servidor.mensagens, isEmpty);
    expect(modulo.servico.fechamentos, 0);
    expect(find.text('Em andamento'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('mostra Finalizar Conta somente para o tipo autorizado',
      (tester) async {
    modulo.config.permitirMesa = 'Sim';
    modulo.config.permitirComanda = 'Não';

    await abrir(tester, tipo: TipoCardapio.comanda);
    await tester.scrollUntilVisible(find.text('Fechar conta'), 120);
    expect(find.text('Finalizar Conta'), findsNothing);
    await tester.pumpWidget(const SizedBox());

    await abrir(tester, tipo: TipoCardapio.mesa);
    await tester.scrollUntilVisible(find.text('Finalizar Conta'), 120);
    expect(find.text('Finalizar Conta'), findsOneWidget);
    expect(find.text('Receba por pessoa, por produto ou em várias formas.'),
        findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
