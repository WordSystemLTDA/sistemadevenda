import 'dart:convert';
import 'dart:async';

import 'package:app/src/essencial/api/conexao.dart';
import 'package:app/src/essencial/api/dio_cliente.dart';
import 'package:app/src/essencial/api/socket/notificador_atualizacao.dart';
import 'package:app/src/essencial/provedores/usuario/usuario_provedor.dart';
import 'package:app/src/essencial/sincronizacao/banco_local.dart';
import 'package:app/src/essencial/sincronizacao/cache_consultas.dart';
import 'package:app/src/essencial/sincronizacao/sincronizador.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_dados_cardapio.dart';
import 'package:app/src/modulos/cardapio/modelos/contexto_carrinho.dart';
import 'package:app/src/modulos/cardapio/servicos/armazenamento_carrinhos.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_produto.dart';
import 'package:app/src/modulos/cardapio/modelos/montagem_ingrediente_cardapio.dart';
import 'package:app/src/modulos/cardapio/modelos/observacao_produto.dart';
import 'package:app/src/modulos/delivery/modelos/modelo_delivery.dart';
import 'package:app/src/modulos/delivery/servicos/gerador_cardapio_delivery.dart';
import 'package:app/src/modulos/finalizar_pagamento/modelos/parcelas_modelo_pdv.dart';
import 'package:app/src/modulos/recorrentes/modelos/modelo_recorrente.dart';
import 'package:app/src/modulos/recorrentes/servicos/servicos_recorrentes.dart';
import 'fila_delivery_offline.dart';
import 'etapas_delivery_rede.dart';
import 'cancelamentos_delivery_offline.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum MensagemClienteDelivery {
  confirmarEndereco('endereco'),
  formaPagamento('forma'),
  perguntarTroco('troco'),
  oferecerBebida('bebida'),
  algoMais('mais');

  final String codigo;
  const MensagemClienteDelivery(this.codigo);
}

class ServicoDelivery {
  static const _chaveDetalhesDelivery = 'detalhes_delivery_v1';
  static const _retencaoDetalhesDelivery = Duration(days: 30);

  final DioCliente dio;
  final UsuarioProvedor usuario;
  ServicoDelivery(this.dio, this.usuario);

  Future<({List<Map<String, dynamic>> itens, bool incompleto})> consultarComprovante(String busca) async {
    final conta = usuario.usuario;
    final token = usuario.tokenC6;
    if (conta == null || token.isEmpty) {
      throw const FormatException('Entre novamente para consultar pagamentos.');
    }
    final resposta = await _requisicao('delivery/consultar_comprovante.php',
        {'busca': busca, 'token_c6': token}, true, receiveTimeout: const Duration(seconds: 24));
    if (conta != usuario.usuario || token != usuario.tokenC6) {
      throw const FormatException('Sessão alterada. Pesquise novamente.');
    }
    if (resposta is! Map || resposta['sucesso'] != true || resposta['itens'] is! List) {
      throw FormatException(resposta is Map && resposta['mensagem'] is String
          ? resposta['mensagem'] : 'Não foi possível consultar os pagamentos.');
    }
    return (
      itens: (resposta['itens'] as List).whereType<Map>().map(Map<String, dynamic>.from).toList(),
      incompleto: resposta['incompleto'] == true,
    );
  }

  Future<PagamentoRecorrente?> pagamentoRecorrente(String id) =>
      FilaDeliveryOffline.local(id)
          ? Future.value(null)
          : ServicosRecorrentes(dio, usuario).pagamento(id);

  Future<FilaDeliveryOffline?> _filaLocal() async {
    final sync = Sincronizador.instancia;
    if (sync == null) return null;
    await sync.configurar();
    final conta = usuario.usuario;
    if (conta == null ||
        sync.escopo.isEmpty ||
        conta.empresa != sync.usuario.usuario?.empresa ||
        conta.id != sync.usuario.usuario?.id) {
      return null;
    }
    return FilaDeliveryOffline(sync.banco,
        escopo: sync.escopo,
        empresa: conta.empresa!,
        usuario: conta.id!,
        destino: sync.destino);
  }

  Future<FilaDeliveryOffline> _exigirFilaLocal() async =>
      await _filaLocal() ??
      (throw StateError(
          'Entre na conta original para recuperar este Delivery salvo no aparelho.'));

  Future<List<PedidoDelivery>> pedidosLocais() async =>
      await (await _filaLocal())?.listar() ?? [];

  Future<CancelamentosDeliveryOffline?> _cancelamentos() async {
    final sync = Sincronizador.instancia;
    if (sync == null) return null;
    await sync.configurar();
    if (sync.escopo.isEmpty ||
        usuario.usuario?.empresa != sync.usuario.usuario?.empresa ||
        usuario.usuario?.id != sync.usuario.usuario?.id) {
      return null;
    }
    return CancelamentosDeliveryOffline(sync.banco, sync.escopo);
  }

  Future<Set<String>> pedidosComCancelamentoLocal() async =>
      await (await _cancelamentos())?.pedidosOcultos() ?? {};

  Future<void> definirAjustesLocais(String id,
          {required double desconto, required double acrescimo}) async =>
      (await _exigirFilaLocal())
          .definirAjustes(id, desconto: desconto, acrescimo: acrescimo);

  // O Delivery usa a mesma API de venda configurada no aplicativo.
  static Uri enderecoApi(String servidor) => Uri.parse(servidor);
  static final _pedidosAtualizados =
      StreamController<PedidoDelivery>.broadcast();
  static Stream<PedidoDelivery> get pedidosAtualizados =>
      _pedidosAtualizados.stream;

  void notificarPedidoAtualizado(PedidoDelivery pedido) {
    if (!_pedidosAtualizados.isClosed) _pedidosAtualizados.add(pedido);
  }

  void atualizarPedidoEmSegundoPlano(String id) {
    final conta = usuario.usuario;
    unawaited(() async {
      try {
        final atualizado = await pedido(id);
        if (identical(conta, usuario.usuario)) {
          notificarPedidoAtualizado(atualizado);
        }
      } catch (_) {
        // O painel ainda pode carregar o pedido pela listagem normal.
      }
    }());
  }

  Future<dynamic> consultar(String rota,
          [Map<String, dynamic> campos = const {}]) =>
      _requisicao(rota, campos, false);

  Future<Map<String, dynamic>> salvar(
      String rota, Map<String, dynamic> campos) async {
    final id = '${campos['id_delivery'] ?? campos['id'] ?? ''}';
    if (FilaDeliveryOffline.local(id)) {
      if (rota == 'cardapio/editar_tipo_de_entrega_cliente.php') {
        await (await _exigirFilaLocal()).definirTaxa(
            id,
            '${campos['tipo_de_entrega']}',
            valorDelivery(campos['novo_valor_entrega']));
        return {'sucesso': true, 'salvo_no_aparelho': true};
      }
      throw StateError(
          'Este Delivery está salvo no aparelho. Conclua sua sincronização antes desta ação.');
    }
    if ((int.tryParse(id) ?? 0) > 0 &&
        (await pedidosComCancelamentoLocal()).contains(id) &&
        !(rota == 'delivery/acoes_pedido.php' &&
            {'cancelar', 'recusar'}.contains(campos['acao']))) {
      throw StateError('O encerramento deste pedido já está salvo.');
    }
    final resposta = await _requisicao(rota, campos, true);
    if (resposta is! Map || resposta['sucesso'] != true) {
      throw StateError(resposta is Map
          ? (resposta['mensagem'] ?? 'Não foi possível salvar.').toString()
          : 'Resposta inválida do servidor.');
    }
    final tipo = _tipoAtualizacao(rota, campos);
    if (tipo != null) NotificadorAtualizacao.atendimento(tipo);
    return Map<String, dynamic>.from(resposta);
  }

  String? _tipoAtualizacao(String rota, Map<String, dynamic> campos) {
    final tipo = campos['tipo']?.toString();
    if (tipo == 'Delivery' || tipo == 'Balcão') return tipo;
    if (rota.startsWith('delivery/') || campos.containsKey('id_delivery')) {
      return 'Delivery';
    }
    return null;
  }

  Future<dynamic> _requisicao(
    String rota,
    Map<String, dynamic> campos,
    bool post, {
    Duration? receiveTimeout,
  }) async {
    final sync = Sincronizador.instancia;
    if (!post && sync != null && identical(sync.api, dio)) {
      await sync.configurar();
    }
    final empresa = usuario.usuario?.empresa;
    final idUsuario = usuario.usuario?.id;
    if (empresa == null || idUsuario == null) {
      throw StateError('Entre novamente no aplicativo.');
    }
    final servidor =
        enderecoApi((await Apis().getConexao()).servidor).toString();
    final dados = {
      ...campos,
      'empresa': empresa,
      'id_usuario': idUsuario,
      if (!post) '_atualizacao': DateTime.now().microsecondsSinceEpoch,
    };
    final consultaOffline = !post &&
        {
          'delivery/listar_opcoes.php',
          'permissoes_bigchef/listar_permissoes_bigchef.php',
          'config_bigchef/listar.php',
          'comandas/listar_clientes.php',
          'enderecos_clientes/listar_por_cliente.php',
        }.contains(rota);
    final opcoes = Options(
      receiveTimeout: receiveTimeout,
      extra: {
        'servidorFixo': servidor,
        'semCache': !consultaOffline,
      },
    );
    final resposta = post
        ? await dio.cliente.post(rota, data: jsonEncode(dados), options: opcoes)
        : await dio.cliente.get(rota, queryParameters: dados, options: opcoes);
    final json = resposta.data is String
        ? jsonDecode(resposta.data as String)
        : resposta.data;
    if (json is! Map && json is! List) {
      throw StateError('Resposta inválida do Delivery.');
    }
    return json;
  }

  Future<List<EtapaDelivery>> listar(
      {required DateTime inicio,
      required DateTime fim,
      required String horaInicio,
      required String horaFim,
      String pesquisa = '',
      String tipo = '0'}) async {
    dynamic json;
    try {
      json = await consultar('delivery/listar_opcoes.php', {
        'dataInicio': DateFormat('yyyy-MM-dd').format(inicio),
        'dataFim': DateFormat('yyyy-MM-dd').format(fim),
        'horaSelecionada': horaInicio,
        'horaFimSelecionada': horaFim,
        'pesquisa': pesquisa,
        'tipoentrega': tipo,
      });
    } on DioException catch (erro) {
      if (!CacheConsultas.falhaDeConexao(erro)) rethrow;
      final locais = await pedidosLocais();
      if (locais.isEmpty) rethrow;
      json = {'sucesso': true, 'dados': []};
    }
    if (json is! Map) throw StateError('Resposta inválida do Delivery.');
    if (json['sucesso'] != true && json['mensagem'] != null) {
      throw StateError(json['mensagem'].toString());
    }
    final periodo = periodoOperacionalDelivery(
        inicio: inicio, fim: fim, horaInicio: horaInicio, horaFim: horaFim);
    final locais = (await pedidosLocais()).where((p) {
      final data = p.abertura;
      if (data == null) return false;
      final de = periodo.inicio;
      final ate = periodo.fim;
      final termo = pesquisa.toLowerCase().trim();
      return !data.isBefore(de) &&
          !data.isAfter(ate) &&
          (tipo == '0' || tipo == p.tipoEntrega) &&
          (termo.isEmpty ||
              '${p.nome} ${p.numero} ${p.texto('celularCliente')}'
                  .toLowerCase()
                  .contains(termo));
    }).toList();
    final cancelados = await pedidosComCancelamentoLocal();
    return [
      for (final etapa in mesclarEtapasDeliveryRede([
        for (final e in json['dados'] as List? ?? [])
          EtapaDelivery.fromMap(Map<String, dynamic>.from(e as Map))
      ], locais))
        EtapaDelivery.comPedidos(
            etapa,
            etapa.pedidos
                .where((pedido) => !cancelados.contains(pedido.id))
                .toList())
    ];
  }

  Future<void> prepararPelaRede(String id) async {
    final sync = Sincronizador.instancia;
    if (sync == null) throw StateError('Reconecte ao PC pelo Wi-Fi.');
    await sync.prepararDeliveryNaRede(id);
  }

  Future<ConfigDelivery> configuracao() async =>
      ConfigDelivery.fromMap(Map<String, dynamic>.from(
          await consultar('permissoes_bigchef/listar_permissoes_bigchef.php')
              as Map));

  Future<List<Map<String, dynamic>>> entregadores(
      [String pesquisa = '']) async {
    final resposta = await consultar('entregador/listar_por_nome.php', {
      'pesquisa': pesquisa.trim(),
      'cliente': '0',
    });
    final dados = resposta is List
        ? resposta
        : resposta is Map && resposta['dados'] is List
            ? resposta['dados'] as List
            : const [];
    return [
      for (final item in dados)
        if (item is Map) Map<String, dynamic>.from(item),
    ];
  }

  Future<Map<String, dynamic>> cliente(String id) async {
    if ((int.tryParse(id) ?? 0) <= 0) {
      throw StateError('Selecione um cliente para editar.');
    }
    final resposta =
        await consultar('comandas/listar_clientes.php', {'pesquisa': id});
    if (resposta is! List) {
      throw StateError('Não foi possível consultar o cliente.');
    }
    final cliente = resposta
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .where((item) => item['id']?.toString() == id)
        .firstOrNull;
    if (cliente == null) {
      throw StateError('Cliente não encontrado.');
    }
    return cliente;
  }

  Future<Map<String, dynamic>> editarCliente({
    required String id,
    required String nome,
    required String celular,
    required String email,
    required String observacao,
  }) async {
    if ((int.tryParse(id) ?? 0) <= 0 || nome.trim().isEmpty) {
      throw StateError('Confira o cliente e o nome informado.');
    }
    Map<String, dynamic> capacidade;
    try {
      capacidade = await salvar('comandas/inserir_cliente.php', {
        'acao': 'verificar_edicao_cliente',
        'id': id,
        'idCliente': id,
      });
    } catch (_) {
      throw StateError('A API de edição de clientes não está atualizada.');
    }
    if (capacidade['recurso'] != 'edicao_cliente_v1') {
      throw StateError('A API de edição de clientes não está atualizada.');
    }

    final resposta = await salvar('comandas/inserir_cliente.php', {
      'acao': 'editar',
      'id': id,
      'idCliente': id,
      'nome': nome.trim(),
      'celular': celular.trim(),
      'email': email.trim(),
      'obs': observacao.trim(),
    });
    if (resposta['operacao'] != 'cliente_editado' ||
        resposta['idcliente']?.toString().trim() != id.trim()) {
      throw StateError('O servidor não confirmou a edição do cliente.');
    }
    return {
      'id': id,
      'nome': nome.trim(),
      'nome_puro': nome.trim(),
      'celular': celular.trim(),
      'email': email.trim(),
      'obs': observacao.trim(),
    };
  }

  /// O rascunho continua fora do preparo até a confirmação do Delivery.
  Future<PedidoDelivery> pedidoParaCobranca(String id) async {
    if (!FilaDeliveryOffline.local(id)) return pedido(id);
    final conta = usuario.usuario;
    final fila = await _exigirFilaLocal();
    final servidor = Sincronizador.instancia!.servidor;
    final remoto = await fila.vincularCobranca(id, (operacao) async {
      if (!identical(conta, usuario.usuario) ||
          Sincronizador.instancia?.escopo != fila.escopo) {
        throw StateError('A sessão mudou. Confira o pedido.');
      }
      var iniciouEnvio = false;
      try {
        final resposta = await dio.cliente.post('sincronizacao/operacao.php',
            data: jsonEncode(operacao),
            onSendProgress: (bytes, _) {
              if (bytes > 0) iniciouEnvio = true;
            },
            options: Options(
              receiveTimeout: const Duration(seconds: 45),
              extra: {'servidorFixo': servidor, 'semCache': true},
            ));
        final dados = resposta.data is String
            ? jsonDecode(resposta.data as String)
            : resposta.data;
        return Map<String, dynamic>.from(dados as Map);
      } on DioException catch (erro) {
        final resposta = erro.response;
        final dados = resposta?.data;
        final recusado = const {403, 409, 422}.contains(resposta?.statusCode) &&
            dados is Map && dados['protocolo'] == 1 &&
            dados['sucesso'] == false && dados['codigo'] != 'operacao_id_reutilizado';
        final semEnvio = !iniciouEnvio &&
            (erro.type == DioExceptionType.connectionError ||
                erro.type == DioExceptionType.connectionTimeout);
        if (recusado || semEnvio) {
          return {
            'naoEnviado': true, 'sucesso': false,
            'mensagem': recusado
                ? (dados['mensagem'] == 'Operacao invalida.'
                    ? 'Atualize a API de venda para cobrar este Delivery.'
                    : dados['mensagem']?.toString() ?? 'Confira o pedido.')
                : 'Conecte-se ao servidor para receber pelo banco.',
          };
        }
        throw StateError('Sem confirmação do servidor. Tente novamente no mesmo pedido.');
      }
    });
    if (!identical(conta, usuario.usuario) ||
        Sincronizador.instancia?.escopo != fila.escopo) {
      throw StateError('A sessão mudou. Confira o pedido.');
    }
    final atual = await pedido(remoto);
    if (!identical(conta, usuario.usuario) ||
        Sincronizador.instancia?.escopo != fila.escopo) {
      throw StateError('A sessão mudou. Confira o pedido.');
    }
    if (atual.texto('status').isEmpty) {
      throw StateError('Não foi possível conferir o estado do Delivery.');
    }
    if (atual.texto('status') != 'Rascunho Aplicativo') {
      await fila.encerrarVinculo(remoto);
      throw StateError('Pedido já processado. Atualize o Delivery.');
    }
    return atual;
  }

  Future<PedidoDelivery> pedido(String id) async {
    if (FilaDeliveryOffline.local(id)) {
      return (await _exigirFilaLocal()).pedido(id);
    }
    final json = await consultar(
        'delivery/listar_opcoes_por_id.php', {'id': id, 'nomedopcLocal': ''});
    if (json is! Map || json['sucesso'] != true || json['dados'] is! Map) {
      throw StateError('Não foi possível consultar o pedido.');
    }
    final pedido =
        PedidoDelivery.fromMap(Map<String, dynamic>.from(json['dados'] as Map));
    if (pedido.id != id) throw StateError('Pedido não encontrado.');
    if ((await pedidosComCancelamentoLocal()).contains(id)) {
      final statusFinal =
          await (await _cancelamentos())?.statusFinalDoPedido(id) ??
              'Cancelado';
      return PedidoDelivery.fromMap(
          {...pedido.dados, 'status': statusFinal, 'cancelamentoLocal': true});
    }
    return pedido;
  }

  Future<Modeloworddadoscardapio> dadosCardapio(String id) async {
    if ((await pedidosComCancelamentoLocal()).contains(id)) {
      throw StateError('O cancelamento deste pedido ja esta salvo.');
    }
    if (FilaDeliveryOffline.local(id)) {
      final local = await pedido(id);
      return Modeloworddadoscardapio.fromMap({
        ...local.dados,
        'nomeEmpresa': usuario.usuario?.nomeEmpresa ?? '',
        'idDelivery': id,
      });
    }
    final json = await consultar('cardapio/listar_por_id.php', {
      'id': id,
      'codigoQrcode': '',
      'tipo': 'Delivery',
      'imprimir': 'false',
      'mostrar_itens': 'true',
      'nomedopcLocal': '',
    });
    final dados =
        Modeloworddadoscardapio.fromMap(Map<String, dynamic>.from(json as Map));
    if (dados.id != id) throw StateError('Pedido não encontrado.');
    return dados;
  }

  Future<String> criar(
      {required String cliente,
      required String endereco,
      required String tipo,
      required String observacao,
      double taxa = 0,
      Map<String, dynamic> exibicao = const {}}) async {
    if (!['1', '2', '3'].contains(tipo)) {
      throw StateError('Selecione um tipo de entrega válido.');
    }
    if (tipo == '1' &&
        ((int.tryParse(cliente) ?? 0) <= 0 ||
            (int.tryParse(endereco) ?? 0) <= 0)) {
      throw StateError('Selecione o cliente e o endereço da entrega.');
    }
    final fila = await _filaLocal();
    if (fila != null && await fila.habilitada()) {
      return fila.criar(
          cliente: cliente,
          endereco: tipo == '1' ? endereco : '0',
          tipo: tipo,
          observacao: observacao,
          taxa: taxa,
          exibicao: exibicao);
    }
    // Nunca criar um pedido local em resposta a timeout desta API antiga:
    // o servidor pode ter inserido o pedido e perdido somente a resposta.
    final res = await salvar('delivery/inserir.php', {
      'cliente': cliente,
      'endereco': tipo == '1' ? endereco : '0',
      'tipoentrega': tipo,
      'obs': observacao,
      'idDeliveryEmEspera': '0',
      'origemPedido': 'garcom',
    });
    final id = (res['dados'] as Map?)?['idDelivery']?.toString();
    if (id == null || id.isEmpty || id == '0') {
      throw StateError('Pedido sem identificação. Atualize o Delivery.');
    }
    return id;
  }

  Future<void> inserirProdutos(
      String id, List<Modelowordprodutos> produtos) async {
    if (produtos.isEmpty) throw StateError('Adicione produtos ao carrinho.');
    if (FilaDeliveryOffline.local(id)) {
      await (await _exigirFilaLocal()).inserirProdutos(id, produtos);
      return;
    }
    final atual = await pedido(id);
    if (atual.encerrado) throw StateError('Este pedido já está encerrado.');
    await salvar('delivery/inserir_produtos.php', {
      'id_delivery': id,
      'id_cliente': atual.cliente,
      'idCardDeFluxos': '0',
      'produtos':
          produtos.map((p) => normalizarProdutoParaEnvio(p.toMap())).toList(),
    });
    try {
      await registrarDetalhesLocais(id, produtos);
    } catch (erro, pilha) {
      // O servidor ja confirmou a inclusao. Nao induza um segundo envio caso
      // apenas a copia local usada como protecao da impressao tenha falhado.
      debugPrint(
          '[Delivery] Falha ao preservar detalhes locais do pedido $id: $erro\n$pilha');
    }
  }

  Future<void> registrarDetalhesLocais(
      String id, List<Modelowordprodutos> produtos) async {
    if (produtos.isEmpty) return;
    final registros = await _lerDetalhesLocais();
    _removerDetalhesExpirados(registros);
    final anterior = registros[id] is Map
        ? Map<String, dynamic>.from(registros[id] as Map)
        : <String, dynamic>{};
    final produtosAnteriores = anterior['produtos'] is List
        ? List<dynamic>.from(anterior['produtos'] as List)
        : <dynamic>[];
    registros[id] = {
      'salvoEm': DateTime.now().millisecondsSinceEpoch,
      'produtos': [
        ...produtosAnteriores,
        for (final produto in produtos)
          normalizarProdutoParaEnvio(produto.toMap()),
      ],
    };
    await _gravarDetalhesLocais(registros);
  }

  Future<List<Modelowordprodutos>> detalhesLocais(String id) async {
    final registros = await _lerDetalhesLocais();
    final alterou = _removerDetalhesExpirados(registros);
    if (alterou) await _gravarDetalhesLocais(registros);
    final registro = registros[id];
    if (registro is! Map || registro['produtos'] is! List) return [];
    return [
      for (final produto in registro['produtos'] as List)
        if (produto is Map)
          Modelowordprodutos.fromMap(Map<String, dynamic>.from(produto)),
    ];
  }

  Future<void> atualizarDetalheLocal(String id, Modelowordprodutos original,
      Modelowordprodutos editado) async {
    final produtos = await detalhesLocais(id);
    final indice = _indiceProdutoLocal(produtos, original);
    if (indice < 0) {
      await registrarDetalhesLocais(id, [editado]);
      return;
    }
    produtos[indice] =
        Modelowordprodutos.fromMap(normalizarProdutoParaEnvio(editado.toMap()));
    final registros = await _lerDetalhesLocais();
    _removerDetalhesExpirados(registros);
    registros[id] = {
      'salvoEm': DateTime.now().millisecondsSinceEpoch,
      'produtos': produtos
          .map((produto) => normalizarProdutoParaEnvio(produto.toMap()))
          .toList(),
    };
    await _gravarDetalhesLocais(registros);
  }

  int _indiceProdutoLocal(
      List<Modelowordprodutos> produtos, Modelowordprodutos original) {
    bool preenchido(Object? valor) =>
        (valor?.toString().trim() ?? '').isNotEmpty;
    if (preenchido(original.iditensvenda)) {
      final indice = produtos.indexWhere(
          (produto) => produto.iditensvenda == original.iditensvenda);
      if (indice >= 0) return indice;
    }
    if (preenchido(original.hashprodutos)) {
      final indice = produtos.indexWhere(
          (produto) => produto.hashprodutos == original.hashprodutos);
      if (indice >= 0) return indice;
    }
    return produtos.indexWhere((produto) => produto.id == original.id);
  }

  Future<String> _chaveArmazenamentoDetalhes() async {
    final empresa = usuario.usuario?.empresa ?? '0';
    final servidor = BancoLocal.instancia?.servidor.isNotEmpty == true
        ? BancoLocal.instancia!.servidor
        : (await Apis().getConexao()).servidor;
    return '$_chaveDetalhesDelivery:$servidor:$empresa';
  }

  Future<Map<String, dynamic>> _lerDetalhesLocais() async {
    final chave = await _chaveArmazenamentoDetalhes();
    final banco = BancoLocal.instancia;
    final valor = banco == null
        ? (await SharedPreferences.getInstance()).getString(chave)
        : await banco.ler(chave);
    if (valor == null || valor.isEmpty) return {};
    try {
      return Map<String, dynamic>.from(jsonDecode(valor) as Map);
    } catch (_) {
      return {};
    }
  }

  Future<void> _gravarDetalhesLocais(Map<String, dynamic> registros) async {
    final chave = await _chaveArmazenamentoDetalhes();
    final valor = jsonEncode(registros);
    final banco = BancoLocal.instancia;
    if (banco != null) {
      await banco.gravar(chave, valor);
      return;
    }
    if (!await (await SharedPreferences.getInstance())
        .setString(chave, valor)) {
      throw StateError(
          'Não foi possível preservar os detalhes deste Delivery.');
    }
  }

  bool _removerDetalhesExpirados(Map<String, dynamic> registros) {
    final limite = DateTime.now()
        .subtract(_retencaoDetalhesDelivery)
        .millisecondsSinceEpoch;
    final quantidadeAntes = registros.length;
    registros.removeWhere((_, registro) {
      if (registro is! Map) return true;
      final salvoEm = int.tryParse('${registro['salvoEm'] ?? ''}') ?? 0;
      return salvoEm < limite;
    });
    return quantidadeAntes != registros.length;
  }

  Future<Map<String, dynamic>> avancar(
      PedidoDelivery pedido, EtapaDelivery destino,
      {String entregador = '',
      String valorEntrega = '0',
      List<String> impressoes = const [], bool preparoManual = false}) async {
    if (pedido.aguardandoPagamentoOnline && !pedido.podeContinuarPreparo &&
        !(preparoManual && pedido.podeSolicitarPreparo && destino.impressao != '3')) {
      throw StateError(avisoPagamentoOnlineDelivery);
    }
    return salvar('delivery/mudar_status_delivery.php', {
      if (pedido.aguardandoPagamentoOnline) 'token_c6': usuario.tokenC6,
      if (preparoManual) ...{
        'confirmacaoPreparo': {
          'confirmado': true, 'centavos': (pedido.total * 100).round(),
          'situacao': pedido.pagamentoOnlineStatus, 'tipo': pedido.pagamentoOnlineTipo, 'revisao': pedido.revisaoPagamento,
        },
      },
      'id': pedido.id,
      'status': destino.id,
      'statusOrigem': pedido.etapa,
      'tipoImpressaoEsperado': destino.impressao,
      'valorOriginal': pedido.total,
      if (impressoes.isNotEmpty) 'impressoes': impressoes,
      'irParaProximo': false,
      'idEntregador': entregador,
      'valor_da_entrega': valorEntrega,
    });
  }

  Future<void> concluir(PedidoDelivery pedido,
      {bool enviarChavePix = true}) async {
    if (pedido.aguardandoPagamentoOnline && !pedido.podeContinuarPreparo) {
      throw StateError(avisoPagamentoOnlineDelivery);
    }
    if (FilaDeliveryOffline.local(pedido.id)) {
      await (await _exigirFilaLocal()).concluir(pedido.id);
      return;
    }
    await salvar('delivery/finalizar_pedido_delivery.php', {
      if (pedido.podeContinuarPreparo) 'token_c6': usuario.tokenC6,
      'id_delivery': pedido.id,
      'cliente': pedido.cliente,
      'enviarChavePix': enviarChavePix
    });
    if (enviarChavePix) unawaited(_enviarChavePixAutomaticamente(pedido.id));
  }

  Future<void> _enviarChavePixAutomaticamente(String id) async {
    try {
      // A API envia logo depois de confirmar a venda. Esta segunda tentativa
      // recupera uma falha momentanea sem segurar a tela de finalizacao.
      await Future<void>.delayed(const Duration(seconds: 30));
      final resposta = await consultar(
        'delivery/notificarenviarchavepix.php',
        {'id': id, 'automatico': '1'},
      );
      if (resposta is Map && resposta['sucesso'] != true) {
        debugPrint(
          '[ServicoDelivery] envio automatico da chave Pix: ${resposta['mensagem'] ?? 'falha no envio'}',
        );
      }
    } catch (erro) {
      debugPrint(
        '[ServicoDelivery] envio automatico da chave Pix nao concluido: $erro',
      );
    }
  }

  Future<void> confirmar(String id) async {
    await _confirmar(id, pagarDepois: false);
  }

  Future<void> confirmarPagarDepois(String id) async {
    await _confirmar(id, pagarDepois: true);
  }

  Future<void> _confirmar(String id, {required bool pagarDepois}) async {
    if (FilaDeliveryOffline.local(id)) {
      await (await _exigirFilaLocal())
          .confirmar(id, pagamentoPendente: pagarDepois);
      atualizarPedidoEmSegundoPlano(id);
      final sync = Sincronizador.instancia;
      try {
        await sync
            ?.enviarDeliveryAoFinalizar(id.substring('delivery-local:'.length));
      } catch (erro) {
        // O pedido ja esta duravel. A tentativa rapida e opcional e sua
        // indisponibilidade nao transforma o commit em uma falha de venda.
        debugPrint('[Delivery] Envio imediato pendente: $erro');
      }
      sync?.solicitar();
      NotificadorAtualizacao.atendimento('Delivery');
      return;
    }
    if ((int.tryParse(id) ?? 0) <= 0) {
      throw StateError('Pedido invÃ¡lido para confirmaÃ§Ã£o.');
    }
    await salvar('delivery/confirmar_pedido.php', {
      'id': id,
      if (pagarDepois) 'pagar_depois': true,
    });
    await encerrarRascunhoConfirmado(id);
  }

  Future<void> encerrarRascunhoConfirmado(String id) async {
    atualizarPedidoEmSegundoPlano(id);
    try {
      await (await _filaLocal())?.encerrarVinculo(id);
    } catch (_) {
      // A confirmação já foi gravada. A retomada reconcilia o estado local.
    }
  }

  Future<void> excluirRascunho(String id) async {
    if (!FilaDeliveryOffline.local(id)) {
      throw StateError(
          'Somente rascunhos salvos no aparelho podem ser excluídos.');
    }
    await (await _exigirFilaLocal()).excluirRascunho(id);
  }

  Future<Map<String, dynamic>> acao(String acao, PedidoDelivery pedido,
      [Map<String, dynamic> campos = const {}]) async {
    if (acao == 'alterarPagamento' && pedido.pagamentoIntegradoConfirmado) {
      throw StateError('Pagamento integrado já confirmado. A troca está bloqueada.');
    }
    if (pedido.pagamentoOnlineObrigatorio &&
        const {'alterarPagamento', 'editarProduto', 'entrega'}.contains(acao)) {
      throw StateError('Este pedido usa pagamento online e não permite alterações.');
    }
    if ({'cancelar', 'recusar'}.contains(acao)) {
      final statusFinal = acao == 'recusar' ? 'Recusado' : 'Cancelado';
      final fila = await _cancelamentos();
      final sync = Sincronizador.instancia;
      if (fila != null && sync != null) {
        final operacao = await fila.guardar(
          id: pedido.id,
          empresa: usuario.usuario!.empresa!,
          usuario: usuario.usuario!.id!,
          senha: '${campos['senha'] ?? ''}',
          motivo: '${campos['motivo'] ?? ''}',
          etapa: pedido.etapa,
          destino: sync.destino,
          statusFinal: statusFinal,
        );
        // A tentativa curta recupera erros de permissao sem travar a tela
        // durante uma queda. O HTTP continua pela fila depois do timeout.
        await sync
            .enviarPendentes()
            .timeout(const Duration(milliseconds: 1500), onTimeout: () {});
        final salvo = await fila.operacao(operacao);
        if (salvo?['estado'] == 'conflito') {
          throw StateError(
              '${salvo?['erro'] ?? 'Encerramento não autorizado.'}');
        }
        notificarPedidoAtualizado(PedidoDelivery.fromMap({
          ...pedido.dados,
          'status': statusFinal,
          'cancelamentoLocal': true,
        }));
        return {
          'sucesso': true,
          'salvo_no_aparelho': salvo?['estado'] != 'concluido',
          'id_operacao': operacao,
          'cancelamento_operacional': true,
        };
      }
    }
    return salvar('delivery/acoes_pedido.php', {
      ...campos,
      'acao': acao,
      if (acao == 'clonarCompleto') 'origemPedido': 'garcom',
      'id': pedido.id,
      'statusOrigem': pedido.etapa,
    });
  }

  Future<Map<String, dynamic>> notificarRecusaPedido(
      PedidoDelivery pedido) async {
    if (pedido.salvoNoAparelho || (int.tryParse(pedido.id) ?? 0) <= 0) {
      throw StateError(
          'Sincronize o pedido antes de avisar a recusa pelo WhatsApp.');
    }
    final resposta = await _requisicao(
      'delivery/notificar_cliente.php',
      {
        'acao': 'recusar',
        'id_delivery': pedido.id,
      },
      true,
    );
    if (resposta is! Map || resposta['sucesso'] != true) {
      throw StateError(resposta is Map
          ? (resposta['mensagem'] ??
                  'O pedido foi recusado, mas não foi possível avisar o cliente.')
              .toString()
          : 'Resposta inválida do envio pelo WhatsApp.');
    }
    return Map<String, dynamic>.from(resposta);
  }

  Future<PedidoDelivery> alterarEntrega(
    PedidoDelivery pedido, {
    required String tipo,
    required String endereco,
    required double taxa,
    Map<String, dynamic>? dadosEndereco,
  }) async {
    if (!['1', '2', '3'].contains(tipo) || taxa < 0 || !taxa.isFinite) {
      throw StateError('Confira o tipo e a taxa da entrega.');
    }
    if (tipo == '1' && (int.tryParse(endereco) ?? 0) <= 0) {
      throw StateError('Selecione um endereço para entrega.');
    }

    if (FilaDeliveryOffline.local(pedido.id)) {
      final fila = await _exigirFilaLocal();
      await fila.definirTaxa(
        pedido.id,
        tipo,
        tipo == '1' ? taxa : 0,
        endereco: endereco,
        dadosEndereco: dadosEndereco,
      );
      final atualizado = await fila.pedido(pedido.id);
      notificarPedidoAtualizado(atualizado);
      return atualizado;
    }

    await acao('entrega', pedido, {
      'tipo': tipo,
      'endereco': tipo == '1' ? endereco : '0',
      'taxa': tipo == '1' ? taxa.toStringAsFixed(2) : '0.00',
    });
    final atualizado = pedido.comEntrega(
      tipo: tipo,
      endereco: endereco,
      taxa: taxa,
      dadosEndereco: dadosEndereco,
    );
    notificarPedidoAtualizado(atualizado);
    return atualizado;
  }

  Future<Map<String, dynamic>> notificarConfirmacaoPedido(
    PedidoDelivery pedido, {
    String? formaPagamento,
  }) async {
    var produtos = pedido.produtos;
    if (produtos.isEmpty && !pedido.salvoNoAparelho) {
      final cardapio = await dadosCardapio(pedido.id);
      produtos = cardapio.produtos ?? const [];
    }
    if (produtos.isEmpty) {
      throw StateError('Pedido sem produtos para enviar pelo WhatsApp.');
    }
    final produtosConfirmacao = produtos
        .map((produto) => _produtoConfirmacao(produto.toMap()))
        .toList();
    final pagamentoConfirmacao =
        _formaPagamentoConfirmacao(pedido, formaPagamento);

    if (pedido.salvoNoAparelho) {
      if (!pedido.possuiCelularCliente) {
        throw StateError('Cliente sem celular cadastrado.');
      }
      final resposta = await _requisicao(
        'delivery/notificar_cliente.php',
        {
          'acao': 'confirmar',
          'cliente': pedido.cliente,
          'endereco': pedido.texto('idendereco', '0'),
          'id_delivery': '0',
          'pedidoLocal': true,
          'tipo': 'Delivery',
          'tipoEntrega': pedido.tipoEntrega,
          'produtos': produtosConfirmacao,
          'valorPedido': (pedido.total - pedido.taxaEntrega).toStringAsFixed(2),
          'valorEntrega': pedido.taxaEntrega.toStringAsFixed(2),
          'valorTotalPedido': pedido.total.toStringAsFixed(2),
          'formaPagamento': pagamentoConfirmacao,
        },
        true,
      );
      if (resposta is! Map || resposta['sucesso'] != true) {
        throw StateError(resposta is Map
            ? (resposta['mensagem'] ??
                    'Não foi possível enviar a confirmação do pedido.')
                .toString()
            : 'Resposta inválida do servidor.');
      }
      return Map<String, dynamic>.from(resposta);
    }

    return acao('confirmar', pedido, {
      'id_empresa': usuario.usuario?.empresa,
      'id_cliente': pedido.cliente,
      'idEndereco': pedido.texto('idendereco', '0'),
      'tipo': 'Delivery',
      'produtos': produtosConfirmacao,
      'valorPedido': (pedido.total - pedido.taxaEntrega).toStringAsFixed(2),
      'valorEntrega': pedido.taxaEntrega.toStringAsFixed(2),
      'valorTotalPedido': pedido.total.toStringAsFixed(2),
      'formaPagamento': pagamentoConfirmacao,
      if (pedido.dados['previaItens'] == true) 'previaItens': true,
    });
  }

  String _formaPagamentoConfirmacao(
      PedidoDelivery pedido, String? formaInformada) {
    final nomes = <String, String>{};
    final valores = <String, double>{};
    for (final pagamento in pedido.pagamentos) {
      final nome = (pagamento['nome'] ??
              pagamento['nomePagamento'] ??
              pagamento['documento'] ??
              '')
          .toString()
          .trim();
      if (nome.isEmpty) continue;

      final chave = nome.toLowerCase();
      nomes.putIfAbsent(chave, () => nome);
      valores[chave] = (valores[chave] ?? 0) +
          valorDelivery(pagamento['valor'] ??
              pagamento['valor_lancamento'] ??
              pagamento['valorRecebido']);
    }

    final nomeInformado = formaInformada?.trim() ?? '';
    if (nomeInformado.isNotEmpty) {
      nomes.putIfAbsent(nomeInformado.toLowerCase(), () => nomeInformado);
    }
    if (nomes.isEmpty) return 'A definir';

    final moeda = NumberFormat('#,##0.00', 'pt_BR');
    return nomes.entries.map((forma) {
      final valor = valores[forma.key] ?? 0;
      return valor > 0.009
          ? '${forma.value}: R\$ ${moeda.format(valor)}'
          : forma.value;
    }).join(' + ');
  }

  Map<String, dynamic> _produtoConfirmacao(Map<String, dynamic> produto) {
    final resultado = Map<String, dynamic>.from(produto);
    final opcoes = produto['opcoesPacotesListaFinal'];
    if (opcoes is List) {
      resultado['opcoesPacotesListaFinal'] = _opcoesConfirmacao(opcoes);
    }
    return resultado;
  }

  List<Map<String, dynamic>> _opcoesConfirmacao(List opcoes) {
    final resultado = <Map<String, dynamic>>[];
    for (final valor in opcoes) {
      if (valor is! Map) continue;
      final grupo = Map<String, dynamic>.from(valor);
      final dadosOriginais =
          grupo['dados'] is List ? grupo['dados'] as List : const <dynamic>[];
      final titulo = grupo['titulo']?.toString().trim().toLowerCase() ?? '';
      final grupoCardapio = grupo['tipo']?.toString() == '8' ||
          tituloIngredientesCardapio(grupo['titulo']) ||
          titulo == 'cardápio' ||
          titulo == 'cardapio' ||
          dadosOriginais.any((dado) {
            if (dado is! Map) return false;
            final idCategoria = (dado['idCategoriaCardapio'] ??
                    dado['categoriaCardapio'] ??
                    dado['id_categoria_cardapio'] ??
                    dado['categoria_cardapio'] ??
                    '')
                .toString()
                .trim()
                .toLowerCase();
            return dado['montagemCardapio'] is Map ||
                dado['montagem_cardapio'] is Map ||
                (idCategoria.isNotEmpty &&
                    idCategoria != '0' &&
                    idCategoria != 'null');
          });

      if (grupoCardapio) {
        grupo['dados'] = [
          for (final dado in dadosOriginais)
            if (dado is Map)
              if (_ingredienteAlterado(dado) case final alterado?) alterado,
        ];
      }

      final produtos = grupo['produtos'];
      if (produtos is List) {
        grupo['produtos'] = [
          for (final produto in produtos)
            if (produto is Map)
              _produtoConfirmacao(Map<String, dynamic>.from(produto)),
        ];
      }

      final dados = grupo['dados'];
      final produtosDoGrupo = grupo['produtos'];
      final semDados = dados is! List || dados.isEmpty;
      final semProdutos = produtosDoGrupo is! List || produtosDoGrupo.isEmpty;
      if (grupoCardapio && semDados && semProdutos) continue;
      resultado.add(grupo);
    }
    return resultado;
  }

  Map<String, dynamic>? _ingredienteAlterado(Map dado) {
    final mapaMontagem = dado['montagemCardapio'] ??
        dado['montagem_cardapio'] ??
        dado['montagem_json'];
    final montagem = mapaMontagem is Map
        ? MontagemIngredienteCardapio.fromMap(
            Map<String, dynamic>.from(mapaMontagem),
          )
        : MontagemIngredienteCardapio.inferirAlteracao(
            dado['nome']?.toString() ?? '',
          );
    if (montagem == null || !montagem.possuiAlteracao) return null;
    return {
      ...Map<String, dynamic>.from(dado),
      'nome': montagem.descricao,
      'montagemCardapio': montagem.toMap(),
    };
  }

  Future<String> notificarCliente(
    MensagemClienteDelivery mensagem, {
    String cliente = '0',
    String endereco = '0',
    String idDelivery = '0',
    String valorPedido = '',
  }) async {
    if (FilaDeliveryOffline.local(idDelivery)) {
      final rascunho = await pedido(idDelivery);
      cliente = rascunho.cliente;
      endereco = rascunho.texto('idendereco', '0');
      idDelivery = '0';
    }
    if ((int.tryParse(cliente) ?? 0) <= 0 &&
        (int.tryParse(idDelivery) ?? 0) <= 0) {
      throw StateError('Selecione um cliente para enviar a mensagem.');
    }
    if (mensagem == MensagemClienteDelivery.confirmarEndereco &&
        (int.tryParse(endereco) ?? 0) <= 0 &&
        (int.tryParse(idDelivery) ?? 0) <= 0) {
      throw StateError('Selecione um endereço para confirmar com o cliente.');
    }

    final resposta = await _requisicao(
      'delivery/notificar_cliente.php',
      {
        'acao': mensagem.codigo,
        'cliente': cliente,
        'endereco': endereco,
        'id_delivery': idDelivery,
        if (mensagem == MensagemClienteDelivery.perguntarTroco)
          'valor_pedido': valorPedido,
      },
      true,
    );
    if (resposta is! Map || resposta['sucesso'] != true) {
      throw StateError(resposta is Map
          ? (resposta['mensagem'] ?? 'Não foi possível enviar a mensagem.')
              .toString()
          : 'Resposta inválida do servidor.');
    }
    return (resposta['mensagem'] ?? 'Mensagem enviada com sucesso.').toString();
  }

  Future<DadosCardapioDelivery> cardapioDoDia() async {
    final resposta = await _requisicao(
      'delivery/listar_cardapio_dia.php',
      const {},
      false,
    );
    if (resposta is! Map || resposta['sucesso'] != true) {
      throw StateError(resposta is Map
          ? (resposta['mensagem'] ??
                  'Não foi possível carregar o cardápio do dia.')
              .toString()
          : 'Resposta inválida do cardápio do dia.');
    }
    final dadosIngredientes = resposta['ingredientes'];
    final dadosProdutos = resposta['produtos'];
    if (dadosIngredientes is! List ||
        (dadosProdutos != null && dadosProdutos is! List)) {
      throw StateError('Resposta inválida do cardápio do dia.');
    }
    final ingredientes = dadosIngredientes
        .map((item) => item is Map ? item['nome'] : item)
        .map((item) => item?.toString().trim() ?? '')
        .where((item) => item.isNotEmpty)
        .toSet()
        .toList();
    final produtos = (dadosProdutos is List ? dadosProdutos : const [])
        .whereType<Map>()
        .map(ProdutoCardapioDelivery.fromMap)
        .where((produto) => produto.nome.isNotEmpty)
        .toList()
      ..sort((a, b) {
        final sequenciaA = a.sequencia > 0 ? a.sequencia : 1 << 30;
        final sequenciaB = b.sequencia > 0 ? b.sequencia : 1 << 30;
        final porSequencia = sequenciaA.compareTo(sequenciaB);
        return porSequencia != 0
            ? porSequencia
            : a.nome.toLowerCase().compareTo(b.nome.toLowerCase());
      });
    if (ingredientes.isEmpty && produtos.isEmpty) {
      throw StateError(
        'Não há ingredientes ou produtos configurados para hoje.',
      );
    }
    return DadosCardapioDelivery(
      ingredientes: ingredientes,
      produtos: produtos,
      celularEmpresa:
          (resposta['celular_empresa'] ?? resposta['celularEmpresa'] ?? '')
              .toString()
              .trim(),
    );
  }

  Future<List<String>> ingredientesCardapioDoDia() async =>
      (await cardapioDoDia()).ingredientes;

  Future<String> enviarCardapioDoDia({
    String cliente = '0',
    String idDelivery = '0',
  }) async {
    if (FilaDeliveryOffline.local(idDelivery)) {
      final rascunho = await pedido(idDelivery);
      cliente = rascunho.cliente;
      idDelivery = '0';
    }
    if ((int.tryParse(cliente) ?? 0) <= 0 &&
        (int.tryParse(idDelivery) ?? 0) <= 0) {
      throw StateError('Selecione um cliente para enviar o cardápio.');
    }

    final existente = await _enviarCardapioExistente(
      cliente: cliente,
      idDelivery: idDelivery,
    );
    if (existente != null) return existente;

    final cardapio = await cardapioDoDia();
    final imagem = await GeradorCardapioDelivery.gerar(
      nomeEmpresa: usuario.usuario?.nomeEmpresa ?? '',
      ingredientes: cardapio.ingredientes,
      produtos: cardapio.produtos,
      celularEmpresa: cardapio.celularEmpresa,
    );
    return enviarImagemCardapio(
      imagem,
      cliente: cliente,
      idDelivery: idDelivery,
    );
  }

  Future<String?> _enviarCardapioExistente({
    required String cliente,
    required String idDelivery,
  }) async {
    final resposta = await _requisicao(
      'delivery/notificar_cliente.php',
      {
        'acao': 'cardapio',
        'cliente': cliente,
        'id_delivery': idDelivery,
      },
      true,
      receiveTimeout: const Duration(seconds: 60),
    );
    if (resposta is! Map) {
      throw StateError('Resposta inválida do envio do cardápio.');
    }
    if (resposta['sucesso'] == true) {
      return (resposta['mensagem'] ?? 'Cardápio enviado com sucesso.')
          .toString();
    }
    if (resposta['precisa_imagem'] == true) return null;
    throw StateError(
      (resposta['mensagem'] ?? 'Não foi possível enviar o cardápio.')
          .toString(),
    );
  }

  Future<String> enviarImagemCardapio(
    Uint8List imagem, {
    String cliente = '0',
    String idDelivery = '0',
  }) async {
    final empresa = usuario.usuario?.empresa;
    final idUsuario = usuario.usuario?.id;
    if (empresa == null || idUsuario == null) {
      throw StateError('Entre novamente no aplicativo.');
    }
    if (imagem.isEmpty) {
      throw StateError('Não foi possível gerar a imagem do cardápio.');
    }
    final servidor =
        enderecoApi((await Apis().getConexao()).servidor).toString();
    final dados = FormData.fromMap({
      'acao': 'cardapio',
      'cliente': cliente,
      'id_delivery': idDelivery,
      'empresa': empresa,
      'id_usuario': idUsuario,
      'arquivo': MultipartFile.fromBytes(
        imagem,
        filename: 'cardapio-do-dia.png',
      ),
    });
    final resposta = await dio.cliente.post(
      'delivery/notificar_cliente.php',
      data: dados,
      options: Options(
        receiveTimeout: const Duration(seconds: 90),
        extra: {
          'servidorFixo': servidor,
          'semCache': true,
        },
      ),
    );
    final json = resposta.data is String
        ? jsonDecode(resposta.data as String)
        : resposta.data;
    if (json is! Map || json['sucesso'] != true) {
      throw StateError(json is Map
          ? (json['mensagem'] ?? 'Não foi possível enviar o cardápio.')
              .toString()
          : 'Resposta inválida do envio do cardápio.');
    }
    return (json['mensagem'] ?? 'Cardápio enviado com sucesso.').toString();
  }

  Future<Uri> documentoFiscal(PedidoDelivery pedido, {bool xml = false}) async {
    final chave = pedido.texto('cp15');
    final documento = pedido.texto('docempresa');
    final data = DateTime.tryParse(pedido.texto('dataEmissao'));
    if (!RegExp(r'^\d{44}$').hasMatch(chave) ||
        !RegExp(r'^\d{11,14}$').hasMatch(documento) ||
        data == null) {
      throw StateError(
          'Documento fiscal indisponível. Confira a venda no módulo fiscal.');
    }
    final servidor =
        enderecoApi((await Apis().getConexao()).servidor).resolve('../../');
    final modelo = pedido.texto('cp16') == '55' ? 'NF-e' : 'NFCe';
    final ambiente =
        pedido.texto('ambienteFiscal') == '2' ? 'homologacao' : 'producao';
    return servidor.resolve(
        'fiscal/Arquivos_XML/$modelo/$documento/$ambiente/enviadas/aprovadas/${DateFormat('yy/MM').format(data)}/$chave-${xml ? 'nfe.xml' : 'pdf.pdf'}');
  }

  Future<void> prepararClone(
      String id, List<Modelowordprodutos> produtos) async {
    final contexto = ContextoCarrinho(
        empresa: usuario.usuario!.empresa!,
        tipo: 'delivery',
        idAtendimento: id);
    final copias = produtos
        .map((p) => Modelowordprodutos.fromMap(_limparClone(p.toMap())))
        .toList();
    final salvo =
        await ArmazenamentoCarrinhos.instancia.alterar(contexto, (itens) {
      if (itens.isNotEmpty) {
        throw StateError('Este pedido já possui um rascunho.');
      }
      itens.addAll(copias);
    });
    if (!salvo) {
      throw StateError('Não foi possível preparar os produtos do clone.');
    }
  }

  static Map<String, dynamic> _limparClone(Map<String, dynamic> mapa) => {
        for (final e in mapa.entries)
          e.key: switch (e.value) {
            Map valor => _limparClone(Map<String, dynamic>.from(valor)),
            List valor => [
                for (final v in valor)
                  v is Map ? _limparClone(Map<String, dynamic>.from(v)) : v
              ],
            _ => e.value,
          },
        if (mapa.containsKey('valorVenda')) ...{
          'iditensvenda': null,
          'hashprodutos': null,
          'novo': true,
          'conferidoNoCarrinho': false,
        },
      };

  Future<Map<String, dynamic>> pagar(
      PedidoDelivery pedido, int forma, double recebido,
      {double? valorOriginal,
      double? valorAPagar,
      double? desconto,
      String? cupom,
      double? acrescimo,
      String? chavePagamento,
      bool confirmarRecorrente = false,
      String? nomePagamento,
      int taxaClienteCentavos = 0,
      Map<String,String>? cobrancasC6,
      bool enviarChavePix = false,
      String? dataLancamento,
      List<ParcelasModelo> parcelasLista = const []}) async {
    if (pedido.pixCaixa != null) {
      throw StateError('Consulte o Pix pendente em Aguardando.');
    }
    if (pedido.pagamentoOnlineObrigatorio) {
      throw StateError(
          'O pagamento deste pedido é confirmado pelo site.');
    }
    if (cupom != null &&
        (FilaDeliveryOffline.local(pedido.id) ||
            pedido.possuiPagamentoRegistrado ||
            recebido + 0.009 < (valorAPagar ?? pedido.restante))) {
      throw StateError(
          'Use o cupom no pagamento integral de um pedido sincronizado.');
    }
    final totalOriginal = valorOriginal ?? pedido.total;
    final totalAPagar = valorAPagar ?? pedido.restante;
    final somenteCupom = forma == 0 && cupom != null && totalAPagar == 0 && recebido == 0;
    if ((!somenteCupom && forma < 1) ||
        (forma > 9 && forma <= 1000000) ||
        pedido.encerradoOperacional ||
        pedido.restante <= 0.009 ||
        (!somenteCupom && (totalAPagar <= 0.009 || recebido <= 0)) ||
        !recebido.isFinite) {
      throw StateError('Confira o valor do pagamento.');
    }
    if (forma != 1 && recebido > totalAPagar + 0.009) {
      throw StateError('Valor maior que o saldo do pedido.');
    }
    if (forma == 2 && (int.tryParse(pedido.cliente) ?? 0) <= 0) {
      throw StateError(
          'Selecione um cliente para lançar o pagamento em conta.');
    }
    final vencimento =
        dataLancamento ?? DateFormat('yyyy-MM-dd').format(DateTime.now());
    final parcelasParaEnvio = forma == 2
        ? [
            for (final parcela in parcelasLista)
              jsonEncode({
                'parcela': parcela.parcela,
                'valor': parcela.valorController?.text ?? parcela.valor,
                'vencimento': parcela.vencimento,
              }),
          ]
        : const <String>[];
    final troco =
        forma == 1 && recebido > totalAPagar ? recebido - totalAPagar : 0.0;
    final dados = <String, dynamic>{
      'id': pedido.id,
      if (enviarChavePix && !FilaDeliveryOffline.local(pedido.id))
        'enviarChavePix': true,
      if (taxaClienteCentavos > 0) 'taxa_cliente_centavos': taxaClienteCentavos,
      if (cobrancasC6 != null) 'cobrancas_c6': cobrancasC6,
      if (chavePagamento != null) 'chavePagamento': chavePagamento,
      if (confirmarRecorrente) 'confirmarRecorrente': true,
      'id_comanda': '0',
      'id_mesa': '0',
      'cliente': pedido.cliente,
      'editar_movimentacao': '0',
      'limpar_pagamentos_anteriores': '0',
      if (cupom != null) 'cupom': cupom,
      'valor_original': totalOriginal.toStringAsFixed(2),
      'valor_lancamento': recebido.toStringAsFixed(2),
      'pagamentoSelecionado': forma,
      if (nomePagamento?.trim().isNotEmpty == true)
        'nomePagamento': nomePagamento!.trim(),
      'quantidadePessoas': 1,
      'subTotal': totalOriginal.toStringAsFixed(2),
      'dataLancamento': vencimento,
      'parcelas': forma == 2 ? parcelasParaEnvio.length.toString() : '1',
      'parcelasLista': parcelasParaEnvio,
      'tipo': 'Delivery',
      'valortroco': troco.toStringAsFixed(2),
      'valor_da_entrega': pedido.texto('valordaentrega', '0'),
      'valoresProduto': '0',
      'novo': false,
      'tipodeentrega': pedido.tipoEntrega,
      'valorAPagarOriginal': totalOriginal.toStringAsFixed(2),
      'valorAPagar': totalAPagar.toStringAsFixed(2),
      'valordataxadeservico': '0',
      'valordesconto':
          (desconto ?? valorDelivery(pedido.dados['valorDesconto']))
              .toStringAsFixed(2),
      'valoracrescimo':
          (acrescimo ?? valorDelivery(pedido.dados['valorAcrescimo']))
              .toStringAsFixed(2),
      'produtosParaFinalizar': [],
    };
    if (FilaDeliveryOffline.local(pedido.id)) {
      if (cobrancasC6 != null) throw StateError('Recebimentos integrados exigem conexão.');
      return (await _exigirFilaLocal()).pagar(pedido.id, dados);
    }
    return salvar('delivery/pagar_pedido.php', dados);
  }
}
