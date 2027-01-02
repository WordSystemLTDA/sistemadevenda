import 'dart:math' as math;

import 'package:app/src/modulos/cardapio/modelos/modelo_produto.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_dados_cardapio.dart';

const avisoPagamentoOnlineDelivery = 'Aguarde a confirmação do pagamento online.';

double valorDelivery(Object? valor) {
  var texto = (valor ?? '0').toString().trim();
  if (texto.contains(',') && texto.contains('.')) {
    texto = texto.lastIndexOf(',') > texto.lastIndexOf('.')
        ? texto.replaceAll('.', '').replaceAll(',', '.')
        : texto.replaceAll(',', '');
  } else {
    texto = texto.replaceAll(',', '.');
  }
  final numero = double.tryParse(texto) ?? 0;
  return numero.isFinite ? numero : 0;
}

bool valorDeliverySim(Object? valor) =>
    {'sim', '1', 'true'}.contains(valor?.toString().trim().toLowerCase());

bool celularDeliveryValido(Object? celular) {
  final tamanho = celular?.toString().replaceAll(RegExp(r'\D'), '').length ?? 0;
  return tamanho >= 10 && tamanho <= 15;
}

({DateTime inicio, DateTime fim}) periodoOperacionalDelivery({
  required DateTime inicio,
  required DateTime fim,
  required String horaInicio,
  required String horaFim,
  DateTime? agora,
}) {
  DateTime horario(DateTime dia, String valor) {
    final partes = valor.split(':');
    int parte(int indice) =>
        partes.length > indice ? int.tryParse(partes[indice]) ?? 0 : 0;
    return DateTime(dia.year, dia.month, dia.day, parte(0), parte(1), parte(2));
  }

  final atual = agora ?? DateTime.now();
  final antesDoInicio = !atual.isAfter(horario(atual, horaInicio));
  return (
    inicio: horario(
        DateTime(
            inicio.year, inicio.month, inicio.day - (antesDoInicio ? 1 : 0)),
        horaInicio),
    fim: horario(
        DateTime(fim.year, fim.month, fim.day + (antesDoInicio ? 0 : 1)),
        horaFim),
  );
}

bool _pedidoOperacional(dynamic pedido) {
  if (pedido is! Map) return true;
  final status = (pedido['status'] ?? '').toString().trim().toLowerCase();
  return !{'modelo recorrente', 'rascunho aplicativo'}.contains(status);
}

enum OrdenacaoPedidosDelivery {
  maisRecente('Mais novos primeiro'),
  maisAntigo('Mais antigos primeiro');

  const OrdenacaoPedidosDelivery(this.rotulo);
  final String rotulo;
}

class EtapaDelivery {
  final String id, nome, botao, impressao, cor;
  final bool selecionarEntregador;
  final List<PedidoDelivery> pedidos;

  EtapaDelivery._(
      {required this.id,
      required this.nome,
      required this.botao,
      required this.impressao,
      required this.cor,
      required this.selecionarEntregador,
      required this.pedidos});

  factory EtapaDelivery.comPedidos(
          EtapaDelivery etapa, List<PedidoDelivery> pedidos) =>
      EtapaDelivery._(
          id: etapa.id,
          nome: etapa.nome,
          botao: etapa.botao,
          impressao: etapa.impressao,
          cor: etapa.cor,
          selecionarEntregador: etapa.selecionarEntregador,
          pedidos: pedidos
              .where((pedido) => pedido.visivelNoPainelDelivery)
              .toList());

  EtapaDelivery.fromMap(Map<String, dynamic> map)
      : id = '${map['id']}',
        nome = '${map['nomeOpcao'] ?? ''}',
        botao = '${map['nomeBotao'] ?? 'Avançar'}',
        impressao = '${map['tipodeimpressao'] ?? '0'}',
        cor = '${map['cor'] ?? ''}',
        selecionarEntregador = valorDeliverySim(map['ativarselecaoentregador']),
        pedidos = [
          for (final p in (map['vendas'] as List? ?? []))
            if (_pedidoOperacional(p))
              PedidoDelivery.fromMap(Map<String, dynamic>.from(p as Map)),
        ].where((pedido) => pedido.visivelNoPainelDelivery).toList();
}

class PedidoDelivery {
  final Map<String, dynamic> dados;
  PedidoDelivery.fromMap(Map<String, dynamic> map)
      : dados = Map.unmodifiable(map);

  String texto(String chave, [String padrao = '']) =>
      dados[chave]?.toString() ?? padrao;
  String get id => texto('id');
  bool get salvoNoAparelho => id.startsWith('delivery-local:');
  bool get rascunhoEmCobranca =>
      salvoNoAparelho && texto('faseLocal') == 'cobranca';
  bool get aguardandoSincronizacao =>
      salvoNoAparelho && texto('faseLocal') == 'enfileirado';
  bool get recebidoNaRede =>
      aguardandoSincronizacao &&
      dados['recebidoNaRede'] == true &&
      texto('estadoSincronizacao') != 'conflito';
  bool get preparandoNaRede =>
      recebidoNaRede && texto('etapaDeliveryRede') == 'preparando';
  bool get produtosConfirmadosLocal =>
      dados['produtosConfirmadosLocal'] == true;
  bool get possuiRascunhoLocal => dados['possuiRascunhoLocal'] == true;
  String get numeroOperacional => texto('numeroPedido').trim();
  String get numero => numeroOperacional.isNotEmpty
      ? numeroOperacional
      : salvoNoAparelho
          ? 'Aguardando'
          : id;
  String get etapa => texto('idopcoescarrossel');
  String get origemPedido =>
      texto('origemPedido', texto('origem_pedido')).trim().toLowerCase();
  bool get confirmarEnvioChavePixNaEntrega =>
      dados['confirmarEnvioChavePixNaEntrega'] == true;
  String get nomeOrigemPedido => switch (origemPedido) {
        'painel' => 'Painel',
        'garcom' || 'garçom' => 'Garçom',
        'delivery' => 'Delivery',
        _ => '',
      };
  String get cliente => texto('idCliente', '0');
  bool get possuiCelularCliente =>
      celularDeliveryValido(dados['celularCliente']);
  String get nome => texto('nomeCliente').trim().isEmpty
      ? (observacao.isEmpty ? 'Sem cliente' : observacao)
      : texto('nomeCliente');
  String get observacao => texto('observacaoDoPedido');
  String get tipoEntrega => texto('tipodeentrega', '1');
  String get nomeEntrega => switch (tipoEntrega) {
        '2' => 'Retirada',
        '3' => 'No local',
        _ => 'Entrega',
      };
  bool get encerrado =>
      ['Finalizado', 'Cancelado', 'Recusado'].contains(texto('status')) ||
      (int.tryParse(texto('idVenda')) ?? 0) > 0;
  bool? get recorrenteVinculado {
    final valor = dados['recorrenteVinculado'] ?? dados['recorrente_vinculado'];
    if (valor == null) return null;
    if (valor is bool) return valor;
    return ['sim', 'true', '1'].contains(valor.toString().trim().toLowerCase());
  }

  bool get cancelado => texto('status') == 'Cancelado';
  bool get recusado => texto('status') == 'Recusado';
  bool get encerradoOperacional => cancelado || recusado;
  bool get pagamentoIntegradoConfirmado =>
      valorDeliverySim(dados['pagamento_integrado_confirmado']);

  Map<String,dynamic>? get pixCaixa => dados['pix_caixa'] is Map ? Map<String,dynamic>.from(dados['pix_caixa']) : null;
  bool get pagamentoOnlineObrigatorio =>
      valorDeliverySim(dados['pagamento_online_obrigatorio']);
  String get pagamentoOnlineStatus => texto('pagamento_online_status');
  String get pagamentoOnlineTipo => texto('pagamento_online_tipo');
  bool get pixMercadoPagoPendente =>
      aguardandoPagamentoOnline &&
      pagamentoOnlineTipo.trim() == '5' &&
      pagamentoOnlineStatus.trim() == 'pending';

  bool get pagamentoIntegrado =>
      pagamentoOnlineObrigatorio &&
      const {'5', '6', '7', '8'}.contains(pagamentoOnlineTipo.trim());

  bool get _pixEncerradoEmPreparo => preparoManual && const {'5', '7'}.contains(pagamentoOnlineTipo.trim()) &&
      const {'expired', 'canceled', 'cancelled', 'rejected'}.contains(pagamentoOnlineStatus.trim().toLowerCase());
  bool get podeSolicitarPreparo => pagamentoIntegrado && pixCaixa == null && !encerradoOperacional &&
      (_pixEncerradoEmPreparo || const {'pending', 'processing', 'in_process', 'unknown', 'authorized', 'action_required'}.contains(pagamentoOnlineStatus.trim().toLowerCase()));
  bool get preparoManual => valorDeliverySim(dados['preparo_manual']);
  bool get podeContinuarPreparo => preparoManual && podeSolicitarPreparo;
  int get revisaoPagamento => int.tryParse(texto('pagamento_online_revisao')) ?? 0;

  bool get visivelNoPainelDelivery =>
      !encerradoOperacional &&
      (!pagamentoIntegrado ||
          !aguardandoPagamentoOnline ||
          _pixEncerradoEmPreparo ||
          const {
            'pending',
            'unknown',
            'processing',
            'in_process',
            'action_required',
            'authorized',
            'rejected',
          }.contains(pagamentoOnlineStatus.trim().toLowerCase()));

  bool get aguardandoPagamentoOnline => pixCaixa != null ||
      pagamentoOnlineObrigatorio &&
      !(valorDeliverySim(dados['pagamento_online_liberado']) &&
          pagamentoOnlineStatus.trim().toLowerCase() == 'approved');
  // A venda pode estar paga antes de o pedido entrar em preparo.
  bool podeAvancar(EtapaDelivery origem) =>
      !encerradoOperacional &&
      (!aguardandoPagamentoOnline || podeContinuarPreparo) &&
      origem.impressao != '3';
  double get taxaEntrega =>
      tipoEntrega == '1' ? valorDelivery(dados['valordaentrega']) : 0;

  bool get _temEnderecoDoPedido {
    final enderecoPedido = texto('enderecoCliente').trim();
    return enderecoPedido.isNotEmpty &&
        !enderecoPedido.toLowerCase().startsWith('sem ');
  }

  String _campoEndereco(String chave, Object? alternativa) =>
      _temEnderecoDoPedido
          ? texto(chave).trim()
          : alternativa?.toString().trim() ?? '';

  PedidoDelivery comEndereco(Modeloworddadoscardapio cardapio) =>
      PedidoDelivery.fromMap({
        ...dados,
        // O pedido guarda o endereco escolhido para esta entrega. Os dados do
        // cardapio sao apenas fallback para respostas antigas da API.
        'enderecoCliente':
            _campoEndereco('enderecoCliente', cardapio.enderecoCliente),
        'numeroCliente':
            _campoEndereco('numeroCliente', cardapio.numeroCliente),
        'complementoCliente':
            _campoEndereco('complementoCliente', cardapio.complementoCliente),
        'bairroCliente':
            _campoEndereco('bairroCliente', cardapio.bairroCliente),
        'cidadeCliente':
            _campoEndereco('cidadeCliente', cardapio.cidadeCliente),
      });
  PedidoDelivery comEtapa(String etapa) =>
      PedidoDelivery.fromMap({...dados, 'idopcoescarrossel': etapa});
  PedidoDelivery comEntrega({
    required String tipo,
    required String endereco,
    required double taxa,
    Map<String, dynamic>? dadosEndereco,
  }) {
    final entrega = tipo == '1';
    final novaTaxa = entrega ? taxa : 0.0;
    final novoTotal = math.max(0.0, total - taxaEntrega + novaTaxa);
    return PedidoDelivery.fromMap({
      ...dados,
      'tipodeentrega': tipo,
      'idendereco': entrega ? endereco : '0',
      'valordaentrega': novaTaxa.toStringAsFixed(2),
      'valorentrega': novaTaxa.toStringAsFixed(2),
      'valorVenda': novoTotal.toStringAsFixed(2),
      'valorTotal': novoTotal.toStringAsFixed(2),
      if (entrega && dadosEndereco != null) ...{
        'enderecoCliente': dadosEndereco['endereco']?.toString() ?? '',
        'numeroCliente': dadosEndereco['numero']?.toString() ?? '',
        'complementoCliente': dadosEndereco['complemento']?.toString() ?? '',
        'bairroCliente': dadosEndereco['bairro']?.toString() ?? '',
        'cidadeCliente': dadosEndereco['cidade']?.toString() ?? '',
      },
    });
  }

  double get total => valorDelivery(dados['valorVenda']);
  double get pago => valorDelivery(dados['somaValorHistorico']);
  double get restante => math.max(0, total - pago);
  // Encerrar/vincular uma venda nao significa que a forma de pagamento foi
  // escolhida. Pagar Depois continua recebivel enquanto houver saldo.
  bool get pagamentoConcluido => pagamentoOnlineObrigatorio
      ? !aguardandoPagamentoOnline
      : total > 0 && restante <= 0.009;
  bool get pagamentoPendente => valorDeliverySim(
      dados['pagamentoPendente'] ?? dados['pagamento_pendente']);
  int get quantidade =>
      int.tryParse(texto('quantidadeprodutos')) ?? produtos.length;
  late final DateTime? abertura =
      DateTime.tryParse(texto('dataAbertura').trim());
  String get endereco => [
        texto('enderecoCliente'),
        texto('numeroCliente'),
        texto('complementoCliente'),
        texto('bairroCliente'),
        texto('cidadeCliente'),
      ].where((v) => v.isNotEmpty && !v.startsWith('Sem ')).join(', ');
  List<Modelowordprodutos> get produtos => [
        for (final p in dados['produtos'] as List? ?? [])
          Modelowordprodutos.fromMap(Map<String, dynamic>.from(p as Map)),
      ];
  List<Map<String, dynamic>> get pagamentos => [
        for (final p in dados['lancamentos'] as List? ?? [])
          Map<String, dynamic>.from(p as Map),
      ];
  bool get possuiPagamentoRegistrado =>
      pago > 0.009 ||
      pagamentos.any((pagamento) =>
          !pagamento['nome']
              .toString()
              .trim()
              .toLowerCase()
              .startsWith('pagar depois') &&
          valorDelivery(pagamento['valor']) > 0.009);
}

class ConfigDelivery {
  final bool receberNoFinal,
      imprimirPreparo,
      imprimirPreparoNoComprovanteConsumacao,
      motivoCancelamentoObrigatorio;
  final String entregadorFixo, valorEntrega, cobrancaEntrega;
  final String numerodopedidodestaquecomprovante;
  final String aumentarfontenumeropedidoentregador;
  final String aumentarfontetotaisentregador;
  final String aumentarfontepagamentoentregador;
  final String numerodopedidodestaquepreparo;
  final String ativarnumerooperacionalpedido;
  final String imprimirnumerooperacionalentregador;
  final String imprimirnumerooperacionalconsumacao;
  final String imprimirnumerooperacionalpreparo;
  final String ativarCardapioDigital;
  final double diferencaEntrega;
  final Set<String> modalidadesEntrega;
  const ConfigDelivery(
      {this.receberNoFinal = false,
      this.imprimirPreparo = true,
      this.imprimirPreparoNoComprovanteConsumacao = false,
      this.motivoCancelamentoObrigatorio = false,
      this.entregadorFixo = '',
      this.valorEntrega = '0',
      this.cobrancaEntrega = '0',
      this.numerodopedidodestaquecomprovante = 'Não',
      this.aumentarfontenumeropedidoentregador = 'Não',
      this.aumentarfontetotaisentregador = 'Não',
      this.aumentarfontepagamentoentregador = 'Não',
      this.numerodopedidodestaquepreparo = 'Não',
      this.ativarnumerooperacionalpedido = '',
      this.imprimirnumerooperacionalentregador = '',
      this.imprimirnumerooperacionalconsumacao = '',
      this.imprimirnumerooperacionalpreparo = '',
      this.ativarCardapioDigital = '',
      this.diferencaEntrega = 0,
      this.modalidadesEntrega = const {'1', '3', '2'}});

  static Set<String> _modalidades(dynamic dados) => {
        for (final (tipo, campo) in const [
          ('1', 'entrega'),
          ('3', 'noLocal'),
          ('2', 'retirada'),
        ])
          if (dados is! Map || dados[campo] != false) tipo,
      };

  factory ConfigDelivery.fromMap(Map<String, dynamic> map) => ConfigDelivery(
        modalidadesEntrega: _modalidades(map['modalidadesEntrega']),
        receberNoFinal: map['receberpedidonofinal'] == 'Sim',
        imprimirPreparo: map['imprimirpreparodelivery'] != 'Não',
        imprimirPreparoNoComprovanteConsumacao:
            map['imprimirpreparocomprovanteconsumacao'] == 'Sim' ||
                map['imprimir_preparo_comprovante_consumacao'] == 'Sim',
        motivoCancelamentoObrigatorio: map['obrigarjustifcancelarpedido']
                ?.toString()
                .trim()
                .toLowerCase() ==
            'sim',
        entregadorFixo: map['entregadorfixo']?.toString() == '1' &&
                (int.tryParse('${map['identregador']}') ?? 0) > 0
            ? '${map['identregador'] ?? ''}'
            : '',
        valorEntrega: '${map['valordaentrega'] ?? '0'}',
        cobrancaEntrega: '${map['formacobrancaentregadelivery'] ?? '0'}',
        numerodopedidodestaquecomprovante:
            '${map['numerodopedidodestaquecomprovante'] ?? 'Não'}',
        aumentarfontenumeropedidoentregador:
            (map['aumentarfontenumeropedidoentregador'] ??
                    map['aumentar_fonte_numero_pedido_entregador'] ??
                    'Não')
                .toString(),
        aumentarfontetotaisentregador: (map['aumentarfontetotaisentregador'] ??
                map['aumentar_fonte_totais_entregador'] ??
                'Não')
            .toString(),
        aumentarfontepagamentoentregador:
            (map['aumentarfontepagamentoentregador'] ??
                    map['aumentar_fonte_pagamento_entregador'] ??
                    'Não')
                .toString(),
        numerodopedidodestaquepreparo:
            '${map['numerodopedidodestaquepreparo'] ?? 'Não'}',
        ativarnumerooperacionalpedido:
            '${map['ativarnumerooperacionalpedido'] ?? ''}',
        imprimirnumerooperacionalentregador:
            '${map['imprimirnumerooperacionalentregador'] ?? ''}',
        imprimirnumerooperacionalconsumacao:
            '${map['imprimirnumerooperacionalconsumacao'] ?? ''}',
        imprimirnumerooperacionalpreparo:
            '${map['imprimirnumerooperacionalpreparo'] ?? ''}',
        ativarCardapioDigital:
            '${map['ativarcardapiodigital'] ?? map['ativar_cardapio_digital'] ?? ''}',
        diferencaEntrega: valorDelivery(map['valordiferenca']),
      );

  bool get cardapioDigitalAlmocoHabilitado {
    final valor = ativarCardapioDigital.trim().toLowerCase();
    return valor == 'almoço' || valor == 'almoco';
  }

  static bool bairroValido(
      Map<String, dynamic>? endereco, ConfigDelivery? config) {
    if (endereco?['bairrovalido'] == false) return false;
    if (endereco?['bairroobrigatorio'] != true &&
        config?.cobrancaEntrega != '2') {
      return true;
    }
    // O cache de versões anteriores não possui o indicador de validação.
    return (int.tryParse(endereco?['idbairro']?.toString() ?? '') ?? 0) > 0 &&
        (endereco?['bairro']?.toString().trim().isNotEmpty ?? false);
  }

  double taxaEntrega(Object? taxaBairro) => switch (cobrancaEntrega) {
        '1' => math.max(0, valorDelivery(valorEntrega) + diferencaEntrega),
        '2' => math.max(0, valorDelivery(taxaBairro) + diferencaEntrega),
        _ => 0,
      };

  bool exigePagamento(PedidoDelivery pedido, EtapaDelivery destino) =>
      !pedido.pagamentoOnlineObrigatorio &&
      pedido.restante > 0.009 &&
      (destino.impressao == '3' ||
          (!pedido.pagamentoPendente && !receberNoFinal));

  bool get controlaNumeroOperacionalPedido =>
      ativarnumerooperacionalpedido.trim().isNotEmpty ||
      imprimirnumerooperacionalentregador.trim().isNotEmpty ||
      imprimirnumerooperacionalconsumacao.trim().isNotEmpty ||
      imprimirnumerooperacionalpreparo.trim().isNotEmpty;

  bool get _numeroOperacionalAtivo =>
      ativarnumerooperacionalpedido.trim().isEmpty ||
      ativarnumerooperacionalpedido == 'Sim';

  bool _permiteNumeroOperacional(String valor) =>
      !controlaNumeroOperacionalPedido ||
      (_numeroOperacionalAtivo && (valor.trim().isEmpty || valor == 'Sim'));

  bool get imprimeNumeroOperacionalPreparo =>
      _permiteNumeroOperacional(imprimirnumerooperacionalpreparo);
  bool get imprimirPreparoSeparado =>
      imprimirPreparo && !imprimirPreparoNoComprovanteConsumacao;
  bool get imprimeNumeroOperacionalEntregador =>
      _permiteNumeroOperacional(imprimirnumerooperacionalentregador);
  bool get imprimeNumeroOperacionalConsumacao =>
      _permiteNumeroOperacional(imprimirnumerooperacionalconsumacao);
}
