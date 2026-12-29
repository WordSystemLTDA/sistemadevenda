import 'package:app/src/essencial/api/socket/atualizacao_agrupada.dart';
import 'package:app/src/essencial/sincronizacao/estado_servidor.dart';
import 'package:app/src/modulos/delivery/modelos/modelo_delivery.dart';
import 'package:app/src/modulos/delivery/servicos/servico_delivery.dart';
import 'package:flutter/material.dart';

class ProvedorDelivery extends ChangeNotifier {
  final ServicoDelivery servico;
  ProvedorDelivery(this.servico, {DateTime Function()? agora})
      : _agora = agora ?? DateTime.now;
  final DateTime Function() _agora;

  List<EtapaDelivery> etapas = [];
  ConfigDelivery? config;
  bool carregando = false;
  String? erro;
  OrdenacaoPedidosDelivery _ordenacao = OrdenacaoPedidosDelivery.maisRecente;
  OrdenacaoPedidosDelivery get ordenacao => _ordenacao;
  set ordenacao(OrdenacaoPedidosDelivery valor) {
    if (_ordenacao == valor) return;
    _ordenacao = valor;
    etapas = _ordenarEtapas(etapas);
    notifyListeners();
  }

  String pesquisa = '',
      tipo = '0',
      horaInicio = '05:00:00',
      horaFim = '05:00:00';
  DateTimeRange? _periodoSelecionado;
  bool get acompanhaHoje => _periodoSelecionado == null;
  DateTimeRange get periodo {
    final selecionado = _periodoSelecionado;
    if (selecionado != null) return selecionado;
    final hoje = DateUtils.dateOnly(_agora());
    return DateTimeRange(start: hoje, end: hoje);
  }

  set periodo(DateTimeRange valor) => _periodoSelecionado = valor;
  void usarPeriodoDeHoje() => _periodoSelecionado = null;
  int _consulta = 0;
  bool _descartado = false;
  final _pedidosRecentes =
      <String, ({PedidoDelivery pedido, DateTime ate, bool novaConfirmacao})>{};
  final _locaisConfirmados = <String, DateTime>{};
  Set<String> _cancelamentosLocais = {};

  final _atualizacao = AtualizacaoAgrupada(intervaloMinimo: const Duration(milliseconds: 750));

  Future<void> listar({bool mostrarCarregamento = true}) async {
    if (_descartado) return;
    final consulta = ++_consulta;
    // O retorno da finalizacao pode aguardar uma consulta ja em andamento.
    // Sinaliza essa espera agora, conservando a lista que ja esta na tela.
    if (mostrarCarregamento) {
      carregando = true;
      notifyListeners();
    }
    await _atualizacao.executar(() async {
      erro = null;
      try {
        final periodoConsulta = periodo;
        final configuracaoFutura = servico.configuracao().then<ConfigDelivery?>(
            (valor) => valor,
            onError: (Object _, StackTrace __) => null);
        final lista = await servico.listar(
            inicio: periodoConsulta.start,
            fim: periodoConsulta.end,
            horaInicio: horaInicio,
            horaFim: horaFim,
            pesquisa: pesquisa,
            tipo: tipo);
        final cancelamentos = await servico.pedidosComCancelamentoLocal();
        if (_descartado || consulta != _consulta) return;
        _locaisConfirmados.removeWhere((_, ate) => ate.isBefore(_agora()));
        _cancelamentosLocais = cancelamentos;
        _pedidosRecentes.removeWhere((id, _) => cancelamentos.contains(id));
        etapas = _ordenarEtapas(
            _mesclarPedidosRecentes(lista, consultaConcluida: true));
        // A lista recebida ja pode ser exibida. Uma consulta auxiliar lenta
        // de configuracao nao segura Aguardando nem o ACK recebido pelo Wi-Fi.
        carregando = false;
        notifyListeners();
        // Os rascunhos precisam continuar acessiveis mesmo se a configuracao
        // ainda nao foi preparada. Operacoes remotas consultam-na antes de agir.
        final configuracao = await configuracaoFutura;
        if (_descartado || consulta != _consulta) return;
        if (configuracao != null) {
          config = configuracao;
        } else if (!lista.any((etapa) => etapa.id == 'local')) {
          throw StateError(
              'Não foi possível consultar a configuração do Delivery.');
        }
      } catch (falha) {
        if (_descartado || consulta != _consulta) return;
        erro = EstadoServidor.indisponivel(falha)
            ? null
            : 'Não foi possível atualizar o Delivery. Tente novamente.';
      } finally {
        if (!_descartado && consulta == _consulta) {
          carregando = false;
          notifyListeners();
        }
      }
    });
  }

  void atualizarPedido(PedidoDelivery pedido,
      {Duration validade = const Duration(seconds: 45)}) {
    if (pedido.dados['cancelamentoLocal'] == true) {
      // Invalida tambem uma resposta de listagem iniciada antes do clique.
      ++_consulta;
      carregando = false;
      _cancelamentosLocais.add(pedido.id);
      removerPedido(pedido.id);
      return;
    }
    if (_cancelamentosLocais.contains(pedido.id) ||
        _locaisConfirmados.containsKey(pedido.id)) {
      return;
    }
    if (!pedido.visivelNoPainelDelivery ||
        (pedido.salvoNoAparelho && pedido.pagamentoIntegrado)) {
      removerPedido(pedido.id);
      return;
    }
    if (pedido.salvoNoAparelho &&
        pedido.texto('estadoSincronizacao') == 'concluido' &&
        (int.tryParse(pedido.texto('idDeliveryConfirmado')) ?? 0) > 0 &&
        pedido.dados['preparoRedePendente'] != true) {
      // A notificacao final pode chegar depois do recibo oficial. Nao
      // reintroduzir seu ID provisório em No aparelho por mais 45 segundos.
      removerPedido(pedido.id);
      return;
    }
    _pedidosRecentes[pedido.id] = (
      pedido: pedido,
      ate: DateTime.now().add(validade),
      novaConfirmacao: false,
    );
    etapas = _ordenarEtapas(_mesclarPedidosRecentes(etapas));
    notifyListeners();
  }

  void receberDeliveryConfirmado(String idLocal, PedidoDelivery pedido) {
    final agora = _agora();
    _locaisConfirmados.removeWhere((_, ate) => ate.isBefore(agora));
    const validade = Duration(seconds: 45);
    _locaisConfirmados[idLocal] = agora.add(validade);
    _pedidosRecentes.remove(idLocal);
    // A fila abre o Delivery na primeira etapa ativa da empresa.
    final destino = pedido.etapa.isNotEmpty
        ? etapas.where((etapa) => etapa.id == pedido.etapa).firstOrNull
        : etapas.where((etapa) => (int.tryParse(etapa.id) ?? 0) > 0).firstOrNull;
    final jaExibido = etapas.any(
        (etapa) => etapa.pedidos.any((existente) => existente.id == pedido.id));
    if (destino != null &&
        !jaExibido &&
        !_cancelamentosLocais.contains(pedido.id) &&
        pedido.visivelNoPainelDelivery &&
        _atendeFiltros(pedido)) {
      _pedidosRecentes[pedido.id] = (
        pedido: pedido.comEtapa(destino.id),
        ate: DateTime.now().add(validade),
        novaConfirmacao: true,
      );
    }
    etapas = _ordenarEtapas(_mesclarPedidosRecentes(etapas));
    notifyListeners();
  }

  bool _atendeFiltros(PedidoDelivery pedido) {
    final janela = periodo;
    final operacional = periodoOperacionalDelivery(
        inicio: janela.start,
        fim: janela.end,
        horaInicio: horaInicio,
        horaFim: horaFim,
        agora: _agora());
    final abertura = pedido.abertura;
    if (abertura == null ||
        abertura.isBefore(operacional.inicio) ||
        abertura.isAfter(operacional.fim)) {
      return false;
    }
    final termo = pesquisa.trim().toLowerCase();
    return (tipo == '0' || tipo == pedido.tipoEntrega) &&
        (termo.isEmpty ||
            '${pedido.id} ${pedido.numero} ${pedido.nome} ${pedido.texto('celularCliente')}'
                .toLowerCase().contains(termo));
  }

  void moverPedidoParaEtapa(PedidoDelivery pedido, String etapa,
          {Duration validade = const Duration(seconds: 45)}) =>
      atualizarPedido(pedido.comEtapa(etapa), validade: validade);

  void removerPedido(String id) {
    _pedidosRecentes.remove(id);
    etapas = [
      for (final etapa in etapas)
        EtapaDelivery.comPedidos(
          etapa,
          etapa.pedidos.where((pedido) => pedido.id != id).toList(),
        ),
    ];
    notifyListeners();
  }

  List<EtapaDelivery> _ordenarEtapas(List<EtapaDelivery> origem) => [
        for (final etapa in origem)
          EtapaDelivery.comPedidos(
            etapa,
            [
              ...etapa.pedidos
                  .where((pedido) =>
                      !_cancelamentosLocais.contains(pedido.id) &&
                      !_locaisConfirmados.containsKey(pedido.id))
            ]..sort(_compararPedidos),
          ),
      ];

  int _compararPedidos(PedidoDelivery a, PedidoDelivery b) {
    final aberturaA = a.abertura;
    final aberturaB = b.abertura;
    // Datas ausentes ficam ao fim; códigos desempatam horários iguais.
    if (aberturaA == null && aberturaB != null) return 1;
    if (aberturaA != null && aberturaB == null) return -1;
    var comparacao = aberturaA != null && aberturaB != null
        ? aberturaA.compareTo(aberturaB)
        : 0;
    if (comparacao == 0) {
      final idA = int.tryParse(a.id);
      final idB = int.tryParse(b.id);
      if (idA != null && idB != null) {
        comparacao = idA.compareTo(idB);
      } else if (idA != null) {
        comparacao = -1;
      } else if (idB != null) {
        comparacao = 1;
      } else {
        comparacao = a.id.compareTo(b.id);
      }
    }
    return _ordenacao == OrdenacaoPedidosDelivery.maisRecente
        ? -comparacao
        : comparacao;
  }

  List<EtapaDelivery> _mesclarPedidosRecentes(List<EtapaDelivery> origem,
      {bool consultaConcluida = false}) {
    if (_pedidosRecentes.isEmpty) return origem;
    final agora = DateTime.now();
    final remotos = {
      for (final etapa in origem)
        for (final pedido in etapa.pedidos) pedido.id: pedido
    };
    _pedidosRecentes.removeWhere((id, item) {
      // Em uma notificação, a origem é a tela anterior, não uma nova
      // consulta. O status pode mudar sem alterar o total ou os produtos.
      if (!consultaConcluida && item.pedido.pagamentoIntegrado) {
        return item.ate.isBefore(agora);
      }
      final remoto = remotos[id];
      // A cópia local não pode reexibir uma cobrança que a API retirou
      // do painel por estorno, cancelamento ou mudança de filtro.
      final pagamentoOnlineOmitido = consultaConcluida &&
          item.pedido.pagamentoIntegrado &&
          remoto == null;
      // Confirmacao/rejeicao/estorno do provedor financeiro sempre prevalece
      // sobre o retrato otimista guardado no telefone.
      final pagamentoOnlineAtualizado = remoto != null &&
          (remoto.pagamentoOnlineObrigatorio ||
              item.pedido.pagamentoOnlineObrigatorio) &&
          (remoto.pagamentoOnlineTipo != item.pedido.pagamentoOnlineTipo ||
              remoto.pagamentoOnlineStatus != item.pedido.pagamentoOnlineStatus ||
              remoto.aguardandoPagamentoOnline !=
                  item.pedido.aguardandoPagamentoOnline);
      final confirmado = remoto != null &&
          remoto.etapa == item.pedido.etapa &&
          remoto.quantidade >= item.pedido.quantidade &&
          remoto.pago >= item.pedido.pago - 0.009 &&
          remoto.total >= item.pedido.total - 0.009;
      // O ACK do PC prevalece sobre a exibicao otimista do rascunho local.
      return item.ate.isBefore(agora) ||
          (item.novaConfirmacao && consultaConcluida &&
              (remoto != null || !_atendeFiltros(item.pedido))) ||
          pagamentoOnlineOmitido ||
          pagamentoOnlineAtualizado ||
          confirmado ||
          remoto?.recebidoNaRede == true && item.pedido.salvoNoAparelho;
    });
    if (_pedidosRecentes.isEmpty) return origem;
    return [for (final etapa in origem) _mesclarPedidosDaEtapa(etapa)];
  }

  EtapaDelivery _mesclarPedidosDaEtapa(EtapaDelivery etapa) {
    final pedidos = <PedidoDelivery>[];
    final ids = <String>{};

    for (final remoto in etapa.pedidos) {
      final recente = _pedidosRecentes[remoto.id]?.pedido;
      if (recente != null && recente.etapa != etapa.id) continue;
      final pedido = _pedidoMaisCompleto(remoto, recente);
      pedidos.add(pedido);
      ids.add(pedido.id);
    }

    for (final item in _pedidosRecentes.values) {
      if (item.pedido.etapa == etapa.id && ids.add(item.pedido.id)) {
        pedidos.add(item.pedido);
      }
    }

    return EtapaDelivery.comPedidos(etapa, pedidos);
  }

  PedidoDelivery _pedidoMaisCompleto(
      PedidoDelivery remoto, PedidoDelivery? recente) {
    if (recente == null || recente.etapa != remoto.etapa) return remoto;
    if (recente.pagamentoIntegrado) return recente;
    final recenteTemProdutos = recente.quantidade > remoto.quantidade;
    final recenteTemPagamento = recente.pago > remoto.pago + 0.009;
    final recenteTemTotal = recente.total > remoto.total + 0.009;
    if (recenteTemProdutos || recenteTemPagamento || recenteTemTotal) {
      return recente;
    }
    return remoto;
  }

  @override
  void dispose() {
    _descartado = true;
    _atualizacao.dispose();
    super.dispose();
  }
}
