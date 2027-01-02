import 'dart:convert';

import 'package:app/src/essencial/provedores/usuario/usuario_modelo.dart';
import 'package:app/src/essencial/provedores/usuario/usuario_provedor.dart';
import 'package:app/src/modulos/delivery/modelos/modelo_delivery.dart';
import 'package:app/src/modulos/delivery/provedores/provedor_delivery.dart';
import 'package:app/src/modulos/delivery/servicos/etapas_delivery_rede.dart';
import 'package:app/src/modulos/delivery/servicos/servico_delivery.dart';
import 'package:flutter_test/flutter_test.dart';

import 'delivery_test.dart';
import 'pagamento_online_delivery_test.dart' show pedidoOnline;

class _ConsultaDelivery extends ServicoDelivery {
  _ConsultaDelivery()
      : super(
            DioFalso(),
            UsuarioProvedor()
              ..setUsuario(UsuarioModelo(id: '2', empresa: '3')));

  Map<String, dynamic> resposta = {};
  List<PedidoDelivery> locais = [];
  int consultas = 0;

  @override
  Future<dynamic> consultar(String rota,
      [Map<String, dynamic> campos = const {}]) async {
    expect(rota, 'delivery/listar_opcoes.php');
    consultas++;
    return resposta;
  }

  @override
  Future<List<PedidoDelivery>> pedidosLocais() async => locais;
}

EtapaDelivery _etapa(List<PedidoDelivery> pedidos) =>
    EtapaDelivery.comPedidos(etapasTeste().first, pedidos);

void main() {
  for (final tipo in ['5', '7']) {
    test('Pix $tipo encerrado após a autorização preserva o pedido e a entrega', () {
      for (final status in ['canceled', 'expired', 'rejected']) {
        final pedido = pedidoOnline(tipo: tipo, status: status, campos: {'preparo_manual': true});
        expect(pedido.visivelNoPainelDelivery, isTrue);
        expect(pedido.podeContinuarPreparo, isTrue);
        expect(pedido.aguardandoPagamentoOnline, isTrue);
        expect(pedidoOnline(tipo: tipo, status: status).podeContinuarPreparo, isFalse);
      }
    });
  }

  for (final tipo in ['5', '6', '7', '8']) {
    test('tipo $tipo exibe cobranças em andamento sem liberar o preparo', () {
      for (final status in [
        'pending',
        'unknown',
        'processing',
        'in_process',
        'action_required',
        'authorized',
        'rejected',
      ]) {
        for (final liberado in [false, true]) {
          final pedido = pedidoOnline(
              tipo: tipo,
              status: status,
              liberado: liberado,
              campos: {'somaValorHistorico': '86.00'});
          expect(pedido.visivelNoPainelDelivery, isTrue, reason: status);
          expect(pedido.podeAvancar(etapasTeste().first), isFalse);
        }
      }
      for (final status in [
        '',
        'approved',
        'expired',
        'canceled',
        'cancelled',
        'refunded',
        'partially_refunded',
        'charged_back',
        'desconhecido',
      ]) {
        expect(pedidoOnline(tipo: tipo, status: status).visivelNoPainelDelivery,
            isFalse,
            reason: status);
      }
      final aprovado =
          pedidoOnline(tipo: tipo, status: ' APPROVED ', liberado: true);
      expect(aprovado.visivelNoPainelDelivery, isTrue);
      expect(aprovado.podeAvancar(etapasTeste().first), isTrue);
      for (final estado in ['Cancelado', 'Recusado']) {
        expect(
            pedidoOnline(tipo: tipo, campos: {'status': estado})
                .visivelNoPainelDelivery,
            isFalse);
        expect(
            PedidoDelivery.fromMap({...aprovado.dados, 'status': estado})
                .visivelNoPainelDelivery,
            isFalse);
      }
    });
  }

  test('formas comuns mantêm a visibilidade sem cobrança obrigatória', () {
    final pedidos = [
      pedidoTeste(),
      for (final tipo in ['', '1', '2', '3', '4', '9', 'desconhecido'])
        pedidoOnline(tipo: tipo),
      for (final tipo in ['5', '6', '7', '8'])
        pedidoOnline(
            tipo: tipo, campos: {'pagamento_online_obrigatorio': false}),
    ];
    expect(pedidos.every((pedido) => pedido.visivelNoPainelDelivery), isTrue);
    expect(_etapa(pedidos).pedidos, hasLength(pedidos.length));
  });

  test('a lista e a cópia preservam pendentes e o JSON original', () {
    final pendente = pedidoOnline();
    final aprovado = pedidoOnline(
        tipo: '6', status: 'approved', liberado: true, campos: {'id': '26'});
    final comum = pedidoTeste(campos: {'id': '27'});
    final dados = {
      'id': '1',
      'vendas': [pendente.dados, aprovado.dados, comum.dados],
    };
    final original = jsonEncode(dados);
    final etapa = EtapaDelivery.fromMap(dados);
    expect(etapa.pedidos.map((pedido) => pedido.id), ['25', '26', '27']);
    expect(
        _etapa([pendente, aprovado, comum]).pedidos.map((pedido) => pedido.id),
        ['25', '26', '27']);
    expect(jsonEncode(dados), original);
    expect((dados['vendas']! as List), hasLength(3));
  });

  test('mescla Wi-Fi nao reintroduz MP pendente nem remove pedido comum', () {
    final comum = pedidoTeste(campos: {
      'id': 'delivery-local:comum',
      'faseLocal': 'enfileirado',
      'recebidoNaRede': true,
      'estadoSincronizacao': 'pendente',
    });
    final pendente = pedidoOnline(campos: {
      ...comum.dados,
      'id': 'delivery-local:mp',
      'pagamento_online_obrigatorio': true,
      'pagamento_online_tipo': '5',
    });
    final locais = [pendente, comum];
    final etapas = mesclarEtapasDeliveryRede([_etapa([])], locais);
    expect(etapas.single.pedidos.map((pedido) => pedido.id), [comum.id]);
    expect(locais, hasLength(2));
    final rascunho = PedidoDelivery.fromMap({
      ...pendente.dados,
      'faseLocal': 'rascunho',
      'recebidoNaRede': false,
    });
    expect(mesclarEtapasDeliveryRede([], [rascunho]), isEmpty);
  });

  test('listar mantém o JSON e atualiza o mesmo pedido após a aprovação',
      () async {
    final servico = _ConsultaDelivery();
    servico.resposta = {
      'sucesso': true,
      'dados': [
        {
          'id': '1',
          'vendas': [pedidoOnline().dados]
        },
      ],
    };
    final cache = jsonEncode(servico.resposta);
    Future<List<EtapaDelivery>> listar() => servico.listar(
          inicio: DateTime.now(),
          fim: DateTime.now(),
          horaInicio: '05:00:00',
          horaFim: '05:00:00',
        );
    expect((await listar()).single.pedidos.single.aguardandoPagamentoOnline,
        isTrue);
    expect(jsonEncode(servico.resposta), cache);
    servico.resposta = {
      'sucesso': true,
      'dados': [
        {
          'id': '1',
          'vendas': [pedidoOnline(status: 'approved', liberado: true).dados],
        },
      ],
    };
    final aprovado = (await listar()).single.pedidos.single;
    expect(aprovado.id, '25');
    expect(aprovado.aguardandoPagamentoOnline, isFalse);
    expect(servico.consultas, 2);
  });

  test('copia Wi-Fi de C6 nao substitui pedido aprovado oficial', () {
    final aprovado =
        pedidoOnline(tipo: '8', status: 'approved', liberado: true);
    for (final status in ['pending', 'approved']) {
      final copia = pedidoOnline(
          tipo: '8',
          status: status,
          liberado: status == 'approved',
          campos: {
            'id': 'delivery-local:mp',
            'idDeliveryConfirmado': aprovado.id,
            'faseLocal': 'enfileirado',
            'recebidoNaRede': true,
            'etapaDeliveryRede': 'preparando',
            'estadoSincronizacao': 'concluido',
          });
      final etapas = mesclarEtapasDeliveryRede([
        _etapa([aprovado])
      ], [
        copia
      ]);
      expect(etapas.single.pedidos.single.id, aprovado.id);
      expect(etapas.single.pedidos.single.aguardandoPagamentoOnline, isFalse);
    }
  });

  test('copia Wi-Fi antes aprovada nao ressuscita MP omitido pela API', () {
    final copia = pedidoOnline(status: 'approved', liberado: true, campos: {
      'id': 'delivery-local:mp',
      'idDeliveryConfirmado': '25',
      'faseLocal': 'enfileirado',
      'recebidoNaRede': true,
      'etapaDeliveryRede': 'preparando',
      'estadoSincronizacao': 'concluido',
    });
    expect(mesclarEtapasDeliveryRede([], [copia]), isEmpty);
    expect(mesclarEtapasDeliveryRede([_etapa([])], [copia]).single.pedidos,
        isEmpty);
    expect(copia.pagamentoOnlineStatus, 'approved');
  });

  test('notificação exibe o pendente, libera o aprovado e remove o estornado',
      () async {
    final servico = ServicoDeliveryTeste()
      ..respostaLista = () async => [_etapa([])];
    final provedor = ProvedorDelivery(servico);
    addTearDown(provedor.dispose);
    await provedor.listar();
    provedor.atualizarPedido(pedidoOnline(tipo: '7'));
    expect(provedor.etapas.single.pedidos.single.aguardandoPagamentoOnline,
        isTrue);
    provedor.atualizarPedido(
        pedidoOnline(tipo: '7', status: 'approved', liberado: true));
    expect(provedor.etapas.single.pedidos.single.aguardandoPagamentoOnline,
        isFalse);
    provedor.atualizarPedido(pedidoOnline(tipo: '7', status: 'refunded'));
    expect(provedor.etapas.single.pedidos, isEmpty);
  });

  test('omissao remota elimina retrato MP otimista e conserva pedido comum',
      () async {
    final servico = ServicoDeliveryTeste()
      ..respostaLista = () async => [_etapa([])];
    final provedor = ProvedorDelivery(servico);
    addTearDown(provedor.dispose);
    await provedor.listar();
    provedor.atualizarPedido(pedidoOnline(status: 'approved', liberado: true));
    provedor.atualizarPedido(pedidoTeste(campos: {'id': '26'}));
    expect(provedor.etapas.single.pedidos, hasLength(2));
    await provedor.listar();
    expect(provedor.etapas.single.pedidos.single.id, '26');
  });

  test('notificacao da fila local nao cria MP sem resposta oficial', () async {
    final servico = ServicoDeliveryTeste()
      ..respostaLista = () async => [_etapa([])];
    final provedor = ProvedorDelivery(servico);
    addTearDown(provedor.dispose);
    await provedor.listar();
    provedor.atualizarPedido(pedidoOnline(
        status: 'approved',
        liberado: true,
        campos: {'id': 'delivery-local:mp'}));
    expect(provedor.etapas.single.pedidos, isEmpty);
    provedor
        .atualizarPedido(pedidoTeste(campos: {'id': 'delivery-local:comum'}));
    expect(provedor.etapas.single.pedidos.single.id, 'delivery-local:comum');
  });

  test('resposta sem etapas nao conserva MP recentemente aprovado', () async {
    final servico = ServicoDeliveryTeste()
      ..respostaLista = () async => [_etapa([])];
    final provedor = ProvedorDelivery(servico);
    addTearDown(provedor.dispose);
    await provedor.listar();
    provedor.atualizarPedido(pedidoOnline(status: 'approved', liberado: true));
    servico.respostaLista = () async => [];
    await provedor.listar();
    expect(provedor.etapas, isEmpty);
    servico.respostaLista = () async => [_etapa([])];
    await provedor.listar();
    expect(provedor.etapas.single.pedidos, isEmpty);
  });
}
