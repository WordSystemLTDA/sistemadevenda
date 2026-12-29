import 'dart:convert';

import 'package:app/src/app_widget.dart' as app;
import 'package:app/src/modulos/balcao/modelos/informacoes_retorno_modelo.dart';
import 'package:app/src/modulos/balcao/modelos/modelo_lista_financeiro_venda.dart';
import 'package:app/src/modulos/balcao/modelos/modelo_vendas_balcao.dart';
import 'package:app/src/modulos/balcao/modelos/retorno_listar_por_id_balcao.dart';
import 'package:app/src/modulos/balcao/provedores/provedor_balcao.dart';
import 'package:app/src/modulos/balcao/servicos/servico_balcao.dart';
import 'package:app/src/modulos/cardapio/paginas/pagina_cardapio.dart';
import 'package:app/src/modulos/finalizar_pagamento/paginas/pagina_finalizar_forma_pagamento.dart';
import 'package:app/src/modulos/finalizar_pagamento/paginas/pagina_parcelamento.dart';
import 'package:app/src/modulos/finalizar_pagamento/provedores/provedor_finalizar_pagamento.dart';
import 'package:app/src/modulos/finalizar_pagamento/servicos/servico_finalizar_pagamento.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../essencial/utils/impressao_preparo_test.dart' show produto;
import '../cardapio/finalizacao_carrinhos_test.dart';

class _InformacoesTeste extends Fake implements InformacoesRetornoModelo {
  _InformacoesTeste(this.tipodeentrega);

  @override
  String get valorentrega => '0';
  @override
  String get subtotal => '10.00';
  @override
  String get valordodesconto => '2.50';
  @override
  String get acrescimo => '0';
  @override
  String get codigoCupom => 'QUINTA16';
  @override
  String get descontoCupom => '2.50';
  @override
  String get docempresa => '12.345.678/0001-90';
  @override
  String get celularempresa => '(44) 90000-0001';
  @override
  String get celularcliente => '(44) 90000-0002';
  @override
  String get enderecoempresa => '';
  @override
  final String tipodeentrega;
  @override
  String get nomeCliente => 'Cliente teste';
}

class _BalcaoTeste extends Fake implements ServicoBalcao {
  bool falharFinanceiro = false;
  late final String tipoNaLista;
  late final String tipoNoPedido;

  @override
  Future<List<ModeloVendasBalcao>> listar(
          int pagina,
          int linhasPorPagina,
          String pesquisa,
          String dataInicio,
          String dataFim,
          String hora) async =>
      [
        ModeloVendasBalcao(
          id: '138',
          nomecliente: 'Cliente teste',
          numeropedido: '0',
          quantidadeProdutos: '1',
          pagamento: 'Dinheiro',
          subtotal: '10.00',
          status: 'Finalizado',
          nomeusuariocompleto: 'Garcom',
          nomeusuario: 'Garcom',
          dataHora: DateTime.now().toIso8601String(),
          valorTotalF: '10.00',
          tamanhoLista: 1,
          idtipodeentrega: tipoNaLista,
          tipodeentrega: '',
          nomeEmpresa: 'Restaurante teste',
        ),
      ];

  @override
  Future<RetornoListarPorIdBalcao> listarPorId(String idVenda) async =>
      RetornoListarPorIdBalcao(
        produtos: [produto(computador: 'Bar')],
        informacoes: _InformacoesTeste(tipoNoPedido),
      );

  @override
  Future<List<Modelolistafinanceirovenda>> listarFinanceiroVenda(
      String idVenda) async {
    if (falharFinanceiro) throw StateError('Rede caiu após o pagamento');
    return [
      Modelolistafinanceirovenda(
        descricaoMov: '',
        documentoMov: '',
        entradaMov: 'Dinheiro',
        vencimentoMovF: '',
        valorMovF: '10,00',
        statusMov: 'Recebido',
      ),
    ];
  }
}

class _ModuloTeste extends ModuloFinalizacaoTeste {
  final servicoBalcao = _BalcaoTeste();
  late final balcao = ProvedorBalcao(servicoBalcao);

  @override
  void binds(Injector i) {
    super.binds(i);
    i.addInstance<ProvedorBalcao>(balcao);
    i.addInstance<ServicoBalcao>(servicoBalcao);
    i.addInstance<ServicoFinalizarPagamento>(
        ServicoFinalizarPagamento(api, usuario));
  }
}

void main() {
  for (final parcelado in [false, true]) {
    for (final (preparoUnido, falha) in [
      (false, false),
      (true, false),
      (true, true)
    ]) {
      testWidgets(
          falha
              ? 'balcão ${parcelado ? 'parcelado' : 'à vista'} não repete pagamento quando a rede cai antes do comprovante'
              : 'balcão ${parcelado ? 'parcelado' : 'à vista'} imprime sem número com preparo ${preparoUnido ? 'unido' : 'separado'}',
          (tester) async {
        SharedPreferences.setMockInitialValues({
          'conexao': jsonEncode(
              {'tipoConexao': 'local', 'servidor': 'Cozinha', 'porta': '9980'})
        });
        tester.view.physicalSize = const Size(800, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final modulo = _ModuloTeste();
        modulo.servicoBalcao.falharFinanceiro = falha;
        var pagamentos = 0;
        modulo.api.cliente.interceptors.insert(0,
            InterceptorsWrapper(onRequest: (options, handler) {
          Object? dados;
          if (options.path.endsWith('balcao/pagar_pedido.php')) {
            pagamentos++;
            dados = {
              'sucesso': true,
              'mensagem': 'Ok',
              'idVenda': '138',
              'numeroPedido': '0',
            };
          } else if (options.path.contains('config_bigchef/listar.php')) {
            dados = {
              'imprimirpreparocomprovanteconsumacao':
                  preparoUnido ? 'Sim' : 'Não'
            };
          }
          if (dados != null) {
            handler.resolve(Response(requestOptions: options, data: dados));
          } else {
            handler.next(options);
          }
        }));
        app.usuarioProvedor = modulo.usuario;
        Modular.init(modulo);
        var encerrado = false;
        void encerrar() {
          if (encerrado) return;
          modulo.servidor.dispose();
          modulo.balcao.dispose();
          encerrado = true;
        }

        addTearDown(() {
          encerrar();
          modulo.carrinho.dispose();
          modulo.recorrentes.dispose();
          modulo.cardapio.dispose();
          modulo.usuario.dispose();
          modulo.api.cliente.close();
          Modular.destroy();
        });
        await modulo.selecionar('138', tipo: TipoCardapio.balcao);
        modulo.cardapio.tipo = TipoCardapio.balcao;
        final tipoEntrega = preparoUnido ? '3' : '2';
        modulo.cardapio.tipodeentrega = tipoEntrega;
        modulo.servicoBalcao.tipoNaLista = parcelado ? '0' : tipoEntrega;
        modulo.servicoBalcao.tipoNoPedido =
            parcelado || preparoUnido ? '' : tipoEntrega;
        await modulo.adicionar('Produto balcão', '1010');
        Modular.get<ProvedorFinalizarPagamento>().idVenda = '138';

        final Widget pagina = parcelado
            ? const PaginaParcelamento(
                idVenda: '138',
                valor: 10,
                acrescimo: '0',
                desconto: '0',
                descontoPercentual: '0',
                totalPedido: '10.00',
                totalReceber: '10.00',
                valorFalta: '0',
                valorTroco: '0',
                pagamentoselecionado: '2',
              )
            : const PaginaFinalizarFormaPagamento(
                totalReceber: 10,
                desconto: 0,
                acrescimo: '0',
                descontoPercentual: '0',
                totalPedido: '10.00',
                pagamentoselecionado: '1',
                nomePagamentoSelecionado: 'Dinheiro',
              );
        await tester.pumpWidget(MaterialApp(
          initialRoute: 'PaginaBalcao',
          routes: {
            '/': (_) => const SizedBox.shrink(),
            'PaginaBalcao': (context) => Scaffold(
                  body: TextButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(builder: (_) => pagina),
                    ),
                    child: const Text('Pagar venda'),
                  ),
                ),
          },
        ));
        await tester.tap(find.text('Pagar venda'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Finalizar'));
        await tester.pumpAndSettle();

        expect(pagamentos, 1);
        final preparos = modulo.servidor.mensagens
            .where((mensagem) => mensagem['tipoImpressao'] == '1');
        final consumos = modulo.servidor.mensagens
            .where((mensagem) => mensagem['tipoImpressao'] == '2');
        expect(preparos, hasLength(preparoUnido ? 0 : 1));
        if (falha) {
          expect(consumos, isEmpty);
          expect(find.textContaining('Pagamento confirmado.'), findsOneWidget);
          expect(find.text('Pagar venda'), findsOneWidget);
          expect(tester.takeException(), isNull);
          encerrar();
          return;
        }
        expect(consumos, hasLength(1));
        expect(consumos.single['celularEmpresa'], '(44) 90000-0001');
        expect(consumos.single['cnpjEmpresa'], '12.345.678/0001-90');
        expect(consumos.single['codigo_cupom'], 'QUINTA16');
        expect(consumos.single['desconto_cupom'], '2.50');
        expect(consumos.single['valordesconto'], '2.50');
        for (final mensagem in [...preparos, ...consumos]) {
          expect(mensagem['tipodeentrega'], tipoEntrega);
          expect(mensagem['numeroPedido'], '');
          expect(mensagem['comanda'], 'Balcão 138');
          expect(mensagem['tipo'], TipoCardapio.balcao.nome);
          expect(mensagem['protocoloImpressao'], 2);
        }
        expect(find.text('Pagar venda'), findsOneWidget);
        expect(tester.takeException(), isNull);
        encerrar();
      });
    }
  }
}
