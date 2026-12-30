import 'dart:async';

import 'package:app/src/essencial/api/dio_cliente.dart';
import 'package:app/src/essencial/provedores/usuario/usuario_modelo.dart';
import 'package:app/src/essencial/provedores/usuario/usuario_provedor.dart';
import 'package:app/src/modulos/finalizar_pagamento/modelos/banco_pix_modelo.dart';
import 'package:app/src/modulos/finalizar_pagamento/modelos/bancos_ativos_pdv_modelo.dart';
import 'package:app/src/modulos/finalizar_pagamento/paginas/widgets/cartao_mercado_pago.dart';
import 'package:app/src/modulos/finalizar_pagamento/paginas/widgets/cobranca_c6.dart';
import 'package:app/src/modulos/finalizar_pagamento/servicos/servico_c6.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';

class _Api extends Fake implements DioCliente {
  @override
  final Dio cliente = Dio();
}

class _Sessao extends Fake implements UsuarioProvedor {
  @override
  String tokenC6 = 'sessao-simulada';
  @override
  final usuario = UsuarioModelo(id: '3', empresa: '33');
}

class _Banco extends Fake implements ServicoC6 {
  @override
  var forma =
      BancoPixModelo(id: '1000438', nome: 'Pix C6 Bank', tipoBancoPix: 7);
  @override
  int get centavos => 3000;
  @override
  String get titulo => 'Comanda 5';
  @override
  String origem = 'comandas';
  @override
  bool get pix => forma.tipoBancoPix == 7;
  final impressao = Completer<void>();
  final enviados = <String>[];
  bool confirmarEnvio = true;
  bool aprovado = false;
  bool perderRespostaTroca = false;
  int consultas = 0;
  int trocas = 0;
  final planos = <int>[];
  @override
  Future<Map<String, dynamic>> acompanhar(
      {bool trocar = false, int parcelas = 0}) async {
    consultas++;
    if (!pix) {
      planos.add(parcelas);
      return parcelas == 0
          ? {
              'status': 'parcelas',
              'max_parcelas': 2,
              'parcela_minima_centavos': 1250
            }
          : {
              'status': 'rejected',
              'parcelas': parcelas,
              'mensagem': 'C6 Pay (HTTP 401)'
            };
    }
    if (trocar) {
      trocas++;
      if (perderRespostaTroca) throw TimeoutException('Sem resposta');
    }
    return {
      'status': aprovado
          ? 'approved'
          : trocar
              ? 'rejected'
              : 'pending',
      'codigo': '000201010212BR.TESTE6304',
      'ambiente': 'sandbox',
      'agora': 500,
      'vence_em': 2300
    };
  }

  @override
  Future<void> imprimir(int? vencimento, bool Function() ativa) async {
    expect(vencimento, 2300);
    await impressao.future;
  }

  @override
  Future<Map<String, dynamic>> whatsapp(String destino,
      [String? celular]) async {
    if (destino == 'consultar') return {'nome': 'Cliente', 'celular': ''};
    expect(destino, 'outro');
    enviados.add(celular!);
    return {'enviado': confirmarEnvio};
  }
}

Future<void> _abrir(
    WidgetTester tester, _Banco banco, ValueChanged<bool?> retorno, {Future<void> Function()? adiar}) async {
  await tester.pumpWidget(MaterialApp(
      home: Builder(
          builder: (context) => Scaffold(
              body: TextButton(
                  onPressed: () async => retorno(await Navigator.of(context)
                      .push<bool>(MaterialPageRoute(
                          builder: (_) => PaginaCobrancaC6(
                              cobranca: banco, historico: RecebimentoC6(), adiar: adiar)))),
                  child: const Text('Pagar'))))));
  await tester.tap(find.text('Pagar'));
  await tester.pumpAndSettle();
  expect(find.byType(QrImageView), banco.pix ? findsOneWidget : findsNothing);
}

void main() {
  testWidgets('Delivery permite outra venda e não cancela o Pix', (t) async {
    final banco = _Banco()..origem = 'delivery';
    var aguardando = false;
    bool? resultado = true;
    await _abrir(t,banco,(v)=>resultado=v,adiar:() async { aguardando = true; });
    final botao = find.text('Continuar outra venda');
    await t.ensureVisible(botao);
    await t.tap(botao);
    await t.pumpAndSettle();
    expect(aguardando, isTrue);
    expect(resultado,isNull);
    expect(banco.trocas,0);
  });

  testWidgets('Voltar na comanda conserva o Pix e não libera outra venda', (t) async {
    final banco = _Banco();
    await _abrir(t,banco,(_){});
    expect(find.text('Continuar outra venda'),findsNothing);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(banco.trocas,0);
    expect(find.text('Pagar'), findsOneWidget);
  });
  testWidgets(
      'Crédito MP exige o cartão e um novo token após salvar. Só aprovação libera a baixa',
      (tester) async {
    final api = _Api();
    final sessao = _Sessao();
    final rotasCartao = <String>[];
    final chamadas = <Map>[];
    Map<String, String>? comprovante;
    api.cliente.interceptors.add(InterceptorsWrapper(onRequest: (op, handler) {
      final dados = op.data as Map;
      chamadas.add(dados);
      rotasCartao.add(op.path);
      handler.resolve(Response(requestOptions: op, data: {
        'sucesso': true,
        'tipo': 6,
        'ambiente': 'sandbox',
        'centavos': 400,
        'referencia': dados['referencia'],
        'status': [
          'cartao',
          'salvo',
          'pending',
          'approved'
        ][chamadas.length - 1],
        if (chamadas.length == 1) ...{
          'cards': [],
          'publicKey': 'publica',
          'canSave': true,
          'maxInstallments': 3
        },
        if (chamadas.length == 2)
          'linkedCard': {'id': 7, 'mercadoPagoCardId': 'c-7'},
      }));
    }));
    final fluxo = RecebimentoC6();
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => Scaffold(
                body: TextButton(
                    onPressed: () async {
                      comprovante = await fluxo.receber(context,
                          dio: api,
                          origem: 'delivery',
                          pedido: '359',
                          sessao: sessao,
                          cliente: '2',
                          forma: BancoPixModelo(
                              id: '1000441',
                              nome: 'Crédito MP',
                              tipoBancoPix: 6),
                          titulo: 'Delivery 359',
                          centavos: 400);
                    },
                    child: const Text('Receber'))))));
    await tester.tap(find.text('Receber'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(comprovante, isNull);
    expect(chamadas.single.containsKey('cartao'), isFalse);
    expect(find.byType(QrImageView), findsNothing);
    final campos = tester
        .widget<CamposCartaoMercadoPago>(find.byType(CamposCartaoMercadoPago));
    expect(campos.config['canSave'], isTrue);
    Map<String, dynamic>? salvo;
    campos.enviar({
      'saveCardConsent': true,
      'payment': {'token': 'vinculo-teste'}
    }).then((v) => salvo = v);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(salvo?['id'], 7);
    expect(comprovante, isNull);
    campos.enviar({
      'payment': {'token': 'pagamento-teste', 'linkedCardId': 7}
    });
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(chamadas.length, 3);
    expect(comprovante, isNull);
    expect(find.textContaining('Aguardando aprovação'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(chamadas.length, 4);
    expect(rotasCartao,
        everyElement(endsWith('integracoes/mercado_pago_cartao.php')));
    for (final chamada in chamadas) {
      expect(chamada['tipo'], 6);
      expect(chamada['forma'].toString(), '441');
      expect(chamada['centavos'], 400);
    }
    expect(chamadas.last.containsKey('cartao'), isFalse);
    expect(chamadas.map((c) => c['referencia']).toSet().length, 1);
    expect(comprovante, {'441': chamadas.first['referencia']});
  });

  testWidgets('Cartão seleciona parcelas e informa a recusa sem repetir o POST',
      (t) async {
    final banco = _Banco()
      ..forma = BancoPixModelo(id: '1000439', nome: 'Crédito', tipoBancoPix: 8);
    bool? resultado;
    await _abrir(t, banco, (valor) => resultado = valor);
    await t.pump(const Duration(seconds: 12));
    expect(banco.planos, [0]);
    await t.tap(find.text('1x · Crédito à vista').last);
    await t.pumpAndSettle();
    await t.tap(find.textContaining('2x de').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Gerar link C6 Pay'));
    await t.pumpAndSettle();
    expect(find.textContaining('HTTP 401'), findsOneWidget);
    await t.pump(const Duration(seconds: 12));
    expect(banco.planos, [0, 2]);
    await t.tap(find.text('Voltar'));
    await t.pumpAndSettle();
    expect(resultado, false);
  });

  test('Mercado Pago conserva a taxa ao usar o código de recorrência', () {
    final bancos = BancosAtivosPdvModelo.fromMap({
      'ativoBancoOpcao2': 'Sim',
      'nomeBancoOpcao2': 'Pix MP',
      'formasRecebimento': [
        {
          'id': '440',
          'ativo': 'Sim',
          'nome': 'Pix MP',
          'registro': '2',
          'tipoBancoPix': 5,
          'taxaConveniencia': {'modo': 'percentual', 'valor': 250},
        },
      ],
    });
    final normal = bancos.paraFinalizar().single;
    final recorrente = bancos.paraFinalizar(recorrente: true).single;
    expect(normal.id, '1000440');
    expect(recorrente.id, '6');
    for (final forma in [normal, recorrente]) {
      expect(forma.exigeCobranca, isTrue);
      expect(forma.exigeC6, isFalse);
      expect(forma.permiteEnviarChavePix, isFalse);
      expect(BancoPixModelo.fromMap(forma.toMap()).idCadastro, 440);
    }
    expect(bancos.paraFinalizar(offline: true), isEmpty);
    expect(bancos.paraFinalizar(offline: true, recorrente: true), isEmpty);
    expect(normal.taxaCliente(1020), 26);
    expect(recorrente.taxaCliente(1020), 26);
  });

  test(
      'C6 só por ID, sem confundir com o código posicional 7, recorrência ou venda local',
      () {
    final bancos = BancosAtivosPdvModelo.fromMap({
      'ativoBancoPix': 'Sim',
      'nomeBancoPix': 'C6',
      'formasRecebimento': [
        {
          'id': '438',
          'ativo': 'Sim',
          'nome': 'Pix',
          'registro': 1,
          'tipoBancoPix': 7
        },
        {
          'id': '439',
          'ativo': 'Sim',
          'nome': 'Crédito',
          'registro': 2,
          'tipoBancoPix': '8'
        },
        {
          'id': '440',
          'ativo': 'Sim',
          'nome': 'Manual',
          'registro': 3,
          'tipoBancoPix': '1'
        },
        {'id': '441', 'ativo': 'Não', 'nome': 'Inativa', 'tipoBancoPix': 7},
      ]
    });
    expect(
        bancos.paraFinalizar().where((f) => f.exigeC6).map((f) => f.idCadastro),
        [438, 439]);
    expect(bancos.paraFinalizar(offline: true).single.nome, 'Manual');
    expect(bancos.paraFinalizar(recorrente: true), isEmpty);
    expect(bancos.opcoesAdicionais().values, ['Manual']);
    expect(BancoPixModelo(id: '7', nome: 'Pix').exigeC6, isFalse);
  });

  testWidgets(
      'WhatsApp funciona durante impressão, aplica máscara e só registra o envio confirmado',
      (tester) async {
    final banco = _Banco()..confirmarEnvio = false;
    await _abrir(tester, banco, (_) {});
    await tester.tap(find.text('Imprimir QR Code'));
    await tester.pump();
    expect(find.text('Imprimindo…'), findsOneWidget);
    await tester.tap(find.text('Enviar Pix pelo WhatsApp'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '+55 (44) 99999-0001');
    await tester.pumpAndSettle();
    expect(find.text('(44) 99999-0001'), findsOneWidget);
    await tester.tap(find.text('Enviar Pix'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Envio não confirmado'), findsOneWidget);
    banco.confirmarEnvio = true;
    await tester.tap(find.text('Enviar Pix'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(banco.enviados, ['44999990001', '44999990001']);
    expect(find.text('Reenviar Pix pelo WhatsApp'), findsOneWidget);
    expect(find.text('Imprimindo…'), findsOneWidget);
    banco.impressao.complete();
    await tester.pumpAndSettle();
    expect(find.text('Reimprimir QR Code'), findsOneWidget);
    expect(find.text('Reenviar Pix pelo WhatsApp'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'confirmação automática durante o envio fecha apenas a cobrança e seu diálogo',
      (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final banco = _Banco();
    final retornos = <bool?>[];
    await _abrir(tester, banco, retornos.add);
    await tester.ensureVisible(find.text('Enviar Pix pelo WhatsApp'));
    await tester.tap(find.text('Enviar Pix pelo WhatsApp'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    banco.aprovado = true;
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(retornos, [true]);
    expect(find.text('Pagar'), findsOneWidget);
    expect(banco.consultas, 2);
  });

  testWidgets('troca sem resposta oculta o Pix e consulta sem repetir a troca',
      (tester) async {
    final banco = _Banco()..perderRespostaTroca = true;
    final retornos = <bool?>[];
    await _abrir(tester, banco, retornos.add);
    await tester.ensureVisible(find.text('Cancelar Pix'));
    await tester.tap(find.text('Cancelar Pix'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(QrImageView), findsNothing);
    expect(find.textContaining('Sem confirmação do C6'), findsOneWidget);
    expect(retornos, isEmpty);
    banco.aprovado = true;
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(retornos, [true]);
    expect(banco.trocas, 1);
    expect(banco.consultas, 3);
  });

  for (final pago in [true, false]) {
    testWidgets('consulta o banco antes da troca, pagamento aprovado = $pago',
        (tester) async {
      final banco = _Banco();
      final retornos = <bool?>[];
      await _abrir(tester, banco, retornos.add);
      banco.aprovado = pago;
      await tester.ensureVisible(find.text('Cancelar Pix'));
      await tester.tap(find.text('Cancelar Pix'));
      await tester.pumpAndSettle();
      expect(retornos, [pago]);
      expect(banco.consultas, 2);
    });
  }

  for (final tipo in [5, 7, 8]) {
    testWidgets('só libera o comprovante do tipo $tipo após a confirmação',
        (tester) async {
      final api = _Api();
      final sessao = _Sessao();
      final cobranca = RecebimentoC6();
      final forma = BancoPixModelo(
          id: '1000438',
          nome: tipo == 5 ? 'Pix - MP' : 'C6',
          tipoBancoPix: tipo);
      Map<String, String>? comprovantes;
      final refs = <String>[];
      api.cliente.interceptors
          .add(InterceptorsWrapper(onRequest: (op, handler) {
        final dados = op.data as Map;
        expect(
            op.path,
            tipo == 5
                ? 'integracoes/mercado_pago_pix.php'
                : 'integracoes/c6_cobrar.php');
        expect(dados['tipo'], tipo);
        expect(dados.containsKey('pagador'), isFalse);
        refs.add(dados['referencia']);
        handler.resolve(Response(requestOptions: op, data: {
          'sucesso': true,
          'status': refs.length == 1 ? 'pending' : 'approved',
          'codigo':
              tipo != 8 ? '000201010212BR.TESTE6304' : 'https://example.org/',
          'ambiente': 'sandbox',
          'tipo': tipo,
          'referencia': dados['referencia'],
          'centavos': 3012,
        }));
      }));
      await tester.pumpWidget(MaterialApp(
          home: Builder(
              builder: (context) => Scaffold(
                  body: TextButton(
                      onPressed: () async {
                        comprovantes = await cobranca.receber(context,
                            dio: api,
                            sessao: sessao,
                            forma: forma,
                            titulo: 'Mesa 1',
                            origem: 'mesas',
                            pedido: '32',
                            centavos: 3012);
                      },
                      child: const Text('Pagar'))))));
      await tester.tap(find.text('Pagar'));
      await tester.pumpAndSettle();
      expect(find.byType(QrImageView), findsOneWidget);
      expect(find.text('Enviar Pix pelo WhatsApp'),
          tipo != 8 ? findsOneWidget : findsNothing);
      if (tipo == 5) {
        expect(find.text('Pix · Mercado Pago'), findsOneWidget);
        expect(find.byType(TextFormField), findsNothing);
        expect(find.text('Gerar Pix'), findsNothing);
      }
      expect(
          find.text(tipo != 8 ? 'Copiar Pix' : 'Abrir C6 Pay'), findsOneWidget);
      expect(comprovantes, isNull);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(refs.length, 2);
      expect(refs.first, refs.last);
      expect(comprovantes, {'438': refs.last});
    });
  }

  for (final origem in ['mesas', 'comandas', 'balcao', 'delivery']) {
    for (final tipo in [5, 6, 7, 8]) {
      test(
          'preserva referência, valor e forma no $origem tipo $tipo e rejeita confirmação divergente',
          () async {
        final api = _Api();
        final sessao = _Sessao();
        final cobranca = ServicoC6(
            dio: api,
            sessao: sessao,
            forma: BancoPixModelo(
                id: '1000438', nome: 'Banco', tipoBancoPix: tipo),
            titulo: 'Conta',
            centavos: 3000,
            origem: origem,
            pedido: 17,
            cliente: '4');
        Future<Map<String, dynamic>> consultar() =>
            tipo == 6 ? cobranca.consultarCartao({}) : cobranca.acompanhar();
        final chamadas = <Map>[];
        api.cliente.interceptors
            .add(InterceptorsWrapper(onRequest: (op, handler) {
          final dados = op.data as Map;
          expect(
              op.path,
              switch (tipo) {
                5 => 'integracoes/mercado_pago_pix.php',
                6 => 'integracoes/mercado_pago_cartao.php',
                _ => 'integracoes/c6_cobrar.php',
              });
          expect(dados['tipo'], tipo);
          expect(dados['pedido'], 17);
          chamadas.add(dados);
          handler.resolve(Response(requestOptions: op, data: {
            'sucesso': true,
            'status': 'approved',
            'ambiente': 'sandbox',
            'tipo': tipo,
            'referencia': dados['referencia'],
            'centavos': chamadas.length == 1 ? 3001 : 3000
          }));
        }));
        await expectLater(consultar(), throwsStateError);
        expect((await consultar())['status'], 'approved');
        expect(chamadas[0]['forma'], 438);
        expect(chamadas[0]['origem'], origem);
        expect(chamadas[0]['centavos'], 3000);
        expect(chamadas[0]['referencia'], matches(RegExp('^[a-f0-9]{32}\$')));
        expect(chamadas[0], chamadas[1]);
        sessao.tokenC6 = '';
        await expectLater(consultar(), throwsStateError);
        expect(chamadas, hasLength(2));
      });
    }
  }
}
