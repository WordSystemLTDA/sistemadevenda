import 'dart:async';
import 'dart:convert';
import 'dart:math';
import '../diagnosticos/servico_diagnostico.dart';

import 'package:app/src/essencial/api/conexao.dart';
import 'package:app/src/essencial/api/dio_cliente.dart';
import 'package:app/src/essencial/api/socket/server.dart';
import 'package:app/src/essencial/api/socket/canal_atualizacao_online.dart';
import 'package:app/src/essencial/api/socket/protocolo_pedidos_rede.dart';
import 'package:app/src/essencial/api/socket/eventos_catalogo.dart';
import 'package:app/src/essencial/provedores/usuario/usuario_modelo.dart';
import 'package:app/src/essencial/provedores/usuario/usuario_provedor.dart';
import 'package:app/src/essencial/shared_prefs/chaves_sharedpreferences.dart';
import 'package:app/src/essencial/utils/impressao.dart';
import 'package:app/src/essencial/utils/numero_pedido_operacional.dart';
import 'package:app/src/modulos/cardapio/modelos/contexto_carrinho.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_nome_lancamento.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_produto.dart';
import 'package:app/src/modulos/cardapio/modelos/observacao_produto.dart';
import 'package:app/src/modulos/cardapio/paginas/pagina_cardapio.dart';
import 'package:app/src/modulos/cardapio/servicos/armazenamento_carrinhos.dart';
import 'package:app/src/modulos/delivery/servicos/preparacao_delivery_offline.dart';
import 'package:app/src/modulos/delivery/servicos/cancelamentos_delivery_offline.dart';
import 'package:app/src/modulos/delivery/modelos/modelo_delivery.dart';
import 'package:app/src/modulos/delivery/servicos/fila_delivery_offline.dart';
import 'package:app/src/modulos/finalizar_pagamento/uteis/calculo_finalizacao_atendimento.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'banco_local.dart';
import 'atendimentos_locais.dart';
import 'cache_consultas.dart';
import 'execucao_segundo_plano.dart';
import 'seguranca_pendencias.dart';
import 'impressoes_aguardando_pedido.dart';
import 'pedidos_na_rede.dart';
import 'recebimentos_atendimento.dart';
import 'pedidos_compartilhados.dart';

class Sincronizador extends ChangeNotifier {
  static Sincronizador? instancia;
  static const _falhaEnvio =
      'Não foi possível enviar os pedidos. Verifique o servidor.';
  static const _envioPendente =
      'O envio ficou pendente. Os pedidos continuam salvos.';
  static const _acessoNaoAutorizado = 'Acesso não autorizado. Entre novamente.';
  final DioCliente api;
  final UsuarioProvedor usuario;
  final Server socket;
  final BancoLocal banco;
  late final _preparacaoDelivery = PreparacaoDeliveryOffline(api);
  late final _pedidosRede = PedidosNaRede(banco, socket, usuario);
  Timer? _timerRede;
  Timer? _timer;
  Timer? _consultaEstadoAdiada;
  final _sorteioConsultas = Random();
  Timer? _retentativaEnvio;
  Future<void>? _emAndamento;
  Future<void>? _enviando;
  bool _envioSolicitado = false;
  Future<void>? _preparandoDados;
  CancelToken? _cancelamentoPreparacao;
  Future<void> _filaOperacoes = Future.value();
  Future<void>? _retentativaManual;
  Future<void>? _retomandoEnvios;
  final _recebimentosDelivery = <String, Completer<void>>{};
  final _aberturasConfirmadas = StreamController<String>.broadcast();
  Stream<String> get aberturasConfirmadas => _aberturasConfirmadas.stream;
  final _deliveryConfirmados =
      StreamController<({String idLocal, PedidoDelivery pedido})>.broadcast();
  Stream<({String idLocal, PedidoDelivery pedido})> get deliveryConfirmados =>
      _deliveryConfirmados.stream;
  final revisaoCatalogo = ValueNotifier<int>(0);
  Future<void>? _configurando;
  String escopo = '';
  String servidor = '';
  String destino = '';
  String? _escopoImpressaoOnline;
  String? _erroDaConsulta;
  String? _erroDeEnvio;
  String? _erroDeLeituraLocal;
  bool _aguardandoRespostaServidor = false;
  bool online = false;
  bool catalogoPronto = false;
  bool _descartado = false;
  bool _solicitada = false;
  DateTime? ultimaAtualizacao;
  DateTime? _ultimoCatalogo;
  DateTime? _ultimasListas;
  DateTime? _ultimosClientesCompletos;
  DateTime? _ultimasFormasPagamento;
  DateTime? _proximaConsultaEstado;
  DateTime? _proximaPreparacao;
  int _falhasPreparacao = 0;
  int _falhasConsultaEstado = 0;
  int _geracaoCatalogo = 0;
  int _geracaoPagamentos = 0;
  String? _estadoNotificado;
  final Map<String, DateTime> _detalhesAtualizados = {};
  List<Map<String, Object?>> pendencias = [];
  int _rascunhosParaConferir = 0;
  void Function()? aoAtualizarTelas;

  Sincronizador(this.api, this.usuario, this.socket, {BancoLocal? banco})
      : banco = banco ?? BancoLocal.instancia!;

  bool get sincronizando =>
      _emAndamento != null || _enviando != null || _retentativaManual != null;
  String? get erro => _erroDeLeituraLocal ?? _erroDaConsulta ?? _erroDeEnvio;
  bool get aguardandoRespostaServidor => _aguardandoRespostaServidor;
  int get conflitos =>
      _rascunhosParaConferir +
      pendencias.where((e) => e['estado'] == 'conflito').length;
  int get impressoesPendentes => socket.impressoesParaConferencia
      .where((p) =>
          (p.dados['idEmpresa']?.toString() ?? '').isEmpty ||
          p.dados['idEmpresa']?.toString() == usuario.usuario?.empresa)
      .length;

  void iniciar() {
    instancia = this;
    usuario.addListener(_sessaoMudou);
    socket.addListener(_socketMudou);
    socket.aoAtualizarDados = _dadosMudaram;
    socket.aoCompartilharPedidosRede = (mensagem) {
      final alvo = escopo;
      _configurarCompartilhamento();
      final compartilhados = api.cache?.pedidosRede;
      if (compartilhados == null) return;
      unawaited(compartilhados.receber(mensagem).then((mudou) {
        if (mudou && !_descartado && alvo == escopo) aoAtualizarTelas?.call();
      }).catchError((Object erro) {
        debugPrint(
            '[PEDIDO_REDE] Consulta Wi-Fi aguardando armazenamento: $erro');
      }));
    };
    socket.aoResponderPedidoRede = (resposta) {
      final alvo = escopo;
      unawaited(_pedidosRede.receber(resposta).then((mudou) async {
        if (!mudou || _descartado || alvo != escopo) return;
        if (resposta['estado'] == 'recebido') {
          _deliveryRecebido(alvo, '${resposta['idOperacaoRede']}');
        }
        await _recarregarPendencias();
        _notificar();
        aoAtualizarTelas?.call();
      }).catchError((Object erro) {
        debugPrint('[PEDIDO_REDE] Confirmacao local pendente: $erro');
      }));
    };
    api.cache?.aoAtualizar = () => aoAtualizarTelas?.call();
    api.cache?.aoConectar = () {
      if (!_descartado) unawaited(retomarEnvios());
    };
    _timer ??= Timer.periodic(const Duration(seconds: 15), (_) => solicitar());
    _timerRede ??= Timer.periodic(
        const Duration(seconds: 5), (_) => unawaited(_pedidosRede.processar()));
    solicitar();
  }

  Future<void> prepararDeliveryNaRede(String id) async {
    await configurar();
    await _pedidosRede.prepararDelivery(id);
  }

  void _sessaoMudou() {
    // Invalida imediatamente as respostas em voo da conta anterior.
    escopo = '';
    _liberarRecebimentosDelivery();
    _escopoImpressaoOnline = null;
    _pedidosRede.configurar('', null);
    api.cache?.pedidosRede.configurar('', null, null);
    _pedidosRede.apiIndisponivel = false;
    _retentativaEnvio?.cancel();
    _retentativaEnvio = null;
    _cancelamentoPreparacao?.cancel('A conta mudou.');
    api.cache?.escopo = '';
    pendencias = [];
    _rascunhosParaConferir = 0;
    online = false;
    _limparAvisos();
    _proximaConsultaEstado = null;
    _consultaEstadoAdiada?.cancel();
    _consultaEstadoAdiada = null;
    _falhasConsultaEstado = 0;
    _proximaPreparacao = null;
    _falhasPreparacao = 0;
    catalogoPronto = false;
    ultimaAtualizacao = null;
    _notificar();
    solicitar();
  }

  void _dadosMudaram(String tipo) {
    if (EventosCatalogo.ehProduto(tipo)) {
      _ultimoCatalogo = null;
      _geracaoCatalogo++;
      api.cache?.invalidarProdutos();
      if (online) _prepararDados();
      return;
    }
    if (EventosCatalogo.ehPagamento(tipo)) {
      _ultimasFormasPagamento = null;
      _geracaoPagamentos++;
      if (online) _prepararDados();
      return;
    }
    if (const {'mesa', 'comanda', 'balcao', 'balcão', 'delivery'}
        .contains(tipo.trim().toLowerCase())) {
      // A tela recebe o aviso diretamente; nao refazer todos os retratos
      // offline a cada lancamento feito por outro garcom.
      solicitar();
    }
  }

  void _limparAvisos() {
    _erroDaConsulta = null;
    _erroDeEnvio = null;
    _erroDeLeituraLocal = null;
    _aguardandoRespostaServidor = false;
  }

  bool _socketConectado = false;
  void _socketMudou() {
    _configurarCompartilhamento();
    unawaited(_pedidosRede.processar());
    if (socket.connected && !_socketConectado) {
      // Retomar a fila nao depende do backoff da consulta do catalogo.
      unawaited(retomarEnvios());
      solicitar();
    }
    _socketConectado = socket.connected;
  }

  Future<void> retomarEnvios() =>
      _retomandoEnvios ??= _retomarEnvios().catchError((Object falha) {
        if (!_descartado) {
          _erroDeEnvio = _envioPendente;
          _notificar();
        }
      }).whenComplete(() => _retomandoEnvios = null);

  Future<void> _retomarEnvios() async {
    if (_descartado) return;
    await configurar();
    final alvo = escopo;
    if (alvo.isEmpty || _descartado) return;
    for (final op in await banco.operacoes(alvo)) {
      if (_descartado || escopo != alvo) return;
      if (op['estado'] == 'pendente') {
        await banco.atualizarOperacao(op['id'] as String, {'proxima': 0});
      }
    }
    _proximaConsultaEstado = null;
    _consultarPedidosCompartilhados();
    unawaited(socket.processarImpressoesPendentes(reconectarAgora: true));
    await enviarPendentes();
    if (!_descartado && alvo == escopo) solicitar();
  }

  void _configurarCompartilhamento() {
    api.cache?.pedidosRede
        .configurar(escopo, _escopoImpressaoOnline, socket.executorPedidosRede);
  }

  void _consultarPedidosCompartilhados() {
    _configurarCompartilhamento();
    if (_escopoImpressaoOnline == null || !socket.connected) return;
    socket.enviarPedidoRede({
      'tipo': ProtocoloPedidosRede.listar,
      'protocoloPedidoRede': 1,
      'idEmpresa': usuario.usuario?.empresa,
      'escopoAtualizacao': _escopoImpressaoOnline,
    });
  }

  void solicitar() {
    if (_descartado) return;
    if (_emAndamento == null &&
        _proximaConsultaEstado != null &&
        DateTime.now().isBefore(_proximaConsultaEstado!)) {
      // Avisos de outros aparelhos renovam o retrato em lote. A fila de novos
      // pedidos e a recuperacao da impressao continuam independentes da leitura.
      if (escopo.isNotEmpty) unawaited(enviarPendentes());
      _consultaEstadoAdiada ??= Timer(
        _proximaConsultaEstado!.difference(DateTime.now()),
        () {
          _consultaEstadoAdiada = null;
          solicitar();
        },
      );
      return;
    }
    _solicitada = true;
    if (_emAndamento == null) {
      unawaited(sincronizar());
    } else if (escopo.isNotEmpty) {
      // Uma preparacao extensa de catalogo nao pode atrasar pedidos prontos
      // quando a rede volta. A fila de envio tem exclusao mutua propria.
      unawaited(enviarPendentes());
    }
  }

  Future<void> configurar() => _configurando ??= _configurar().whenComplete(() {
        _configurando = null;
      });

  Future<void> _configurar() async {
    final conta = usuario.usuario;
    if (conta == null) {
      escopo = '';
      _escopoImpressaoOnline = null;
      _pedidosRede.configurar('', null);
      api.cache?.escopo = '';
      pendencias = [];
      return;
    }
    final url = (await Apis().getConexao()).servidor;
    final conexao = await ConfigSharedPreferences().getConexao();
    if (!identical(conta, usuario.usuario) || _descartado) return;
    final novo = BancoLocal.escopo(url, conta.empresa ?? '', conta.id ?? '');
    _escopoImpressaoOnline = conexao?.tipoConexao == 'online'
        ? CanalAtualizacaoOnline.criarEscopo(url, conta.empresa ?? '')
        : null;
    destino = conexao == null ? '' : '${conexao.servidor}:${conexao.porta}';
    _pedidosRede.destino = destino;
    _pedidosRede.configurar(novo, _escopoImpressaoOnline);
    if (novo == escopo) {
      _configurarCompartilhamento();
      return;
    }
    escopo = novo;
    _limparAvisos();
    _proximaPreparacao = null;
    _falhasPreparacao = 0;
    ultimaAtualizacao = null;
    servidor = url;
    banco.servidor = url;
    await banco.migrarPreferencia(
        ArmazenamentoCarrinhos.chavePreferencias, banco.chaveCarrinhos);
    if (!identical(conta, usuario.usuario) || _descartado) return;
    api.cache?.escopo = escopo;
    api.cache?.servidor = servidor;
    api.cache?.empresa = conta.empresa ?? '';
    _consultarPedidosCompartilhados();
    _ultimoCatalogo = null;
    _ultimasListas = null;
    _ultimosClientesCompletos = null;
    _ultimasFormasPagamento = null;
    _estadoNotificado = null;
    _geracaoCatalogo++;
    _geracaoPagamentos++;
    _detalhesAtualizados.clear();
    catalogoPronto = await banco.ler('catalogo:$escopo') != null;
    ultimaAtualizacao = DateTime.tryParse(
        await banco.ler('ultima-sincronizacao:$escopo') ?? '');
    pendencias = await banco.operacoes(escopo);
    _notificar();
  }

  Future<void> guardarPedido({
    required ContextoCarrinho contexto,
    required List<Modelowordprodutos> itens,
    required String idMesa,
    required String idComanda,
    required String idCliente,
    required List<String> impressoes,
    bool recorrentes = false,
  }) async {
    await configurar();
    if (PedidosCompartilhados.local(contexto.idAtendimento)) {
      throw StateError(
          'Aguarde a confirmacao deste atendimento recebido pelo Wi-Fi antes de lancar itens.');
    }
    if (escopo.isEmpty ||
        contexto.empresa != usuario.usuario?.empresa ||
        !['mesa', 'comanda'].contains(contexto.tipo)) {
      throw StateError('O atendimento nao pertence a esta conexao.');
    }
    final alvo = escopo;
    final conta = usuario.usuario!;
    final destinoOriginal = destino;
    final recebimento = await RecebimentosAtendimento(banco, alvo)
        .detalhePendente(contexto.idAtendimento);
    if (recebimento != null) {
      throw StateError(
          'Conclua a sincronização dos recebimentos antes de lançar outros itens nesta conta.');
    }
    final abertura =
        await AtendimentosLocais(banco, alvo).abertura(contexto.idAtendimento);
    if (abertura != null &&
        ['conflito', 'arquivado'].contains(abertura['estado'])) {
      throw StateError('A abertura deste atendimento precisa de conferencia.');
    }
    final estadoSalvo = await banco.ler('estado:$alvo');
    final atendimento = estadoSalvo == null
        ? null
        : (jsonDecode(estadoSalvo)['atendimentos']
            as Map?)?[contexto.idAtendimento];
    final versao = await banco.ler('versao:$alvo:${contexto.idAtendimento}') ??
        atendimento?['versao'];
    if (versao == null && abertura == null) {
      throw StateError('Aguarde a primeira sincronizacao deste atendimento.');
    }
    if (alvo != escopo || !identical(conta, usuario.usuario)) {
      throw StateError('A conta mudou. Confira o carrinho antes de enviar.');
    }
    final origem = abertura == null ? null : AtendimentosLocais.dados(abertura);
    final produtosParaEnvio =
        normalizarProdutosParaEnvio(itens.map((e) => e.toMap()).toList());
    await ArmazenamentoCarrinhos.instancia.finalizarDuravel(
      escopo: alvo,
      contexto: contexto,
      itens: itens,
      dados: {
        'produtos': produtosParaEnvio,
        'id_comanda_pedido': contexto.idAtendimento,
        'versao_atendimento': versao,
        if (abertura != null) 'id_abertura': abertura['id'],
        'id_comanda': origem?['id_comanda'] ?? idComanda,
        'id_mesa': origem?['id_mesa'] ?? idMesa,
        'tipo': origem?['tipo'] ?? contexto.tipo,
        'id_cliente': origem?['id_cliente'] ?? idCliente,
        'empresa': contexto.empresa,
        'id_usuario': conta.id,
      },
      impressoes: impressoes,
      destino: destinoOriginal,
      recorrentes: recorrentes,
    );
    await _recarregarPendencias();
    _notificar();
    unawaited(enviarPendentes());
  }

  Future<void> guardarEdicaoProdutoFinalizado({
    required String tipo,
    required String idAtendimento,
    required String versaoAtendimento,
    required String idItemVenda,
    required Modelowordprodutos produto,
    required String idMesa,
    required String idComanda,
    required String idCliente,
    required List<String> impressoes,
  }) async {
    if (PedidosCompartilhados.local(idAtendimento) ||
        PedidosCompartilhados.local(idItemVenda)) {
      throw StateError(
          'Aguarde a confirmacao deste produto recebido pelo Wi-Fi antes de editar.');
    }
    await configurar();
    final conta = usuario.usuario;
    if (escopo.isEmpty ||
        conta == null ||
        !['mesa', 'comanda'].contains(tipo) ||
        conta.empresa == null ||
        conta.id == null) {
      throw StateError('O atendimento nao pertence a esta conexao.');
    }
    var idAtendimentoEnvio = idAtendimento;
    if (AtendimentosLocais.local(idAtendimento)) {
      final abertura =
          await AtendimentosLocais(banco, escopo).abertura(idAtendimento);
      final recibo =
          abertura == null ? null : AtendimentosLocais.recibo(abertura);
      final real = recibo?['id_comanda_pedido']?.toString() ?? '';
      if (real.isEmpty ||
          ['conflito', 'arquivado'].contains(abertura!['estado'])) {
        throw StateError('Aguarde a confirmacao do servidor antes de editar.');
      }
      idAtendimentoEnvio = real;
    }
    if (idAtendimentoEnvio.isEmpty || idItemVenda.isEmpty) {
      throw StateError('Aguarde a confirmacao do servidor antes de editar.');
    }
    final alvo = escopo;
    final destinoOriginal = destino;
    final estadoSalvo = await banco.ler('estado:$alvo');
    final atendimento = estadoSalvo == null
        ? null
        : (jsonDecode(estadoSalvo)['atendimentos']
            as Map?)?[idAtendimentoEnvio];
    final versao = versaoAtendimento.isNotEmpty
        ? versaoAtendimento
        : ((await banco.ler('versao:$alvo:$idAtendimentoEnvio')) ??
            atendimento?['versao']?.toString() ??
            '');
    if (versao.isEmpty) {
      throw StateError('Aguarde a primeira sincronizacao deste atendimento.');
    }
    if (alvo != escopo || !identical(conta, usuario.usuario)) {
      throw StateError('A conta mudou. Abra a edicao novamente.');
    }
    final payload = {
      'produto': normalizarProdutoParaEnvio(produto.toMap()),
      'id_itens_venda': idItemVenda,
      'id_comanda_pedido': idAtendimentoEnvio,
      'versao_atendimento': versao,
      'id_comanda': idComanda.isEmpty ? '0' : idComanda,
      'id_mesa': idMesa.isEmpty ? '0' : idMesa,
      'tipo': tipo,
      'id_cliente': idCliente.isEmpty ? '0' : idCliente,
      'empresa': conta.empresa,
      'id_usuario': conta.id,
    };
    await banco.db.insert('operacoes', {
      'id': BancoLocal.novoId(),
      'escopo': alvo,
      'atendimento': idAtendimentoEnvio,
      'acao': 'editar_item',
      'estado': 'pendente',
      'dados': jsonEncode(payload),
      'impressoes': jsonEncode(impressoes),
      'destino': destinoOriginal,
      'criado': DateTime.now().millisecondsSinceEpoch,
    });
    await _recarregarPendencias();
    _notificar();
    unawaited(enviarPendentes());
  }

  Future<String> abrirAtendimento(
      {required String tipo,
      String idMesa = '0',
      String idComanda = '0',
      String idCliente = '0',
      String obs = ''}) async {
    await configurar();
    if (escopo.isEmpty) {
      throw StateError('Entre na sua conta para abrir o atendimento.');
    }
    final alvo = escopo;
    final conta = usuario.usuario!;
    final destinoOriginal = destino;
    idMesa = idMesa.isEmpty ? '0' : idMesa;
    idComanda = idComanda.isEmpty ? '0' : idComanda;
    idCliente = idCliente.isEmpty ? '0' : idCliente;
    if (!await prepararAberturasOffline()) {
      throw StateError(
          'Conecte uma vez ao servidor atualizado para preparar as aberturas offline.');
    }
    final estado = jsonDecode(await banco.ler('estado:$alvo') ?? '{}') as Map;
    final recursos = estado['recursos'] as Map? ?? {};
    final versoes = <String, String>{};
    for (final entrada in {'mesa': idMesa, 'comanda': idComanda}.entries) {
      if (entrada.value == '0') continue;
      final chave = '${entrada.key}:${entrada.value}';
      final recurso = recursos[chave] as Map?;
      if (recurso == null ||
          recurso['livre'] != true ||
          recurso['ativo'] != 'Sim') {
        throw StateError(
            'Esta mesa ou comanda nao esta livre na ultima atualizacao.');
      }
      versoes[chave] = recurso['versao'].toString();
    }
    final locais = AtendimentosLocais(banco, alvo);
    final nomeCliente = await locais.nomeCliente(idCliente);
    if (alvo != escopo || !identical(conta, usuario.usuario)) {
      throw StateError('A conta mudou. Abra o atendimento novamente.');
    }
    final recurso =
        recursos['$tipo:${tipo == 'mesa' ? idMesa : idComanda}'] as Map;
    final id = await locais.abrir({
      'tipo': tipo,
      'empresa': conta.empresa,
      'id_usuario': conta.id,
      'id_mesa': idMesa,
      'id_comanda': idComanda,
      'id_cliente': idCliente,
      'obs': obs,
      'recursos': versoes,
      'detalhe': {
        'nome': recurso['nome']?.toString() ?? '',
        'codigo': recurso['codigo']?.toString() ?? '',
        'idMesa': idMesa,
        'idComanda': idComanda,
        'idCliente': idCliente,
        'nomeMesa':
            (recursos['mesa:$idMesa'] as Map?)?['nome']?.toString() ?? '',
        'nomeCliente': nomeCliente,
        'observacaoDoPedido': obs,
        'dataAbertura': DateTime.now().toIso8601String(),
        'nomeEmpresa': conta.nomeEmpresa ?? '',
        'somaValorHistorico': '0',
        'nomelancamento': [],
        'valorentrega': '0',
      }
    }, destinoOriginal);
    await _recarregarPendencias();
    _notificar();
    // A abertura deve ocupar a primeira vaga da conexao. Atualizar todas as
    // telas aqui disparava varias consultas antes do POST que confirma a
    // mesa/comanda. A lista local ja projeta esta abertura imediatamente e o
    // socket atualiza os outros aparelhos somente depois do commit da API.
    unawaited(enviarPendentes());
    return id;
  }

  Future<bool> prepararAberturasOffline() async {
    await configurar();
    if (escopo.isEmpty) return false;
    final alvo = escopo;
    final conta = usuario.usuario!;
    final estado = jsonDecode(await banco.ler('estado:$alvo') ?? '{}') as Map;
    if (estado['abertura_offline'] == 1) return true;
    try {
      final resposta = await api.cliente.get('sincronizacao/estado.php',
          queryParameters: {'empresa': conta.empresa, 'id_usuario': conta.id},
          options: _opcoes(servidor));
      if (alvo != escopo || !identical(conta, usuario.usuario)) return false;
      if (resposta.data is Map && resposta.data['protocolo'] == 1) {
        await banco.gravar('estado:$alvo', jsonEncode(resposta.data));
        api.cache?.confirmarConexao();
        return resposta.data['abertura_offline'] == 1;
      }
      return false;
    } on DioException catch (e) {
      if (!CacheConsultas.falhaDeConexao(e)) rethrow;
      return false;
    }
  }

  Future<String> guardarVenda(
      {required ContextoCarrinho contexto,
      required List<Modelowordprodutos> itens,
      required Map<String, dynamic> dados,
      required List<String> impressoes}) async {
    if (PedidosCompartilhados.local(contexto.idAtendimento)) {
      throw StateError('Aguarde a confirmacao do pedido recebido pelo Wi-Fi.');
    }
    await configurar();
    if (escopo.isEmpty ||
        contexto.empresa != usuario.usuario?.empresa ||
        contexto.tipo != 'balcao') {
      throw StateError('Venda sem conta ou carrinho valido.');
    }
    final alvo = escopo;
    final conta = usuario.usuario!;
    final destinoOriginal = destino;
    final id = BancoLocal.novoId();
    final estado = jsonDecode(await banco.ler('estado:$alvo') ?? '{}') as Map;
    if (!estado.containsKey('caixa_id')) {
      throw StateError(
          'Conecte uma vez ao servidor atualizado para preparar as vendas offline.');
    }
    if (alvo != escopo ||
        !identical(conta, usuario.usuario) ||
        dados['empresa'] != conta.empresa ||
        dados['id_usuario'] != conta.id) {
      throw StateError('A conta mudou. Confira a venda antes de finalizar.');
    }
    final payload = {
      ...dados,
      'produtos': normalizarProdutosParaEnvio(dados['produtos']),
      'caixa_id': estado['caixa_id']
    };
    await ArmazenamentoCarrinhos.instancia.finalizarDuravel(
        escopo: alvo,
        contexto: contexto,
        itens: itens,
        dados: payload,
        impressoes: [
          ...impressoes,
          ..._comprovanteBalcao(itens, [dados], conta, id),
        ],
        destino: destinoOriginal,
        acao: 'venda',
        idOperacao: id,
        atendimentoOperacao: 'venda-local:$id');
    await _recarregarPendencias();
    _notificar();
    unawaited(enviarPendentes());
    return 'venda-local:$id';
  }

  Future<void> guardarPagamentoVenda(
      String idVenda, Map<String, dynamic> dados) async {
    await configurar();
    final alvo = escopo;
    final conta = usuario.usuario;
    final destinoOriginal = destino;
    if (alvo.isEmpty || conta == null) {
      throw StateError('Entre na conta original da venda.');
    }
    await banco.db.transaction((tx) async {
      final operacoes = await tx.query('operacoes',
          where: 'escopo = ? AND atendimento = ? AND acao = ?',
          whereArgs: [alvo, idVenda, 'venda'],
          orderBy: 'criado, rowid');
      final origem = operacoes.firstOrNull;
      if (origem == null ||
          ['conflito', 'arquivado'].contains(origem['estado'])) {
        throw StateError('A venda original precisa de conferencia.');
      }
      if (alvo != escopo ||
          !identical(conta, usuario.usuario) ||
          dados['empresa'] != conta.empresa ||
          dados['id_usuario'] != conta.id) {
        throw StateError('A conta mudou. Confira a venda antes de finalizar.');
      }
      final pagamentos = operacoes
          .where((op) => !['conflito', 'arquivado'].contains(op['estado']))
          .map(AtendimentosLocais.dados)
          .toList();
      final original = pagamentos.first;
      final produtos = normalizarProdutosParaEnvio(original['produtos'])
          .map(Modelowordprodutos.fromMap)
          .toList();
      final payload = {
        ...dados,
        'id_venda_origem': origem['id'],
        'caixa_id': original['caixa_id'],
        'produtos': []
      };
      await tx.insert('operacoes', {
        'id': BancoLocal.novoId(),
        'escopo': alvo,
        'atendimento': idVenda,
        'acao': 'venda',
        'estado': 'pendente',
        'dados': jsonEncode(payload),
        'impressoes': jsonEncode(_comprovanteBalcao(
            produtos, [...pagamentos, dados], conta, origem['id'] as String)),
        'destino': destinoOriginal,
        'criado': DateTime.now().millisecondsSinceEpoch,
      });
    });
    await _recarregarPendencias();
    _notificar();
    unawaited(enviarPendentes());
  }

  List<String> _comprovanteBalcao(
    List<Modelowordprodutos> produtos,
    List<Map<String, dynamic>> pagamentos,
    UsuarioModelo conta,
    String idVenda,
  ) {
    final ultimo = pagamentos.last;
    final saldo = centavosMonetarios(ultimo['valor_original']);
    if (produtos.isEmpty ||
        saldo <= 0 ||
        centavosMonetarios(ultimo['valor_lancamento']) < saldo) {
      return const [];
    }
    final lancamentos = <ModeloNomeLancamento>[];
    var pago = 0;
    for (final pagamento in pagamentos) {
      final recebido = centavosMonetarios(pagamento['valor_lancamento']) -
          centavosMonetarios(pagamento['valortroco']);
      if (recebido <= 0) continue;
      pago += recebido;
      final nome = '${pagamento['nome_forma_comprovante'] ?? ''}'.trim();
      lancamentos.add(ModeloNomeLancamento(
        nome: nome.isEmpty ? 'Pagamento' : nome,
        valor: valorDosCentavos(recebido).toStringAsFixed(2),
      ));
    }
    final original = pagamentos.first;
    final valorPago = valorDosCentavos(pago).toStringAsFixed(2);
    final cliente = '${original['nome_cliente_comprovante'] ?? ''}'.trim();
    return Impressao.prepararComprovanteDeConsumo(
      autor: conta,
      idRequisicao: 'consumo-$idVenda',
      tipoTela: TipoCardapio.balcao,
      agruparPorDestino: false,
      produtos: produtos,
      nomelancamento: lancamentos,
      nomeEmpresa: conta.nomeEmpresa ?? '',
      nomeCliente: cliente.isEmpty ? '${original['obs'] ?? ''}' : cliente,
      observacaoDoPedido: '${original['obs'] ?? ''}',
      comanda: TipoCardapio.balcao.nome,
      tipodeentrega: '${original['tipodeentrega'] ?? ''}',
      valorentrega: '${original['valor_da_entrega'] ?? '0'}',
      valortroco: '${ultimo['valortroco'] ?? '0'}',
      somaValorHistorico: valorPago,
      total: valorPago,
    );
  }

  Future<({bool finalizou, double totalPago})> guardarRecebimentoAtendimento({
    required String id,
    required Map<String, dynamic> campos,
    required String nomeForma,
  }) async {
    if (PedidosCompartilhados.local(id)) {
      throw StateError('Aguarde a confirmacao do pedido recebido pelo Wi-Fi.');
    }
    await configurar();
    if (await api.cache?.pedidosRede.temPendencia(id) == true) {
      throw StateError(
          'Aguarde a confirmacao dos pedidos recebidos pelo Wi-Fi antes de receber esta conta.');
    }
    final alvo = escopo;
    final conta = usuario.usuario;
    final destinoOriginal = destino;
    return _operacaoExclusiva(() async {
      if (_descartado ||
          alvo.isEmpty ||
          alvo != escopo ||
          conta == null ||
          !identical(conta, usuario.usuario) ||
          campos['empresa'] != conta.empresa ||
          campos['id_usuario'] != conta.id) {
        throw StateError('A sessão mudou. Confira a conta antes de receber.');
      }
      final resultado = await RecebimentosAtendimento(banco, alvo).guardar(
        id: id,
        campos: campos,
        destino: destinoOriginal,
        nomeForma: nomeForma,
        montarComprovante: (detalhe) => Impressao.prepararComprovanteDaConta(
          detalhe,
          campos['tipo'] == TipoCardapio.mesa.nome
              ? TipoCardapio.mesa
              : TipoCardapio.comanda,
          autor: conta,
          idRequisicao: 'consumo-${campos['id_operacao']}',
          troco: '${campos['valortroco'] ?? '0'}',
        ),
      );
      await _recarregarPendencias();
      _notificar();
      unawaited(enviarPendentes());
      return resultado;
    });
  }

  Future<void> sincronizar() {
    if (_descartado) return Future.value();
    _solicitada = false;
    if (_emAndamento != null) return _emAndamento!;
    _consultaEstadoAdiada?.cancel();
    _consultaEstadoAdiada = null;
    final execucao = _emAndamento = _sincronizar().whenComplete(() {
      _emAndamento = null;
      _notificar();
      if (_solicitada && !_descartado) solicitar();
    });
    _notificar();
    return execucao;
  }

  Options _opcoes(String url, {bool preparacao = false}) => Options(
        extra: {
          'semCache': true,
          'servidorFixo': url,
          if (preparacao) 'preparacaoOffline': true,
        },
        sendTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 15),
      );

  void _registrarSucessoConsultaEstado() {
    _falhasConsultaEstado = 0;
    _proximaConsultaEstado = DateTime.now().add(
      Duration(milliseconds: 5000 + _sorteioConsultas.nextInt(1001)),
    );
  }

  void _registrarFalhaConsultaEstado() {
    _falhasConsultaEstado = (_falhasConsultaEstado + 1).clamp(0, 5);
    final segundos = switch (_falhasConsultaEstado) {
      1 => 30,
      2 => 60,
      3 => 120,
      4 => 240,
      _ => 300,
    };
    // Evita que varios celulares reconectem no mesmo instante apos uma queda.
    final jitter = _sorteioConsultas.nextInt(5000);
    _proximaConsultaEstado = DateTime.now().add(
      Duration(milliseconds: segundos * 1000 + jitter),
    );
  }

  // O envio automatico e as acoes de recuperacao compartilham a mesma fila.
  // Assim nao arquivamos/devolvemos um pedido enquanto o HTTP esta em voo.
  Future<T> _operacaoExclusiva<T>(Future<T> Function() acao) {
    final resultado = _filaOperacoes.then((_) => acao());
    _filaOperacoes =
        resultado.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return resultado;
  }

  /// Aguarda somente a preparacao ja iniciada, sem atrasar o envio de pedidos.
  @visibleForTesting
  Future<void> aguardarPreparacaoOffline() async {
    await _preparandoDados;
  }

  /// O commit local ja ocorreu. Aguarda brevemente o recibo deste Delivery,
  /// sem cancelar o HTTP nem prender a finalizacao durante uma queda de rede.
  Future<void> enviarDeliveryAoFinalizar(String idOperacao,
      {Duration espera = const Duration(milliseconds: 1200)}) async {
    await configurar();
    if (_descartado || escopo.isEmpty) return;
    final alvo = escopo;
    final chave = '$alvo:$idOperacao';
    final recebimento =
        _recebimentosDelivery.putIfAbsent(chave, () => Completer<void>());
    try {
      final op = (await banco.db.query('operacoes',
              where: 'escopo = ? AND id = ? AND acao = ?',
              whereArgs: [alvo, idOperacao, 'delivery'],
              limit: 1))
          .firstOrNull;
      if (op == null || op['estado'] == 'concluido') return;
      final rota = jsonDecode(
              await banco.ler(PedidosNaRede.chave(alvo, idOperacao)) ?? '{}')
          as Map;
      unawaited(enviarPendentes());
      if (rota['recebido'] == true || espera <= Duration.zero) return;
      await recebimento.future.timeout(espera, onTimeout: () {});
    } finally {
      if (identical(_recebimentosDelivery[chave], recebimento)) {
        _recebimentosDelivery.remove(chave);
      }
    }
  }

  void _deliveryRecebido(String alvo, String id) {
    final recebimento = _recebimentosDelivery['$alvo:$id'];
    if (recebimento != null && !recebimento.isCompleted) recebimento.complete();
  }

  void _liberarRecebimentosDelivery() {
    for (final recebimento in _recebimentosDelivery.values) {
      if (!recebimento.isCompleted) recebimento.complete();
    }
    _recebimentosDelivery.clear();
  }

  Future<void> enviarPendentes() {
    // Nao perde um pedido salvo enquanto outro envio esta terminando. Antes,
    // a chamada nova apenas recebia o Future do ciclo antigo e podia aguardar
    // o temporizador de 15 segundos para ser encontrada.
    _retentativaEnvio?.cancel();
    _retentativaEnvio = null;
    _envioSolicitado = true;
    return _enviando ??= _processarEnviosSolicitados();
  }

  void _agendarRetentativaEnvio() {
    _retentativaEnvio?.cancel();
    _retentativaEnvio = null;
    if (_descartado || pendencias.isEmpty) return;
    final agora = DateTime.now().millisecondsSinceEpoch;
    int? proxima;
    for (final operacao in pendencias) {
      if (operacao['estado'] == 'conflito' ||
          operacao['estado'] == 'arquivado' ||
          operacao['estado'] == 'concluido') {
        continue;
      }
      final instante = operacao['proxima'] as int? ?? 0;
      if (instante > agora && (proxima == null || instante < proxima)) {
        proxima = instante;
      }
    }
    if (proxima == null) return;
    final restante = proxima - agora;
    final atraso = Duration(milliseconds: restante > 60000 ? 60000 : restante);
    _retentativaEnvio = Timer(atraso, () {
      _retentativaEnvio = null;
      if (!_descartado) unawaited(enviarPendentes());
    });
  }

  Future<void> _processarEnviosSolicitados() async {
    try {
      do {
        _envioSolicitado = false;
        var alvo = escopo;
        try {
          await configurar();
          alvo = escopo;
          if (alvo.isNotEmpty) {
            final url = servidor;
            await _operacaoExclusiva(() => ExecucaoSegundoPlano.executar(
                () => _enviarPendentes(alvo, url)));
          }
        } on DioException catch (e) {
          if (alvo != escopo || _descartado) continue;
          if (CacheConsultas.falhaDeConexao(e)) {
            online = false;
            _pedidosRede.apiIndisponivel = true;
          } else if (!_respostaTemporaria(e)) {
            _erroDeEnvio =
                _acessoRecusado(e) ? _acessoNaoAutorizado : _falhaEnvio;
          }
        } catch (_) {
          if (alvo != escopo || _descartado) continue;
          _erroDeEnvio = _envioPendente;
        }
      } while (_envioSolicitado && !_descartado);
    } finally {
      await _pedidosRede.processar();
      await _recarregarPendencias();
      _enviando = null;
      _notificar();
      // Cobre a janela minima entre a ultima verificacao do laco e a limpeza
      // de _enviando.
      if (_envioSolicitado && !_descartado) {
        unawaited(enviarPendentes());
      } else {
        // Respeita o backoff da falha, mas nao fica dependente do ciclo geral
        // de 15 segundos. A primeira nova tentativa ocorre no instante exato.
        _agendarRetentativaEnvio();
      }
    }
  }

  static bool _respostaTemporaria(DioException erro) =>
      const {429, 500}.contains(erro.response?.statusCode);

  static bool _acessoRecusado(DioException erro) =>
      const {401, 403}.contains(erro.response?.statusCode);

  Future<void> _sincronizar() async {
    String? alvo;
    try {
      await configurar();
      if (escopo.isEmpty) return;
      // A recuperacao da cozinha nao depende das consultas do cardapio.
      unawaited(socket.processarImpressoesPendentes());
      alvo = escopo;
      final url = servidor;
      final empresa = usuario.usuario!.empresa;
      final idUsuario = usuario.usuario!.id;
      final chaveCarrinhos = banco.chaveCarrinhos;
      final identidades = await _identidadesRascunhos(alvo, empresa!);
      // Operacoes salvas antes de fechar o aplicativo saem primeiro. Antes, o
      // POST aguardava toda a consulta de estado e podia parecer parado ao
      // reabrir o app em uma rede ou base mais carregada.
      await enviarPendentes();
      final estado = await api.cliente.get('sincronizacao/estado.php',
          queryParameters: {'empresa': empresa, 'id_usuario': idUsuario},
          options: _opcoes(url));
      if (alvo != escopo || usuario.usuario == null) return;
      if (estado.data is! Map || estado.data['protocolo'] != 1) {
        throw StateError('O servidor precisa da atualizacao de sincronizacao.');
      }
      online = true;
      _pedidosRede.apiIndisponivel = false;
      _erroDaConsulta = null;
      _aguardandoRespostaServidor = false;
      _registrarSucessoConsultaEstado();
      api.cache?.confirmarConexao();
      final estadoAtual = jsonEncode(estado.data);
      final estadoMudou = estadoAtual != _estadoNotificado;
      await banco.gravar('estado:$alvo', estadoAtual);
      if (estado.data['sucesso'] == true &&
          estado.data['atendimentos'] is Map) {
        await ArmazenamentoCarrinhos.instancia.conferirRascunhosNoServidor(
            chaveDocumento: chaveCarrinhos,
            empresa: empresa,
            identidadesConsultadas: identidades,
            atendimentos: estado.data['atendimentos'] as Map);
      }
      if (estado.data['offline_delivery'] == 1) {
        unawaited(_preparacaoDelivery.preparar(
            escopo: alvo,
            servidor: url,
            empresa: empresa,
            usuario: idUsuario!));
      }
      if (alvo != escopo || usuario.usuario == null) return;
      // A preparacao da copia offline nao bloqueia pedidos, estado nem telas.
      _prepararDados();
      ultimaAtualizacao = DateTime.now();
      await banco.gravar(
          'ultima-sincronizacao:$alvo', ultimaAtualizacao!.toIso8601String());
      if (alvo != escopo || _descartado) return;
      _estadoNotificado = estadoAtual;
      if (estadoMudou) aoAtualizarTelas?.call();
    } on DioException catch (e) {
      if (alvo != escopo) return;
      _registrarFalhaConsultaEstado();
      _aguardandoRespostaServidor = _respostaTemporaria(e);
      if (CacheConsultas.falhaDeConexao(e)) {
        online = false;
        _pedidosRede.apiIndisponivel = true;
      } else if (!_aguardandoRespostaServidor) {
        _erroDaConsulta = _acessoRecusado(e)
            ? _acessoNaoAutorizado
            : 'Não foi possível sincronizar. Verifique a atualização do servidor.';
      }
    } catch (e, pilha) {
      if (alvo != null && alvo != escopo) return;
      ServicoDiagnostico.instancia.registrar(
          origem: 'sincronizacao.estado',
          mensagem: e.toString(),
          pilha: pilha,
          dados: {'escopo': alvo});
      _registrarFalhaConsultaEstado();
      _aguardandoRespostaServidor = false;
      _erroDaConsulta = e is StateError
          ? e.message.toString()
          : 'Não foi possível sincronizar.';
    } finally {
      await _recarregarPendencias();
      _notificar();
    }
  }

  void _prepararDados() {
    if (_preparandoDados != null ||
        _descartado ||
        !online ||
        escopo.isEmpty ||
        usuario.usuario == null) {
      return;
    }
    if (_proximaPreparacao?.isAfter(DateTime.now()) == true) return;
    final alvo = escopo;
    final url = servidor;
    final empresa = usuario.usuario!.empresa!;
    final idUsuario = usuario.usuario!.id!;
    final cancelamento = _cancelamentoPreparacao = CancelToken();
    final agora = DateTime.now();
    _preparandoDados = () async {
      try {
        // Somente uma consulta auxiliar por vez em cada aparelho. As operacoes
        // do usuario e os pedidos duraveis continuam em suas filas independentes.
        final tarefas = <Future<void> Function()>[
          if (_ultimoCatalogo == null ||
              agora.difference(_ultimoCatalogo!) >= const Duration(minutes: 2))
            () => _carregarCatalogo(alvo, url, empresa, idUsuario),
          if (_ultimasListas == null ||
              agora.difference(_ultimasListas!) >= const Duration(minutes: 1))
            () => _atualizarConsultas(alvo, url, empresa, idUsuario),
          if (_ultimasFormasPagamento == null ||
              agora.difference(_ultimasFormasPagamento!) >=
                  const Duration(minutes: 5))
            () => _prepararFormasPagamento(alvo, url, empresa, idUsuario),
          if (_ultimosClientesCompletos == null ||
              agora.difference(_ultimosClientesCompletos!) >=
                  const Duration(minutes: 5))
            () => _prepararClientesCompletos(alvo, url, empresa, idUsuario),
        ];
        for (final tarefa in tarefas) {
          if (_descartado || alvo != escopo || cancelamento.isCancelled) return;
          try {
            await tarefa();
          } on DioException catch (erro) {
            if (CacheConsultas.falhaDeConexao(erro) ||
                CancelToken.isCancel(erro)) {
              rethrow;
            }
            // Falha de um recurso nao impede preparar os demais.
          } catch (_) {
            // Preservar o retrato valido de cada recurso independentemente.
          }
        }
        if (alvo == escopo && !_descartado) {
          _falhasPreparacao = 0;
          _proximaPreparacao = null;
        }
      } on DioException catch (erro) {
        if (alvo != escopo || _descartado || CancelToken.isCancel(erro)) return;
        if (CacheConsultas.falhaDeConexao(erro)) {
          // Nao reiniciar milhares de consultas a cada pulso quando o Wi-Fi cai.
          _falhasPreparacao = (_falhasPreparacao + 1).clamp(1, 4);
          final segundos = 30 * (1 << (_falhasPreparacao - 1));
          _proximaPreparacao = DateTime.now().add(Duration(seconds: segundos));
          cancelamento.cancel('Preparacao offline adiada apos falha de rede.');
        }
      } catch (_) {
        // Preserva o retrato anterior; nao interrompe a fila duravel nem
        // transforma manutencao auxiliar em bloqueio da tela.
      } finally {
        if (identical(_cancelamentoPreparacao, cancelamento)) {
          _cancelamentoPreparacao = null;
        }
        _preparandoDados = null;
        _notificar();
        if (!_descartado && alvo != escopo) _prepararDados();
      }
    }();
  }

  Future<void> _prepararFormasPagamento(
      String alvo, String url, String empresa, String idUsuario) async {
    final geracao = _geracaoPagamentos;
    for (final rota in ['listar_datas_vendas', 'listar_bancos']) {
      if (alvo != escopo || _descartado) return;
      final resposta = await api.cliente.get('tela_nfe_saida/$rota.php',
          queryParameters: rota == 'listar_bancos'
              ? {'id_empresa': empresa, 'id_usuario': idUsuario}
              : {'empresa': empresa},
          cancelToken: _cancelamentoPreparacao,
          options: _opcoes(url, preparacao: true));
      if (alvo != escopo || _descartado) return;
      await banco.guardarConsulta(
          alvo, CacheConsultas.chave(resposta.requestOptions), resposta.data);
    }
    if (alvo == escopo && !_descartado) {
      _ultimasFormasPagamento =
          geracao == _geracaoPagamentos ? DateTime.now() : null;
    }
  }

  Future<void> _prepararClientesCompletos(
      String alvo, String url, String empresa, String idUsuario) async {
    final inicio = DateTime.now().millisecondsSinceEpoch;
    final clientes = <Map<String, dynamic>>[];
    final ids = <String>{};
    String? cursor;
    do {
      final resposta = await api.cliente.get('comandas/listar_clientes.php',
          queryParameters: {
            'empresa': empresa,
            'id_usuario': idUsuario,
            'pesquisa': '',
            'paginado': '1',
            if (cursor != null) 'antes_id': cursor
          },
          cancelToken: _cancelamentoPreparacao,
          options: _opcoes(url, preparacao: true));
      if (alvo != escopo || _descartado) return;
      if (resposta.data is! Map ||
          resposta.data['dados'] is! List ||
          resposta.data['tem_mais'] is! bool) {
        throw StateError('Listagem offline de clientes incompleta.');
      }
      final pagina = Map<String, dynamic>.from(resposta.data as Map);
      final dados = (pagina['dados'] as List)
          .map((c) => Map<String, dynamic>.from(c as Map))
          .toList();
      final limite = int.tryParse(cursor ?? '');
      for (final cliente in dados) {
        final id = '${cliente['id']}';
        final numero = int.tryParse(id);
        if (numero == null ||
            numero <= 0 ||
            (limite != null && numero >= limite) ||
            !ids.add(id)) {
          throw StateError('Paginacao de clientes invalida.');
        }
      }
      final proximo = pagina['proximo_id']?.toString();
      if (pagina['tem_mais'] == true &&
          (dados.isEmpty ||
              proximo != '${dados.last['id']}' ||
              (int.tryParse(proximo ?? '') ?? 0) <= 0)) {
        throw StateError('Paginacao de clientes invalida.');
      }
      // A primeira pagina ja pode ser usada se a rede cair antes das demais.
      // O retrato completo anterior permanece ate concluir a nova listagem.
      await banco.guardarConsultaPreparada(alvo,
          CacheConsultas.chave(resposta.requestOptions), resposta.data, inicio);
      clientes.addAll(dados);
      cursor = pagina['tem_mais'] == true ? proximo : null;
    } while (cursor != null);
    if (alvo != escopo || _descartado) return;
    await banco.gravar('clientes-completos:$alvo', jsonEncode(clientes));
    for (final cliente in clientes) {
      if (alvo != escopo || _descartado) return;
      final resposta =
          await api.cliente.get('enderecos_clientes/listar_por_cliente.php',
              queryParameters: {
                'empresa': empresa,
                'id_usuario': idUsuario,
                'cliente': cliente['id'],
                'pesquisa': ''
              },
              cancelToken: _cancelamentoPreparacao,
              options: _opcoes(url, preparacao: true));
      if (alvo != escopo || _descartado) return;
      if (resposta.data is! List) {
        throw StateError('Enderecos offline incompletos.');
      }
      await banco.guardarConsulta(
          alvo, CacheConsultas.chave(resposta.requestOptions), resposta.data);
    }
    if (alvo == escopo && !_descartado) {
      _ultimosClientesCompletos = DateTime.now();
    }
  }

  Future<void> _recarregarPendencias() async {
    final alvo = escopo;
    if (alvo.isEmpty || _descartado) return;
    try {
      final itens = await banco.operacoes(alvo);
      final itensRede = <Map<String, Object?>>[];
      for (final item in itens) {
        final texto = await banco
            .ler(ProtocoloPedidosRede.chaveRota(alvo, item['id'] as String));
        final rede = texto == null ? null : jsonDecode(texto) as Map;
        itensRede.add({
          ...item,
          if (rede != null) ...{
            'recebidoNaRede': rede['recebido'] == true,
            'erroRede': rede['erro'],
          }
        });
      }
      final rascunhos = await rascunhosBloqueados();
      if (alvo == escopo && !_descartado) {
        pendencias = itensRede;
        _rascunhosParaConferir = rascunhos.length;
        _erroDeLeituraLocal = null;
      }
    } catch (_) {
      if (alvo == escopo && !_descartado) {
        _erroDeLeituraLocal =
            'Não foi possível acessar os pedidos salvos. Verifique o armazenamento do aparelho.';
      }
    }
  }

  Future<Map<String, String>> _identidadesRascunhos(
      String alvo, String empresa) async {
    final carrinhos =
        jsonDecode(await banco.ler(banco.chaveCarrinhos) ?? '{}') as Map;
    final identidades = <String, String>{};
    for (final carrinho in carrinhos.values.whereType<Map>()) {
      if (carrinho['empresa'] != empresa ||
          !['mesa', 'comanda'].contains(carrinho['tipo'])) {
        continue;
      }
      final id = '${carrinho['idAtendimento'] ?? ''}';
      if (AtendimentosLocais.local(id)) {
        final abertura = await AtendimentosLocais(banco, alvo).abertura(id);
        final real = abertura == null
            ? null
            : AtendimentosLocais.recibo(abertura)['id_comanda_pedido'];
        if (real != null) identidades[id] = '$real';
      } else if ((int.tryParse(id) ?? 0) > 0) {
        identidades[id] = id;
      }
    }
    return identidades;
  }

  Future<void> arquivarConflito(String id) async {
    await configurar();
    final alvo = escopo;
    await _operacaoExclusiva(() => banco.db.transaction((tx) async {
          if (alvo.isEmpty || alvo != escopo) return;
          final operacao = (await tx.query('operacoes',
                  where: 'id = ? AND escopo = ? AND estado = ?',
                  whereArgs: [id, alvo, 'conflito']))
              .firstOrNull;
          if (operacao == null) return;
          await tx.update('operacoes', {'estado': 'arquivado'},
              where: 'id = ?', whereArgs: [id]);
          if (operacao['acao'] == 'abertura' ||
              SegurancaPendencias.conflitoDefinitivo(operacao)) {
            await tx.update(
                'operacoes',
                {
                  'estado': 'conflito',
                  'codigo_erro': 'origem_nao_confirmada',
                  'erro':
                      'O atendimento original foi encerrado ou descartado. Confira os produtos antes de excluir a sincronizacao.'
                },
                where: "escopo = ? AND atendimento = ? AND estado = 'pendente'",
                whereArgs: [alvo, operacao['atendimento']]);
          }
        }));
    await _recarregarPendencias();
    _notificar();
  }

  Future<bool> reenviarParaServidor(String id,
      {String? senhaCancelamento}) async {
    if (_descartado) return false;
    await configurar();
    if (escopo.isEmpty || _descartado) return false;
    final alvo = escopo;
    await _operacaoExclusiva(() async {
      if (alvo != escopo || _descartado) return;
      final operacao = (await banco.db.query(
        'operacoes',
        where:
            "id = ? AND escopo = ? AND estado NOT IN ('concluido', 'arquivado')",
        whereArgs: [id, alvo],
        limit: 1,
      ))
          .firstOrNull;
      if (operacao == null) return;
      if (SegurancaPendencias.conflitoDefinitivo(operacao)) {
        throw StateError('Este atendimento nao pode mais receber este pedido.');
      }
      if (CancelamentosDeliveryOffline.precisaCorrigirSenha(operacao)) {
        if (senhaCancelamento == null) {
          throw StateError('Informe a senha Admin para reenviar.');
        }
        await CancelamentosDeliveryOffline(banco, alvo)
            .corrigirSenha(operacao, senhaCancelamento);
        return;
      }
      if (senhaCancelamento != null) return;
      final recusada = operacao['estado'] == 'conflito';
      final atualizadas = await banco.db.update(
        'operacoes',
        {
          if (recusada) ...{
            'estado': 'pendente',
            'dados': jsonEncode(
                _normalizarDadosOperacao(AtendimentosLocais.dados(operacao))),
            'tentativas': 0,
          },
          'erro': null,
          'codigo_erro': null,
          'proxima': 0,
        },
        where:
            "id = ? AND escopo = ? AND estado NOT IN ('concluido', 'arquivado')",
        whereArgs: [id, alvo],
      );
      if (atualizadas == 0) return;
    });
    await _recarregarPendencias();
    _notificar();
    await enviarPendentes();
    if (alvo != escopo || _descartado) return false;
    final resultado = await banco.db.query('operacoes',
        columns: ['estado'],
        where: 'id = ? AND escopo = ?',
        whereArgs: [id, alvo],
        limit: 1);
    return resultado.firstOrNull?['estado'] == 'concluido';
  }

  Future<void> voltarPedidoParaCarrinho(String id) async {
    if (_descartado) return;
    await configurar();
    if (escopo.isEmpty || _descartado) return;
    final alvo = escopo;
    final chaveDocumento = banco.chaveCarrinhos;
    final empresa = usuario.usuario!.empresa!;
    await _operacaoExclusiva(() async {
      if (alvo != escopo || _descartado) return;
      final operacao = (await banco.db.query(
        'operacoes',
        where:
            "id = ? AND escopo = ? AND estado NOT IN ('concluido', 'arquivado')",
        whereArgs: [id, alvo],
        limit: 1,
      ))
          .firstOrNull;
      if (operacao == null) {
        throw StateError('Pedido nao encontrado na fila do aparelho.');
      }
      if (!SegurancaPendencias.podeRecuperar(operacao)) {
        throw StateError(
            'Este envio pode ja ter sido recebido, ou o atendimento foi encerrado. Confira a sincronizacao.');
      }
      final dados = AtendimentosLocais.dados(operacao);
      final produtos = normalizarProdutosParaEnvio(dados['produtos'])
          .map(Modelowordprodutos.fromMap)
          .map((produto) => produto..conferidoNoCarrinho = false)
          .toList();
      if (produtos.isEmpty) {
        throw StateError('Nao foi possivel recuperar os itens desse pedido.');
      }
      final acao = operacao['acao']?.toString() ?? '';
      final tipo =
          (dados['tipo'] ?? (acao == 'venda' ? 'balcao' : '')).toString();
      if (!['mesa', 'comanda', 'balcao'].contains(tipo)) {
        throw StateError('Esse tipo de pedido nao pode voltar ao carrinho.');
      }
      final idAtendimento = tipo == 'balcao'
          ? '0'
          : (dados['id_comanda_pedido'] ?? operacao['atendimento'] ?? '')
              .toString();
      final idRecurso = tipo == 'mesa'
          ? (dados['id_mesa'] ?? '').toString()
          : tipo == 'comanda'
              ? (dados['id_comanda'] ?? '').toString()
              : '';
      final contexto = ContextoCarrinho(
        empresa: empresa,
        tipo: tipo,
        idAtendimento: idAtendimento,
        idRecurso: idRecurso,
      );
      await ArmazenamentoCarrinhos.instancia.recuperarOperacao(
        id: id,
        escopo: alvo,
        chaveDocumento: chaveDocumento,
        contexto: contexto,
        produtos: produtos,
      );
    });
    await _recarregarPendencias();
    aoAtualizarTelas?.call();
    _notificar();
  }

  Future<void> arquivarRascunho(Map<String, dynamic> rascunho) async {
    await configurar();
    if (escopo.isEmpty || rascunho['empresa'] != usuario.usuario?.empresa) {
      return;
    }
    final alvo = escopo;
    final chaveDocumento = banco.chaveCarrinhos;
    await _operacaoExclusiva(() async {
      if (alvo != escopo) return;
      await ArmazenamentoCarrinhos.instancia.arquivarRascunhoBloqueado(
        contexto: ContextoCarrinho.fromMap(rascunho),
        chaveDocumento: chaveDocumento,
      );
    });
    await _recarregarPendencias();
    aoAtualizarTelas?.call();
    _notificar();
  }

  Future<List<Map<String, dynamic>>> rascunhosBloqueados() async {
    final dados =
        jsonDecode(await banco.ler(banco.chaveCarrinhos) ?? '{}') as Map;
    return dados.values
        .whereType<Map>()
        .where((r) =>
            r['empresa'] == usuario.usuario?.empresa &&
            (r['encerrado'] == true || r['bloqueado'] == true) &&
            ((r['itens'] as List? ?? []).isNotEmpty ||
                (r['recorrentes'] as List? ?? []).isNotEmpty))
        .map((r) => Map<String, dynamic>.from(r))
        .toList();
  }

  // Recupera tambem pedidos aceitos antes do clique em Preparar ou por uma
  // versao anterior da API. Concluir a venda nao apaga a etapa da copia LAN.
  Future<void> _reconciliarPreparosDelivery(String alvo, String url) async {
    final cancelados =
        await CancelamentosDeliveryOffline(banco, alvo).pedidosOcultos();
    final operacoes = await banco.db.query('operacoes',
        where:
            "escopo = ? AND acao = 'delivery' AND estado IN ('registrado', 'concluido')",
        whereArgs: [alvo]);
    for (final op in operacoes) {
      if (CancelamentosDeliveryOffline.afetaOperacao(op, cancelados)) continue;
      if (_descartado || escopo != alvo || usuario.usuario == null) return;
      final recibo = jsonDecode(op['resposta'] as String? ?? '{}') as Map;
      if (recibo['etapa_rede_confirmada'] == true) continue;
      final id = op['id'] as String;
      final preparo = await _pedidosRede.preparoParaApi(alvo, id);
      if (preparo == null) continue;
      final rota =
          jsonDecode(await banco.ler(PedidosNaRede.chave(alvo, id)) ?? '{}')
              as Map;
      final dados = jsonDecode(op['dados'] as String) as Map;
      try {
        final resposta =
            await api.cliente.post('delivery/confirmar_preparo_rede.php',
                data: jsonEncode({
                  'empresa': dados['empresa'],
                  'id_usuario': dados['id_usuario'],
                  'id_operacao': id,
                  'executor_impressao_rede': rota['executor'],
                  'impressoes': preparo['impressoes'],
                }),
                options: _opcoes(url));
        if (resposta.data is! Map ||
            resposta.data['sucesso'] != true ||
            resposta.data['etapaConfirmada'] != true ||
            '${resposta.data['idDelivery']}' != '${recibo['idDelivery']}') {
          throw StateError('A etapa do Delivery aguarda confirmacao na API.');
        }
        await banco.atualizarOperacao(id, {
          'resposta': jsonEncode({...recibo, 'etapa_rede_confirmada': true})
        });
        if (escopo == alvo && !_descartado) {
          socket.write(jsonEncode({'tipo': 'Delivery'}));
          aoAtualizarTelas?.call();
        }
      } catch (erro) {
        // Uma etapa antiga pendente nao bloqueia novas vendas. A copia e
        // os mesmos IDs permanecem duraveis ate a proxima tentativa.
        debugPrint('[PEDIDO_REDE] Preparo aguardando API: $erro');
      }
    }
  }

  Future<void> _enviarPendentes(String alvo, String url) async {
    final cancelados =
        await CancelamentosDeliveryOffline(banco, alvo).pedidosOcultos();
    // Uma operacao antiga aguardando a API nao segura a cozinha das seguintes.
    for (final op in await banco.operacoes(alvo)) {
      if (_descartado || escopo != alvo) return;
      if (op['estado'] == 'pendente' &&
          !CancelamentosDeliveryOffline.afetaOperacao(op, cancelados)) {
        await _pedidosRede.preparar(op);
      }
    }
    unawaited(_pedidosRede.processar());
    final bloqueados = <String>{};
    final fila = await banco.operacoes(alvo);
    // O cancelamento precede preparos antigos do mesmo pedido. Uma venda
    // cancelada nao volta para a cozinha quando a conexao retorna.
    final operacoes = [
      ...fila.where((op) => op['acao'] == 'cancelar_delivery'),
      ...fila.where((op) => op['acao'] != 'cancelar_delivery'),
    ];
    for (var op in operacoes) {
      if (_descartado || escopo != alvo || usuario.usuario == null) return;
      final id = op['id'] as String;
      final atendimento = op['atendimento'] as String;
      ServicoDiagnostico.instancia.lembrarOperacao(id, op);
      if (op['acao'] == 'cancelar_delivery' && op['estado'] == 'conflito') {
        // Uma senha recusada nao segura nova autorizacao do mesmo pedido.
        continue;
      }
      if (op['acao'] != 'cancelar_delivery' &&
          CancelamentosDeliveryOffline.afetaOperacao(op, cancelados)) {
        continue;
      }
      if (op['estado'] == 'conflito') {
        bloqueados.add(atendimento);
        continue;
      }
      final dadosOriginais = AtendimentosLocais.dados(op);
      if (op['acao'] == 'recebimento' && op['estado'] != 'registrado') {
        final dependencias = <String>{
          ...List<String>.from(dadosOriginais['dependencias'] as List? ?? []),
          if (dadosOriginais['id_abertura'] != null)
            dadosOriginais['id_abertura'] as String,
        };
        var aguardando = false;
        var conflito = false;
        for (final dependencia in dependencias) {
          final origem = (await banco.db.query('operacoes',
                  where: 'escopo = ? AND id = ?',
                  whereArgs: [alvo, dependencia]))
              .firstOrNull;
          if (origem == null ||
              ['conflito', 'arquivado'].contains(origem['estado'])) {
            conflito = true;
          }
          if (origem?['estado'] != 'concluido' &&
              origem?['estado'] != 'registrado') {
            aguardando = true;
          }
        }
        if (conflito) {
          await banco.atualizarOperacao(id, {
            'estado': 'conflito',
            'codigo_erro': 'origem_nao_confirmada',
            'erro':
                'A abertura ou os itens não foram confirmados. Confira este recebimento.'
          });
          bloqueados.add(atendimento);
          continue;
        }
        if (aguardando) {
          bloqueados.add(atendimento);
          continue;
        }
      }
      if (op['acao'] == 'venda' && dadosOriginais['id_venda_origem'] != null) {
        final origem = (await banco.db.query('operacoes',
                where: 'escopo = ? AND id = ?',
                whereArgs: [alvo, dadosOriginais['id_venda_origem']]))
            .firstOrNull;
        if (origem == null ||
            ['conflito', 'arquivado'].contains(origem['estado'])) {
          await banco.atualizarOperacao(id, {
            'estado': 'conflito',
            'codigo_erro': 'origem_nao_confirmada',
            'erro':
                'A venda original nao foi confirmada. Confira este pagamento.'
          });
          bloqueados.add(atendimento);
          continue;
        }
        if (origem['estado'] != 'concluido') continue;
      }
      if (op['acao'] == 'produtos' && AtendimentosLocais.local(atendimento)) {
        final abertura =
            await AtendimentosLocais(banco, alvo).abertura(atendimento);
        if (abertura == null ||
            ['conflito', 'arquivado'].contains(abertura['estado'])) {
          await banco.atualizarOperacao(id, {
            'estado': 'conflito',
            'codigo_erro': 'origem_nao_confirmada',
            'erro':
                'A abertura original nao foi confirmada. Confira este pedido.'
          });
          bloqueados.add(atendimento);
          continue;
        }
        if (abertura['estado'] != 'concluido') continue;
      }
      if (bloqueados.contains(atendimento)) {
        bloqueados.add(atendimento);
        continue;
      }
      if ((op['proxima'] as int) > DateTime.now().millisecondsSinceEpoch) {
        bloqueados.add(atendimento);
        continue;
      }
      if (op['estado'] != 'registrado') {
        final executorRede = await _pedidosRede.preparar(op);
        if (_descartado || escopo != alvo || usuario.usuario == null) return;
        // O preparo e a rota do PC sao persistidos antes da primeira tentativa.
        op = (await banco.db
                .query('operacoes', where: 'id = ?', whereArgs: [id]))
            .single;
        var dados = jsonDecode(op['dados'] as String) as Map<String, dynamic>;
        if (op['tentativas'] == 0) {
          final normalizados = _normalizarDadosOperacao(dados);
          if (op['acao'] == 'recebimento' && dados['id_abertura'] != null) {
            final abertura = (await banco.db.query('operacoes',
                    where: 'escopo = ? AND id = ?',
                    whereArgs: [alvo, dados['id_abertura']]))
                .single;
            final recibo = AtendimentosLocais.recibo(abertura);
            normalizados['id'] = recibo['id_comanda_pedido'].toString();
            normalizados['recebimento_offline'] = {
              ...Map<String, dynamic>.from(dados['recebimento_offline']),
              'versao_atendimento': recibo['versao_atendimento']
            };
          }
          if (jsonEncode(normalizados) != jsonEncode(dados)) {
            await banco
                .atualizarOperacao(id, {'dados': jsonEncode(normalizados)});
            dados = normalizados;
          }
        }
        final tentativas = (op['tentativas'] as int) + 1;
        await banco.atualizarOperacao(id, {'tentativas': tentativas});
        final preparoRede = await _pedidosRede.preparoParaApi(alvo, id);
        Response resposta;
        try {
          if (op['acao'] == 'recebimento') {
            resposta = await api.cliente.post(
              dados['tipo'] == 'Mesa'
                  ? 'mesas/pagar_pedido.php'
                  : 'comandas/pagar_pedido.php',
              data: jsonEncode(dados),
              options: _opcoes(url),
            );
            if (resposta.data is Map && resposta.data['sucesso'] == false) {
              await banco.atualizarOperacao(id, {
                'estado': 'conflito',
                'codigo_erro': 'recebimento_nao_confirmado',
                'erro': resposta.data['mensagem']?.toString() ??
                    'Confira este recebimento com o responsável.'
              });
              bloqueados.add(atendimento);
              continue;
            }
          } else {
            resposta = await api.cliente.post('sincronizacao/operacao.php',
                data: jsonEncode({
                  'id_operacao': id,
                  'acao': op['acao'],
                  'empresa': dados['empresa'],
                  'id_usuario': dados['id_usuario'],
                  if (executorRede != null)
                    'executor_impressao_rede': executorRede,
                  if (preparoRede != null) 'preparo_rede': preparoRede,
                  'impressoes': jsonDecode(op['impressoes'] as String),
                  'dados': dados
                }),
                options: _opcoes(url));
          }
        } on DioException catch (e) {
          final mensagem = e.response?.data;
          final rejeicaoCancelamento = op['acao'] == 'cancelar_delivery' &&
              (e.response?.statusCode ?? 0) >= 400 &&
              (e.response?.statusCode ?? 0) < 500 &&
              !{408, 429}.contains(e.response?.statusCode);
          if ((e.response?.statusCode == 409 ||
                  e.response?.statusCode == 422 ||
                  rejeicaoCancelamento) &&
              mensagem is Map &&
              (mensagem['protocolo'] == 1 || op['acao'] == 'recebimento') &&
              mensagem['sucesso'] == false) {
            await banco.atualizarOperacao(id, {
              'estado': 'conflito',
              'codigo_erro': mensagem['codigo']?.toString(),
              'erro': mensagem['mensagem']?.toString() ??
                  'O atendimento mudou. Confira este pedido com o responsavel.'
            });
            bloqueados.add(atendimento);
            continue;
          }
          final expoente = tentativas <= 1
              ? 0
              : tentativas - 1 > 6
                  ? 6
                  : tentativas - 1;
          final potencia = 1 << expoente;
          final segundos = potencia > 60 ? 60 : potencia;
          // Espalha levemente as repeticoes para muitos aparelhos nao
          // atingirem o servidor no mesmo milissegundo depois de uma queda.
          final jitter =
              id.codeUnits.fold<int>(0, (soma, item) => soma + item) % 300;
          await banco.atualizarOperacao(id, {
            'proxima': DateTime.now()
                .add(Duration(milliseconds: segundos * 1000 + jitter))
                .millisecondsSinceEpoch,
            'erro': mensagem is Map &&
                    mensagem['protocolo'] == 1 &&
                    mensagem['sucesso'] == false
                ? mensagem['mensagem']?.toString() ??
                    'A API nao confirmou o pedido. O envio sera tentado novamente.'
                : CacheConsultas.falhaDeConexao(e)
                    ? 'Sem conexao com a API. O pedido continua salvo no aparelho.'
                    : 'A API nao confirmou o pedido. O envio sera tentado novamente.',
          });
          unawaited(_pedidosRede.processar());
          rethrow;
        }
        final resultado = resposta.data is Map
            ? Map<String, dynamic>.from(resposta.data)
            : resposta.data;
        // Exige o protocolo e o mesmo recibo, inclusive depois de resposta perdida.
        if (resultado is! Map ||
            resultado['protocolo'] != 1 ||
            resultado['id_operacao'] != id ||
            resultado['sucesso'] != true) {
          throw StateError('O servidor nao confirmou o pedido com seguranca.');
        }
        if (op['acao'] == 'abertura' &&
            ((int.tryParse('${resultado['id_comanda_pedido']}') ?? 0) <= 0 ||
                '${resultado['versao_atendimento'] ?? ''}'.isEmpty ||
                numeroPedidoOperacionalConfirmado(resultado['numeroPedido']) ==
                    null)) {
          throw StateError(
              'O servidor nao confirmou a identidade da abertura.');
        }
        if (op['acao'] == 'recebimento') {
          final esperado = dados['recebimento_offline'] as Map;
          final pagoEsperado =
              (esperado['pago_antes_centavos'] as num).toInt() +
                  ((double.parse('${dados['valor_lancamento']}') -
                              double.parse('${dados['valortroco']}')) *
                          100)
                      .round();
          final pagoConfirmado =
              ((double.tryParse('${resultado['somaValorHistorico']}') ?? -1) *
                      100)
                  .round();
          if (pagoConfirmado != pagoEsperado ||
              (pagoEsperado == esperado['total_centavos'] &&
                  (resultado['finalizouPedido']?.toString() != '1' ||
                      (int.tryParse('${resultado['idVenda']}') ?? 0) <= 0))) {
            throw StateError(
                'O servidor não confirmou o saldo deste recebimento.');
          }
        }
        resultado['confirmado_em'] = DateTime.now().millisecondsSinceEpoch;
        if (op['acao'] == 'venda' &&
            ((int.tryParse('${resultado['idVenda']}') ?? 0) <= 0 ||
                numeroPedidoOperacionalConfirmado(resultado['numeroPedido']) ==
                    null)) {
          throw StateError('O servidor nao confirmou a identidade da venda.');
        }
        if (op['acao'] == 'delivery' &&
            ((int.tryParse('${resultado['idDelivery']}') ?? 0) <= 0 ||
                numeroPedidoOperacionalConfirmado(resultado['numeroPedido']) ==
                    null)) {
          throw StateError(
              'O servidor nao confirmou a identidade do Delivery.');
        }
        final statusFinalConfirmado =
            const {'Cancelado', 'Recusado'}.contains(resultado['status']);
        if (op['acao'] == 'cancelar_delivery' &&
            (resultado['idDelivery']?.toString() != atendimento ||
                !statusFinalConfirmado ||
                resultado['cancelamento_operacional'] != true)) {
          throw StateError(
              'O servidor nao confirmou o encerramento do pedido.');
        }
        if (op['acao'] == 'editar_item' &&
            (int.tryParse('${resultado['id_itens_venda']}') ?? 0) <= 0) {
          throw StateError('O servidor nao confirmou a edicao do produto.');
        }
        await banco.atualizarOperacao(id, {
          'estado': 'registrado',
          'resposta': jsonEncode(resultado),
          'erro': null,
          'codigo_erro': null,
          'proxima': 0
        });
        if (alvo == escopo && usuario.usuario != null && !_descartado) {
          online = true;
          _pedidosRede.apiIndisponivel = false;
          api.cache?.confirmarConexao();
          _erroDeEnvio = null;
        }
      }
      if (alvo != escopo || usuario.usuario == null) return;
      final atual =
          (await banco.db.query('operacoes', where: 'id = ?', whereArgs: [id]))
              .single;
      final recibo = AtendimentosLocais.recibo(atual);
      final mensagens = (jsonDecode(op['impressoes'] as String) as List)
          .map((mensagem) =>
              jsonDecode(mensagem as String) as Map<String, dynamic>)
          .where((dados) {
        final tipo = dados['tipoImpressao']?.toString();
        if (tipo == '1') return recibo['impressao_persistida'] != true;
        if (tipo == '2' && op['acao'] == 'venda') {
          return recibo['finalizouPedido']?.toString() == '1';
        }
        return true;
      }).map((dados) {
        if (_escopoImpressaoOnline != null) {
          dados[CanalAtualizacaoOnline.chaveEscopo] = _escopoImpressaoOnline;
        }
        final numeroPedido =
            numeroPedidoOperacionalConfirmado(recibo['numeroPedido']);
        if (numeroPedido != null) {
          dados['numeroPedido'] = numeroPedido;
        }
        if (op['acao'] == 'venda') {
          dados['comanda'] = 'Balcão ${recibo['idVenda']}';
        }
        return jsonEncode(dados);
      }).toList();
      // A API atual assume o preparo na mesma transacao. Nao enviar outra via
      // ao central do socket: ele pode ser diferente daquele que reservou a
      // outbox. APIs antigas e comprovantes de outros tipos mantem a fila local.
      if (mensagens.isNotEmpty) {
        await socket.filaImpressao
            .registrar(mensagens, servidor: op['destino'] as String);
      }
      await banco.atualizarOperacao(id, {'estado': 'concluido', 'erro': null});
      if (op['acao'] == 'abertura' && !_descartado && alvo == escopo) {
        _aberturasConfirmadas.add(atendimento);
      }
      if (op['acao'] == 'delivery') {
        await _publicarDeliveryConfirmado(alvo, atendimento, recibo);
        _deliveryRecebido(alvo, id);
      }
      unawaited(_pedidosRede.processar());
      _detalhesAtualizados.remove(atendimento);
      socket.write(jsonEncode({
        'tipo': const {'delivery', 'cancelar_delivery'}.contains(op['acao'])
            ? 'Delivery'
            : op['acao'] == 'venda'
                ? 'Balcão'
                : ['mesa', 'Mesa']
                        .contains(jsonDecode(op['dados'] as String)['tipo'])
                    ? 'Mesa'
                    : 'Comanda'
      }));
      if (recibo['impressao_persistida'] == true) {
        socket.write(jsonEncode({'tipo': 'PreparoPendente'}));
      }
      // Impressao possui fila duravel e processamento proprio. Ela comeca
      // agora, mas nunca segura o POST da proxima mesa, comanda ou pedido.
      if (op['acao'] != 'cancelar_delivery') {
        unawaited(socket.processarImpressoesPendentes());
      }
      // O servidor nao devolve o aviso WebSocket ao aparelho que o enviou.
      // Atualiza a tela de origem somente depois de persistir o recibo e
      // liberar o pedido local; a API ja conserva a etapa operacional confirmada.
      if (op['acao'] != 'abertura') aoAtualizarTelas?.call();
    }
    // Preparos antigos ja persistidos no PC nao atrasam o POST de uma venda
    // nova. Sua etapa segue protegida pelo retrato LAN ate a reconciliacao.
    await _reconciliarPreparosDelivery(alvo, url);
    if (fila.isEmpty && alvo == escopo && !_descartado) _erroDeEnvio = null;
  }

  Future<void> _publicarDeliveryConfirmado(
      String alvo, String idLocal, Map<String, dynamic> recibo) async {
    final conta = usuario.usuario;
    if (_descartado ||
        alvo != escopo ||
        conta == null ||
        !_deliveryConfirmados.hasListener ||
        !FilaDeliveryOffline.local(idLocal)) {
      return;
    }
    try {
      final local = await FilaDeliveryOffline(banco,
              escopo: alvo,
              empresa: conta.empresa ?? '',
              usuario: conta.id ?? '',
              destino: destino)
          .pedido(idLocal);
      if (_descartado ||
          alvo != escopo ||
          !identical(conta, usuario.usuario) ||
          local.dados['preparoRedePendente'] == true) {
        return;
      }
      _deliveryConfirmados.add((
        idLocal: idLocal,
        pedido: PedidoDelivery.fromMap({
          ...local.dados,
          'id': recibo['idDelivery'].toString(),
          'idVenda': recibo['idVenda']?.toString() ?? '0',
          'numeroPedido': recibo['numeroPedido'].toString(),
          'idopcoescarrossel': recibo['idopcoescarrossel']?.toString() ?? '',
          'dataAbertura': DateTime.fromMillisecondsSinceEpoch(
                  (recibo['confirmado_em'] as num?)?.toInt() ??
                      DateTime.now().millisecondsSinceEpoch)
              .toIso8601String(),
          'valorVenda': recibo['valorTotal'] ?? local.total,
          'valorTotal': recibo['valorTotal'] ?? local.total,
          'somaValorHistorico': recibo['valorPago'] ?? local.pago,
          'recebidoNaRede': false,
        }),
      ));
    } catch (erro) {
      // O recibo ja foi salvo. A listagem normal tambem encontra o pedido.
      debugPrint(
          '[Delivery] Retrato do pedido confirmado indisponivel: ${erro.runtimeType}');
    }
  }

  Map<String, dynamic> _normalizarDadosOperacao(Map<String, dynamic> dados) {
    final copia = Map<String, dynamic>.from(dados);
    if (copia.containsKey('produtos')) {
      copia['produtos'] = normalizarProdutosParaEnvio(copia['produtos']);
    }
    if (copia.containsKey('produto')) {
      copia['produto'] = normalizarProdutoParaEnvio(copia['produto']);
    }
    return copia;
  }

  Future<void> _atualizarConsultas(
      String alvo, String url, String empresa, String idUsuario) async {
    for (final rota in [
      'mesas/listar.php',
      'comandas/listar.php',
      'categorias/listar.php',
      'config_bigchef/listar.php',
      'comandas/listar_clientes.php',
      'comandas/listar_mesas.php'
    ]) {
      if (alvo != escopo || _descartado) return;
      final resposta = await api.cliente.get(rota,
          queryParameters: {
            'empresa': empresa,
            if (!['categorias/listar.php', 'config_bigchef/listar.php']
                .contains(rota))
              'pesquisa': ''
          },
          cancelToken: _cancelamentoPreparacao,
          options: _opcoes(url, preparacao: true));
      if (alvo != escopo || _descartado) return;
      if (resposta.data is! List && resposta.data is! Map) {
        throw StateError('Lista invalida recebida do servidor.');
      }
      await banco.guardarConsulta(
          alvo, CacheConsultas.chave(resposta.requestOptions), resposta.data);
      if (rota == 'mesas/listar.php' || rota == 'comandas/listar.php') {
        final tipo = rota.startsWith('mesas/') ? 'Mesa' : 'Comanda';
        final campo = tipo == 'Mesa' ? 'mesas' : 'comandas';
        for (final grupo in resposta.data as List) {
          for (final recurso in (grupo[campo] as List? ?? [])) {
            final id = recurso['idComandaPedido']?.toString() ?? '';
            if (id.isEmpty || id == '0' || alvo != escopo) continue;
            final ultima = _detalhesAtualizados[id];
            if (ultima != null &&
                DateTime.now().difference(ultima) <
                    const Duration(seconds: 60)) {
              continue;
            }
            // A resposta completa tambem atende ao resumo da mesma conta.
            final inicio = DateTime.now().millisecondsSinceEpoch;
            final geracao = api.cache?.geracaoAtendimento;
            final detalhe = await api.cliente.get('cardapio/listar_por_id.php',
                queryParameters: {
                  'id': id,
                  'codigoQrcode': 'null',
                  'empresa': empresa,
                  'id_usuario': idUsuario,
                  'tipo': tipo,
                  'mostrar_itens': 'Sim'
                },
                cancelToken: _cancelamentoPreparacao,
                options: _opcoes(url, preparacao: true));
            if (alvo != escopo || _descartado) return;
            if (detalhe.data is! Map || detalhe.data['id']?.toString() != id) {
              continue;
            }
            for (final mostrar in ['Sim', 'Não']) {
              if (geracao != api.cache?.geracaoAtendimento) return;
              final opcoes = detalhe.requestOptions.copyWith(queryParameters: {
                ...detalhe.requestOptions.queryParameters,
                'mostrar_itens': mostrar,
              });
              await banco.guardarConsultaPreparada(
                  alvo, CacheConsultas.chave(opcoes), detalhe.data, inicio);
            }
            _detalhesAtualizados[id] = DateTime.now();
          }
        }
      }
    }
    if (alvo == escopo && !_descartado) _ultimasListas = DateTime.now();
  }

  Future<void> _carregarCatalogo(
      String alvo, String url, String empresa, String idUsuario) async {
    final inicio = DateTime.now().millisecondsSinceEpoch;
    final geracao = _geracaoCatalogo;
    final produtos = <Map<String, dynamic>>[];
    for (var pagina = 1;; pagina++) {
      if (alvo != escopo || _descartado || geracao != _geracaoCatalogo) return;
      final resposta = await api.cliente.get(
          'produtos/listar_por_categoria.php',
          queryParameters: {
            'categoria': '0',
            'empresa': empresa,
            'id_usuario': idUsuario,
            'pagina': pagina
          },
          cancelToken: _cancelamentoPreparacao,
          options: _opcoes(url, preparacao: true));
      if (resposta.data is! List) throw StateError('Cardapio invalido.');
      final itens = List<Map<String, dynamic>>.from(resposta.data as List);
      if (alvo != escopo || _descartado || geracao != _geracaoCatalogo) return;
      await banco.guardarConsultaPreparada(
          alvo, CacheConsultas.chave(resposta.requestOptions), itens, inicio);
      produtos.addAll(itens);
      if (itens.length < 15) break;
    }
    final detalhes = <String, dynamic>{};
    for (final produto in produtos) {
      if (produto['detalhesCompletos'] == true) {
        if (alvo != escopo || _descartado || geracao != _geracaoCatalogo) {
          return;
        }
        await banco.guardarConsultaPreparada(
            alvo,
            CacheConsultas.chave(RequestOptions(
                path: 'produtos/listar_por_id.php',
                queryParameters: {
                  'id': produto['id'],
                  'empresa': empresa,
                  'id_usuario': idUsuario,
                  'id_tamanhos_pizza': '0',
                })),
            produto,
            inicio);
        detalhes['${produto['id']}:0'] = produto;
        detalhes['${produto['id']}:'] = produto;
        continue;
      }
      final tamanhos = <String>{
        '0',
        ...(produto['tamanhosPizza'] as List? ?? [])
            .map((t) => t['id'].toString())
      };
      for (final tamanho in tamanhos) {
        if (alvo != escopo || _descartado) return;
        final resposta = await api.cliente.get('produtos/listar_por_id.php',
            queryParameters: {
              'id': produto['id'],
              'empresa': empresa,
              'id_usuario': idUsuario,
              'id_tamanhos_pizza': tamanho
            },
            cancelToken: _cancelamentoPreparacao,
            options: _opcoes(url, preparacao: true));
        if (resposta.data is! Map || resposta.data['id'] != produto['id']) {
          throw StateError(
              'Nao foi possivel preparar todas as opcoes do cardapio.');
        }
        if (alvo != escopo || _descartado || geracao != _geracaoCatalogo) {
          return;
        }
        // Cada detalhe completo fica duravel antes da proxima consulta. Uma
        // queda no meio do catalogo nao descarta os produtos ja preparados.
        await banco.guardarConsultaPreparada(
            alvo,
            CacheConsultas.chave(resposta.requestOptions),
            resposta.data,
            inicio);
        detalhes['${produto['id']}:$tamanho'] = resposta.data;
        if (tamanho == '0') detalhes['${produto['id']}:'] = resposta.data;
      }
    }
    if (alvo != escopo || _descartado) return;
    final categorias = await api.cliente.get('categorias/listar.php',
        queryParameters: {'empresa': empresa},
        cancelToken: _cancelamentoPreparacao,
        options: _opcoes(url, preparacao: true));
    if (alvo != escopo || _descartado || geracao != _geracaoCatalogo) return;
    final especiais = <String, dynamic>{
      for (final categoria in categorias.data as List)
        if (categoria['produtosPromocao'] is List)
          categoria['id'].toString(): categoria['produtosPromocao'],
    };
    final catalogo = jsonEncode({
      'produtos': produtos,
      'detalhes': detalhes,
      'categorias': categorias.data,
      'categoriasEspeciais': especiais
    });
    final mudou = await banco.ler('catalogo:$alvo') != catalogo;
    await banco.db.transaction((tx) async {
      await BancoLocal.gravarDocumento(tx, 'catalogo:$alvo', catalogo);
      await tx.delete('consultas',
          where: 'escopo = ? AND chave LIKE ? AND atualizado < ?',
          whereArgs: [alvo, '["produtos/%', inicio]);
    });
    if (alvo != escopo || _descartado) return;
    _ultimoCatalogo = geracao == _geracaoCatalogo ? DateTime.now() : null;
    catalogoPronto = true;
    if (mudou) revisaoCatalogo.value++;
  }

  Future<void> tentarNovamente() {
    if (_descartado) return Future.value();
    if (_retentativaManual != null) return _retentativaManual!;
    final tentativa = _retentativaManual = _tentarNovamente().whenComplete(() {
      _retentativaManual = null;
      _notificar();
    });
    _notificar();
    return tentativa;
  }

  Future<void> _tentarNovamente() async {
    await configurar();
    if (escopo.isEmpty || _descartado) return;
    _proximaPreparacao = null;
    final impressao =
        socket.processarImpressoesPendentes(reconectarAgora: true);
    try {
      for (final op in await banco.operacoes(escopo)) {
        if (op['estado'] != 'conflito') {
          await banco.atualizarOperacao(op['id'] as String, {'proxima': 0});
        }
      }
      await sincronizar();
      await enviarPendentes();
    } finally {
      await impressao;
    }
  }

  void _notificar() {
    if (!_descartado) {
      socket.atualizarImpressoesAguardandoPedido(impressoesAguardandoPedido(
        escopo.isEmpty ? const [] : pendencias,
        empresa: usuario.usuario?.empresa ?? '',
        escopoOnline: _escopoImpressaoOnline,
      ));
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _descartado = true;
    socket.atualizarImpressoesAguardandoPedido(const []);
    _liberarRecebimentosDelivery();
    unawaited(_aberturasConfirmadas.close());
    unawaited(_deliveryConfirmados.close());
    _cancelamentoPreparacao?.cancel('Sincronizador encerrado.');
    _timer?.cancel();
    _consultaEstadoAdiada?.cancel();
    _timerRede?.cancel();
    _pedidosRede.dispose();
    _retentativaEnvio?.cancel();
    usuario.removeListener(_sessaoMudou);
    socket.removeListener(_socketMudou);
    socket.aoAtualizarDados = null;
    socket.aoResponderPedidoRede = null;
    socket.aoCompartilharPedidosRede = null;
    api.cache?.pedidosRede.configurar('', null, null);
    api.cache?.aoConectar = null;
    api.cache?.aoAtualizar = null;
    if (identical(instancia, this)) instancia = null;
    revisaoCatalogo.dispose();
    super.dispose();
  }
}
