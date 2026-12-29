import 'dart:async';

import 'package:app/src/modulos/finalizar_pagamento/modelos/banco_pix_modelo.dart';
import 'package:app/src/modulos/finalizar_pagamento/paginas/widgets/cartao_mercado_pago.dart';
import 'package:app/src/modulos/finalizar_pagamento/paginas/widgets/cobranca_c6.dart';
import 'package:app/src/modulos/finalizar_pagamento/servicos/servico_c6.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../suporte/captura_tela.dart';

const _codigo = '000201010212BR.TESTE.ESTE.CODIGO.NAO.GERA.PAGAMENTO.'
    '123456789012345678901234567890123456789012345678901234567890'
    '123456789012345678901234567890123456789012345678901234567890'
    '123456789012345678901234567890123456789012345678901234567890';

class _Cobranca extends Fake implements ServicoC6 {
  _Cobranca(int tipo) : forma = BancoPixModelo(id: '1000440', nome: 'Banco', tipoBancoPix: tipo);

  @override
  final BancoPixModelo forma;
  @override
  bool get pix => forma.tipoBancoPix != 8;
  @override
  int get centavos => 499;
  @override
  String get titulo => 'Delivery #364';
  final resposta = Completer<Map<String, dynamic>>();
  int consultas = 0;

  @override
  Future<Map<String, dynamic>> acompanhar({bool trocar = false, int parcelas = 0}) {
    consultas++;
    return resposta.future;
  }

  void liberar({int? segundos}) => resposta.complete({
        'status': 'pending',
        'codigo': pix ? _codigo : 'https://example.org/',
        if (!pix) 'parcelas': 2,
        if (segundos != null) ...{
          'agora': 500,
          'vence_em': 500 + segundos,
          'prazo_estimado': forma.tipoBancoPix == 7,
        },
      });
}

Future<void> _mostrar(
  WidgetTester t,
  Widget pagina, {
  Size tamanho = const Size(390, 844),
  double escala = 1,
  bool escuro = false,
  bool reduzirMovimento = false,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = tamanho;
  addTearDown(t.view.reset);
  await t.pumpWidget(RepaintBoundary(
      key: const ValueKey('captura'),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(
              seedColor: Colors.deepPurple,
              brightness: escuro ? Brightness.dark : Brightness.light),
          appBarTheme: const AppBarThemeData(actionsPadding: EdgeInsets.only(right: 60)),
        ),
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(escala), disableAnimations: reduzirMovimento),
            child: child!),
        home: pagina,
      )));
}

PaginaCobrancaC6 _pagina(_Cobranca banco) =>
    PaginaCobrancaC6(cobranca: banco, historico: RecebimentoC6());

void main() {
  setUpAll(carregarFontesDeTeste);

  for (final tipo in [5, 7]) {
    testWidgets('Pix $tipo aguarda o QR e permite conferir e copiar sem nova cobrança', (t) async {
      final banco = _Cobranca(tipo);
      final mensageiro = t.binding.defaultBinaryMessenger;
      String? copia;
      mensageiro.setMockMethodCallHandler(SystemChannels.platform, (chamada) async {
        if (chamada.method == 'Clipboard.setData') copia = chamada.arguments['text'];
        return null;
      });
      addTearDown(() => mensageiro.setMockMethodCallHandler(SystemChannels.platform, null));
      await _mostrar(t, _pagina(banco));
      await t.pump(const Duration(milliseconds: 920));
      expect(find.text('Gerando seu Pix…'), findsOneWidget);
      expect(find.byType(QrImageView), findsNothing);
      expect(find.text('Tempo restante'), findsNothing);
      expect(find.text('Copiar Pix'), findsNothing);
      await capturarTela(t, 'pagamento_pix_${tipo}_gerando');
      banco.liberar(segundos: 1785);
      await t.pumpAndSettle();
      expect(find.text('Gerando seu Pix…'), findsNothing);
      expect(find.text('Aguardando pagamento'), findsOneWidget);
      expect(find.text(tipo == 7 ? '≈ 29:45' : '29:45'), findsOneWidget);
      expect(find.byType(QrImageView), findsOneWidget);
      await capturarTela(t, 'pagamento_pix_${tipo}_pronto');
      await t.ensureVisible(find.text('Copiar Pix'));
      await t.tap(find.text('Copiar Pix'));
      await t.pumpAndSettle();
      expect(copia, _codigo);
      expect(find.text('Pix copiado!'), findsOneWidget);
      await t.ensureVisible(find.text('Ver código Pix'));
      await t.tap(find.text('Ver código Pix'));
      await t.pumpAndSettle();
      expect(t.widget<SelectableText>(find.byType(SelectableText)).data, _codigo);
      expect(banco.consultas, 1);
      await t.pump(const Duration(milliseconds: 3500));
      expect(find.text('Copiar Pix'), findsOneWidget);
      final antesDeAtualizar = banco.consultas;
      await t.tap(find.byTooltip('Atualizar pagamento'));
      await t.pumpAndSettle();
      expect(banco.consultas, antesDeAtualizar + 1);
      expect(find.byType(SelectableText), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('Pix vencido remove o código, a cópia manual e o envio', (t) async {
    final banco = _Cobranca(7)..liberar(segundos: 2);
    final mensageiro = t.binding.defaultBinaryMessenger;
    mensageiro.setMockMethodCallHandler(SystemChannels.platform, (chamada) async {
      if (chamada.method == 'Clipboard.setData') throw PlatformException(code: 'indisponivel');
      return null;
    });
    addTearDown(() => mensageiro.setMockMethodCallHandler(SystemChannels.platform, null));
    await _mostrar(t, _pagina(banco));
    await t.pumpAndSettle();
    await t.tap(find.text('Copiar Pix'));
    await t.pumpAndSettle();
    expect(find.byType(SelectableText), findsOneWidget);
    expect(find.textContaining('Selecione o código'), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
    expect(find.text('Prazo encerrado'), findsOneWidget);
    expect(find.byType(SelectableText), findsNothing);
    expect(find.byType(QrImageView), findsNothing);
    expect(find.text('Enviar Pix pelo WhatsApp'), findsNothing);
    expect(find.text('Copiar Pix'), findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Relógio atualiza sem recriar o QR nem perder a seleção', (t) async {
    final banco = _Cobranca(5)..liberar(segundos: 90);
    await _mostrar(t, _pagina(banco));
    await t.pump();
    await t.ensureVisible(find.text('Ver código Pix'));
    await t.tap(find.text('Ver código Pix'));
    await t.pump();
    expect(find.text('01:30'), findsOneWidget);
    final imagem = t.widget<QrImageView>(find.byType(QrImageView));
    final selecao = t.state(find.byType(SelectableText));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('01:29'), findsOneWidget);
    expect(t.widget<QrImageView>(find.byType(QrImageView)), same(imagem));
    expect(t.state(find.byType(SelectableText)), same(selecao));
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Crédito C6 exibe parcelas e o link do banco sem ações de Pix', (t) async {
    final banco = _Cobranca(8)..liberar();
    await _mostrar(t, _pagina(banco));
    await t.pumpAndSettle();
    expect(find.text('Crédito · C6 Pay'), findsOneWidget);
    expect(find.text('Abrir C6 Pay'), findsOneWidget);
    expect(find.text('Copiar Pix'), findsNothing);
    expect(find.text('Tempo restante'), findsNothing);
    await capturarTela(t, 'pagamento_cartao_c6');
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Os campos seguros do cartão continuam montados ao abrir o teclado', (t) async {
    await _mostrar(
        t,
        CartaoMercadoPago(
            titulo: 'Mesa 10',
            centavos: 3450,
            consultar: (_) async => {
                  'status': 'cartao',
                  'ambiente': 'sandbox',
                  'cards': [],
                  'publicKey': 'teste',
                }),
        tamanho: const Size(320, 568),
        escala: 1.6);
    await t.pump();
    final campos = find.byType(CamposCartaoMercadoPago);
    final estado = t.state(campos);
    t.view.viewInsets = const FakeViewPadding(bottom: 290);
    await t.pump();
    expect(t.state(campos), same(estado));
    expect(t.getSize(campos).height, greaterThan(100));
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
  });

  for (final tamanho in [
    const Size(320, 568),
    const Size(640, 360),
    const Size(820, 1180),
    const Size(1280, 720),
  ]) {
    final nome = '${tamanho.width.toInt()}x${tamanho.height.toInt()}';
    testWidgets('Pix e C6 Pay em $nome sem movimento e com fonte ampliada', (t) async {
      for (final tipo in [7, 8]) {
        final banco = _Cobranca(tipo);
        await _mostrar(t, _pagina(banco),
            tamanho: tamanho,
            reduzirMovimento: true,
            escala: tipo == 7 ? 1 : 1.6,
            escuro: tipo == 8);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        banco.liberar(segundos: banco.pix ? 1785 : null);
        await t.pumpAndSettle();
        final qr = find.byType(QrImageView);
        expect(qr, findsOneWidget);
        expect(t.getSize(qr).width, t.getSize(qr).height);
        if (!banco.pix) {
          expect(find.textContaining('2x de aprox.'), findsOneWidget);
          expect(find.text('Ver código Pix'), findsNothing);
        }
        await capturarTela(t, 'pagamento_${tipo}_$nome');
        final botao = find.text(banco.pix ? 'Copiar Pix' : 'Abrir C6 Pay');
        await t.ensureVisible(botao);
        expect(botao.hitTestable(), findsOneWidget);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
      }
    });
  }

  testWidgets('Crédito MP diferencia a confirmação no banco e a recusa', (t) async {
    var consultas = 0;
    await _mostrar(
        t,
        CartaoMercadoPago(
            titulo: 'Mesa 10',
            centavos: 3450,
            consultar: (dados) async {
              expect(dados, isEmpty);
              return ++consultas == 1
                  ? {'status': 'pending', 'challengeUrl': 'https://example.org/'}
                  : {'status': 'rejected', 'mensagem': 'Cartão recusado.'};
            }),
        tamanho: const Size(320, 568));
    await t.pumpAndSettle();
    expect(find.text('Confirmar no banco'), findsOneWidget);
    expect(find.text('Cancelar cobrança'), findsOneWidget);
    await capturarTela(t, 'pagamento_cartao_confirmacao');
    await t.ensureVisible(find.text('Consultar'));
    await t.tap(find.text('Consultar'));
    await t.pumpAndSettle();
    expect(find.text('Cartão recusado.'), findsOneWidget);
    expect(find.text('Voltar ao pagamento'), findsOneWidget);
    expect(find.text('Confirmar no banco'), findsNothing);
    await t.pump(const Duration(seconds: 6));
    expect(consultas, 2);
  });
}
