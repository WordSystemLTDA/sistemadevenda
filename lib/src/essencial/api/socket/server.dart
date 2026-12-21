import 'dart:async';
import 'dart:convert';
import 'package:app/src/essencial/diagnosticos/registrador_diagnostico.dart';
import 'dart:io';
import 'dart:math';

import 'package:app/src/app_widget.dart';
import 'package:app/src/essencial/api/conexao.dart';
import 'package:app/src/essencial/api/socket/canal_atualizacao_online.dart';
import 'package:app/src/essencial/api/socket/protocolo_pedidos_rede.dart';
import 'package:app/src/essencial/api/socket/descoberta_atualizacao_online.dart';
import 'package:app/src/essencial/api/socket/atualizacao_de_tela.dart';
import 'package:app/src/essencial/api/socket/fila_impressao.dart';
import 'package:app/src/essencial/widgets/pendencias_impressao.dart';
import 'package:app/src/essencial/api/socket/modelos/modelo_retorno_socket.dart';
import 'package:app/src/essencial/config_sistema.dart';
import 'package:app/src/essencial/shared_prefs/chaves_sharedpreferences.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class Server extends ChangeNotifier {
  final FilaImpressao filaImpressao;
  final _impressoesAguardandoPedido =
      ValueNotifier<List<ImpressaoPendente>>(const []);

  Listenable get alteracoesImpressoesAguardandoPedido =>
      _impressoesAguardandoPedido;

  /// Uma única conferência, sem alterar a fila que efetivamente envia ao PC.
  List<ImpressaoPendente> get impressoesParaConferencia {
    final itens = {for (final item in filaImpressao.itens) item.id: item};
    for (final item in _impressoesAguardandoPedido.value) {
      itens.putIfAbsent(item.id, () => item);
    }
    return List.unmodifiable(itens.values);
  }

  void atualizarImpressoesAguardandoPedido(List<ImpressaoPendente> itens) {
    if (_descartado) return;
    final atuais = _impressoesAguardandoPedido.value;
    if (atuais.length == itens.length &&
        Iterable.generate(itens.length).every((i) =>
            atuais[i].mensagem == itens[i].mensagem &&
            atuais[i].erro == itens[i].erro &&
            atuais[i].servidor == itens[i].servidor)) {
      return;
    }
    _impressoesAguardandoPedido.value = List.unmodifiable(itens);
  }

  bool _descartado = false;
  Timer? _retentativaImpressao;
  Timer? _proximoLoteImpressao;
  final Map<String, DateTime> _consultasImpressao = {};
  final Map<String, Future<void>> _reenviosManuais = {};
  final DateTime Function() _agora;
  final Future<String?> Function()? _obterEscopoOnline;
  final DescobertaAtualizacaoOnline _descobertaOnline;
  String? _escopoOnline;
  String? _empresaOnline;
  String _nomeServidorImpressao = '';
  String? _erroConexao;
  String? get erroConexao => _erroConexao;
  String? executorPedidosRede;
  String? get escopoPedidosRede => _escopoOnline;
  void Function(Map<String, dynamic>)? aoResponderPedidoRede;
  void Function(Map<String, dynamic>)? aoCompartilharPedidosRede;

  bool enviarPedidoRede(Map<String, dynamic> mensagem) =>
      connected &&
      _escopoOnline != null &&
      mensagem[CanalAtualizacaoOnline.chaveEscopo] == _escopoOnline &&
      _enviarMensagemNoCanal(jsonEncode({
        ...mensagem,
        CanalAtualizacaoOnline.chaveEscopo: _escopoOnline,
      }));

  Server({
    FilaImpressao? filaImpressao,
    DateTime Function()? agora,
    Future<String?> Function()? obterEscopoOnline,
    DescobertaAtualizacaoOnline? descobertaOnline,
  })  : _agora = agora ?? DateTime.now,
        _obterEscopoOnline = obterEscopoOnline,
        _descobertaOnline = descobertaOnline ?? DescobertaAtualizacaoOnline(),
        filaImpressao = filaImpressao ?? FilaImpressao() {
    this.filaImpressao.addListener(_atualizarFilaImpressao);
  }

  void _atualizarFilaImpressao() {
    if (filaImpressao.itens.every((item) =>
        item.estado == EstadoImpressao.pausada ||
        item.estado == EstadoImpressao.aguardandoPedido)) {
      _retentativaImpressao?.cancel();
      _retentativaImpressao = null;
      _consultasImpressao.clear();
    } else if (!_descartado && !_desconexaoIntencional) {
      _retentativaImpressao ??= Timer.periodic(
        const Duration(seconds: 5),
        (_) => unawaited(processarImpressoesPendentes()),
      );
    }
    if (!_descartado) notifyListeners();
  }

  void abrirPendenciasImpressao(BuildContext context) {
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => PendenciasImpressao(
              fila: filaImpressao,
              reenviar: reenviarImpressao,
              limpar: limparImpressoes,
              pertenceAoEscopo: pertenceAEmpresaAtual,
              conexao: this,
              conectado: () => connected,
              mensagemConexao: () => erroConexao,
              itensParaConferencia: () => impressoesParaConferencia,
              pedidosAguardando: alteracoesImpressoesAguardandoPedido,
            )));
  }

  Future<void> reenviarImpressao(String id) {
    final emAndamento = _reenviosManuais[id];
    if (emAndamento != null) return emAndamento;
    late final Future<void> reenvio;
    reenvio = _reenviarImpressao(id).whenComplete(() {
      if (identical(_reenviosManuais[id], reenvio)) {
        _reenviosManuais.remove(id);
      }
    });
    _reenviosManuais[id] = reenvio;
    return reenvio;
  }

  Future<void> _reenviarImpressao(String id) async {
    if (_descartado || _desconexaoIntencional) {
      throw StateError(
          'Conecte ao servidor antes de reenviar. A impressão continua salva.');
    }
    await filaImpressao.carregar();
    final item = filaImpressao.itens.where((item) => item.id == id).firstOrNull;
    if (item == null) return;
    if (!pertenceAEmpresaAtual(item)) {
      throw StateError(
          'Entre na empresa deste pedido para reenviar a impressão.');
    }
    final obterEscopo = _obterEscopoOnline;
    final escopoAtual = obterEscopo != null
        ? await obterEscopo()
        : await _resolverEscopoOnline();
    if (escopoAtual == '' ||
        item.dados[CanalAtualizacaoOnline.chaveEscopo] != escopoAtual) {
      throw StateError(
          'Entre na conexão original deste pedido para reenviar a impressão.');
    }
    if (item.estado == EstadoImpressao.aguardandoPedido ||
        item.estado == EstadoImpressao.cancelamentoPendente) {
      throw StateError(
          'Confira o atendimento antes de reenviar esta impressão.');
    }
    _consultasImpressao.remove(id);
    final servidorAtual =
        connected && hostname.isNotEmpty && port > 0 ? '$hostname:$port' : '';
    await filaImpressao.autorizarReenvio(id,
        manual: item.estado != EstadoImpressao.aguardandoEnvio,
        servidor: servidorAtual);
    await processarImpressoesPendentes(reconectarAgora: true);
    if (!connected) {
      throw StateError(
          '${erroConexao ?? 'Não foi possível conectar ao servidor.'} A impressão continua salva e será enviada ao reconectar.');
    }
  }

  void Function(String tipo)? aoAtualizarDados;
  final _avisosDeTela = StreamController<String>.broadcast();
  Stream<String> get avisosDeTela => _avisosDeTela.stream;

  Future<void> enviarImpressoes(List<String> mensagens) async {
    if (mensagens.isEmpty) return;
    await filaImpressao.registrar(await _identificarEscopoImpressoes(mensagens),
        servidor: hostname.isEmpty ? '' : '$hostname:$port');
    // Escrever no socket nao aguarda a impressora. Conectar fica em segundo plano.
    if (connected) {
      await _reenviarMensagensPendentes();
    }
  }

  Future<void> prepararImpressoes(List<String> mensagens) async =>
      filaImpressao.registrar(await _identificarEscopoImpressoes(mensagens),
          servidor: hostname.isEmpty ? '' : '$hostname:$port',
          estado: EstadoImpressao.aguardandoPedido);

  Future<List<String>> _identificarEscopoImpressoes(
      List<String> mensagens) async {
    final obterEscopo = _obterEscopoOnline;
    final escopo = obterEscopo != null
        ? await obterEscopo()
        : await _resolverEscopoOnline();
    if (escopo == null) return mensagens;
    if (escopo.isEmpty) {
      throw StateError('Entre na empresa para enviar a impressao.');
    }
    return mensagens.map((mensagem) {
      final dados = Map<String, dynamic>.from(jsonDecode(mensagem) as Map);
      final anterior = dados[CanalAtualizacaoOnline.chaveEscopo];
      if (anterior != null && anterior != escopo) {
        throw StateError('A impressao pertence a outra conexao.');
      }
      return jsonEncode({...dados, CanalAtualizacaoOnline.chaveEscopo: escopo});
    }).toList();
  }

  Future<void> limparImpressoes(List<String> ids) async {
    final cancelar = <String>{};
    for (final id in ids) {
      final item =
          filaImpressao.itens.where((item) => item.id == id).firstOrNull;
      if (item == null ||
          !_pertenceAConexao(item) ||
          item.estado == EstadoImpressao.aguardandoPedido) {
        continue;
      }
      cancelar.add(id);
      _consultasImpressao.remove(id);
    }
    await filaImpressao.cancelarLote(cancelar);
    unawaited(processarImpressoesPendentes());
  }

  void avisarFalhaImpressao(Object erro) {
    log('Falha ao salvar impressão; atendimento liberado', error: erro);
    final context = navigatorKey?.currentContext;
    if (context == null || !context.mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(
      content: Text('Impressão não salva. Confira o pedido com a cozinha.'),
      showCloseIcon: true,
    ));
  }

  Future<void> processarImpressoesPendentes(
      {bool reconectarAgora = false}) async {
    if (_descartado || _desconexaoIntencional) return;
    try {
      await filaImpressao.carregar();
      if (!connected) {
        if (reconectarAgora) {
          final conexao = await ConfigSharedPreferences().getConexao();
          if (conexao != null && !_descartado && !_desconexaoIntencional) {
            await connect(conexao.servidor, conexao.porta);
          }
        }
      }
      if (!connected) {
        if (_conexaoEmAndamento == null && _temporizadorReconexao == null) {
          if (hostname.isNotEmpty && port > 0) {
            _agendarReconexao();
          } else {
            final conexao = await ConfigSharedPreferences().getConexao();
            if (conexao != null && !_descartado && !_desconexaoIntencional) {
              await connect(conexao.servidor, conexao.porta);
            }
          }
        }
        return;
      }
      await _adotarImpressoesNaoEnviadasNoServidorAtual();
      await _reenviarMensagensPendentes();
    } catch (erro, stack) {
      log('Falha na recuperacao automatica da impressao',
          error: erro, stackTrace: stack);
    }
  }

  bool pertenceAEmpresaAtual(ImpressaoPendente item) {
    final empresa = item.dados['idEmpresa']?.toString() ?? '';
    return empresa.isEmpty || empresa == usuarioProvedor.usuario?.empresa;
  }

  bool _pertenceAConexao(ImpressaoPendente item) {
    if (item.dados[CanalAtualizacaoOnline.chaveEscopo] != _escopoOnline) {
      return false;
    }
    if (item.servidor.isNotEmpty && item.servidor != '$hostname:$port') {
      return false;
    }
    return pertenceAEmpresaAtual(item);
  }

  Future<Set<String>> _adotarImpressoesNaoEnviadasNoServidorAtual() async {
    if (!connected || hostname.isEmpty || port <= 0) return const <String>{};
    final transferidas = await filaImpressao.transferirNaoEnviadasParaServidor(
      '$hostname:$port',
      empresa: usuarioProvedor.usuario?.empresa ?? '',
      escopoOnline: _escopoOnline,
    );
    for (final id in transferidas) {
      _consultasImpressao.remove(id);
    }
    return transferidas;
  }

  Future<void> _enviarImpressoesAguardando() async {
    await filaImpressao.carregar();
    var enviados = 0;
    // Envios novos nao aguardam as consultas dos pedidos anteriores.
    final itens = filaImpressao.itens;
    for (final item in [
      ...itens.where((item) => item.estado == EstadoImpressao.aguardandoEnvio),
      ...itens.where((item) => item.estado != EstadoImpressao.aguardandoEnvio),
    ]) {
      if (enviados >= 3) break;
      if (!connected || channel == null) break;
      if (!_pertenceAConexao(item)) continue;
      if (item.estado == EstadoImpressao.aguardandoPedido ||
          item.estado == EstadoImpressao.pausada) {
        continue;
      }
      if (item.estado == EstadoImpressao.cancelamentoPendente) {
        final ultima = _consultasImpressao[item.id];
        if (ultima != null &&
            _agora().difference(ultima) < const Duration(minutes: 1)) {
          continue;
        }
        _consultasImpressao[item.id] = _agora();
        final enviada = _enviarMensagemNoCanal(jsonEncode({
          'tipo': 'CancelarImpressao',
          'protocoloImpressao': 2,
          'idRequisicao': item.id,
          'idEmpresa': item.dados['idEmpresa'],
          'nomedopc': item.dados['nomedopc'],
        }));
        if (!enviada) {
          _consultasImpressao.remove(item.id);
          _processarQuedaConexao();
          break;
        }
        enviados++;
        continue;
      }
      if (item.estado != EstadoImpressao.aguardandoEnvio) {
        if (!const {'1', '2', '3'}
            .contains(item.dados['tipoImpressao']?.toString())) {
          continue;
        }
        final ultima = _consultasImpressao[item.id] ?? item.ultimaTentativa;
        final intervalo = !_consultasImpressao.containsKey(item.id)
            ? const Duration(seconds: 15)
            : const Duration(minutes: 1);
        if (ultima != null && _agora().difference(ultima) < intervalo) {
          continue;
        }
        _consultasImpressao[item.id] = _agora();
        // Consulta nao imprime. Continue acompanhando quedas prolongadas ate
        // receber ACK ou pausa explicita do executor, sem repetir a via.
        // Consulta o mesmo ID antes de repetir: o ACK pode ter se perdido.
        final enviada = _enviarMensagemNoCanal(jsonEncode({
          'tipo': 'ConsultarImpressao',
          'protocoloImpressao': 2,
          'idRequisicao': item.id,
          'idEmpresa': item.dados['idEmpresa'],
          'nomedopc': item.dados['nomedopc'],
        }));
        if (!enviada) {
          _processarQuedaConexao();
          break;
        }
        enviados++;
        continue;
      }
      final canalEnvio = channel;
      if (!await filaImpressao.iniciarEnvio(item.id, agora: _agora())) continue;
      if (!connected ||
          !identical(channel, canalEnvio) ||
          !_pertenceAConexao(item)) {
        await filaImpressao.registrarErro(item.id,
            'Conexao interrompida. Aguardando recuperacao automatica.');
        break;
      }
      enviados++;
      if (!_enviarMensagemNoCanal(
          jsonEncode({...item.dados, 'protocoloImpressao': 2}))) {
        await filaImpressao.registrarErro(item.id,
            'Conexao interrompida. Aguardando recuperacao automatica.');
        _processarQuedaConexao();
        break;
      }
    }
  }

  WebSocketChannel? channel;

  bool connected = false;
  String nomedopc = '';
  String hostname = '';
  int port = 0;
  bool aparecendoModalReconectar = false;

  bool _desconexaoIntencional = false;
  int _tentativaReconexao = 0;
  Timer? _temporizadorReconexao;
  Completer<bool>? _conexaoEmAndamento;
  HttpClient? _clienteConexao;
  int _geracaoConexao = 0;
  bool _reenviandoMensagensPendentes = false;
  bool _novoEnvioSolicitado = false;

  static const Duration _timeoutConexao = Duration(seconds: 8);
  static const Duration _timeoutFechamento = Duration(seconds: 1);
  static const int _maximoMensagensPendentes = 200;
  static const String _chaveMensagensPendentes =
      'fila_mensagens_socket_pendentes';

  /// Ao voltar do segundo plano ou trocar de rede, o socket antigo pode ainda
  /// parecer conectado, embora o SO ja tenha encerrado a conexao. Renova o
  /// canal imediatamente; a fila consulta os mesmos IDs antes de reimprimir.
  Future<bool> retomarConexao(String ip, String porta,
      {bool renovarCanal = false}) async {
    if (!renovarCanal) return connect(ip, porta);
    final numeroPorta = int.tryParse(porta.trim());
    if (_descartado ||
        ip.trim().isEmpty ||
        numeroPorta == null ||
        numeroPorta <= 0 ||
        numeroPorta > 65535) {
      return false;
    }
    _cancelarTentativaConexao();
    final geracao = _geracaoConexao;
    _tentativaReconexao = 0;
    _temporizadorReconexao?.cancel();
    _temporizadorReconexao = null;
    await _encerrarCanalAtual();
    if (_descartado || geracao != _geracaoConexao) return false;
    return connect(ip, porta);
  }

  Future<bool> connect(String ip, String porta) async {
    if (_descartado) return false;
    ip = ip.trim();
    final portaInicial = int.tryParse(porta.trim());
    if (ip.isEmpty ||
        portaInicial == null ||
        portaInicial <= 0 ||
        portaInicial > 65535) {
      return false;
    }
    var portaConvertida = portaInicial;
    unawaited(
        filaImpressao.carregar().catchError((Object erro, StackTrace stack) {
      log('Falha ao recuperar impressoes pendentes',
          error: erro, stackTrace: stack);
    }));
    if (_conexaoEmAndamento != null) {
      if (hostname == ip && port == portaConvertida) {
        return _conexaoEmAndamento!.future;
      }
      _cancelarTentativaConexao();
    }
    if (connected &&
        channel != null &&
        hostname == ip &&
        port == portaConvertida) {
      final geracaoAtual = _geracaoConexao;
      final obterEscopo = _obterEscopoOnline;
      final escopoAtual = obterEscopo != null
          ? await obterEscopo()
          : await _resolverEscopoOnline();
      if (!_tentativaConexaoAtual(geracaoAtual)) return false;
      if (_escopoOnline == escopoAtual) return true;
    }

    final Completer<bool> completer = Completer<bool>();
    _conexaoEmAndamento = completer;
    final geracao = ++_geracaoConexao;
    HttpClient? cliente;

    try {
      _desconexaoIntencional = false;
      _atualizarFilaImpressao();
      hostname = ip;
      port = portaConvertida;
      _temporizadorReconexao?.cancel();
      _temporizadorReconexao = null;

      await _encerrarCanalAtual();
      if (!_tentativaConexaoAtual(geracao)) return false;

      final obterEscopo = _obterEscopoOnline;
      final escopo = obterEscopo != null
          ? await obterEscopo()
          : await _resolverEscopoOnline();
      if (!_tentativaConexaoAtual(geracao)) return false;
      _escopoOnline = escopo;
      _empresaOnline = null;
      var nomeServidorImpressao = '';
      // String vazia significa online ainda sem uma sessao de empresa valida.
      if (escopo == '') return false;
      if (escopo != null) {
        _proximoLoteImpressao?.cancel();
        _proximoLoteImpressao = null;
        _empresaOnline = escopo.split('|').last;
        try {
          final descoberto = await _descobertaOnline.descobrir(
            escopo: escopo,
            ipPreferencial: ip,
          );
          if (!_tentativaConexaoAtual(geracao)) return false;
          if (descoberto != null) {
            ip = descoberto.ip;
            portaConvertida = descoberto.porta;
            nomeServidorImpressao = descoberto.nome.trim();
          }
        } catch (erro) {
          log('Descoberta indisponivel; tentando o IP configurado',
              error: erro);
        }
        hostname = ip;
        port = portaConvertida;
      }

      cliente = HttpClient()..connectionTimeout = _timeoutConexao;
      _clienteConexao = cliente;
      final WebSocket socket = await WebSocket.connect(
        Uri(
                scheme: 'ws',
                host: ip,
                port: portaConvertida,
                queryParameters: escopo == null
                    ? null
                    : {
                        CanalAtualizacaoOnline.parametroEscopo: escopo,
                      })
            .toString(),
        customClient: cliente,
      ).timeout(_timeoutConexao, onTimeout: () {
        cliente?.close(force: true);
        throw TimeoutException(
            'O servidor local nao respondeu.', _timeoutConexao);
      });
      if (!_tentativaConexaoAtual(geracao)) {
        unawaited(socket.close());
        return false;
      }
      if (escopo != null &&
          obterEscopo == null &&
          escopo != await _resolverEscopoOnline()) {
        unawaited(socket.close());
        return false;
      }
      if (!_tentativaConexaoAtual(geracao)) {
        unawaited(socket.close());
        return false;
      }
      socket.pingInterval = const Duration(seconds: 5);

      final WebSocketChannel canalConexao = IOWebSocketChannel(socket);
      channel = canalConexao;
      canalConexao.stream.listen(
        (message) {
          if (!identical(channel, canalConexao)) {
            return;
          }

          onData(message);
        },
        onError: (error) {
          if (!identical(channel, canalConexao)) {
            return;
          }

          log('WebSocket erro: $error');
          _processarQuedaConexao();
        },
        onDone: () {
          if (!identical(channel, canalConexao)) {
            return;
          }

          log('WebSocket conexao finalizada (onDone).');
          _processarQuedaConexao();
        },
        cancelOnError: true,
      );

      await canalConexao.ready.timeout(_timeoutConexao);
      if (!_tentativaConexaoAtual(geracao) ||
          !identical(channel, canalConexao)) {
        return false;
      }
      _nomeServidorImpressao = nomeServidorImpressao;
      _erroConexao = null;
      connected = true;
      _consultasImpressao.clear();
      _tentativaReconexao = 0;
      notifyListeners();

      for (final tipo in ['Mesa', 'Comanda', 'Balcão', 'Delivery']) {
        _notificarAtualizacao(tipo);
        AtualizacaoDeTela().call(ModeloRetornoSocket(tipo: tipo));
      }

      try {
        await _adotarImpressoesNaoEnviadasNoServidorAtual();
      } catch (erro, stack) {
        log('Falha ao transferir impressoes para o servidor conectado',
            error: erro, stackTrace: stack);
      }

      unawaited(_enviarHandshakeRede());
      unawaited(_reenviarMensagensPendentes());

      if (!completer.isCompleted) completer.complete(true);
      return true;
    } catch (e, stackTrace) {
      log('Excecao ao conectar', error: e, stackTrace: stackTrace);
      if (_tentativaConexaoAtual(geracao)) {
        _erroConexao = e is WebSocketException && e.httpStatusCode == 403
            ? 'O servidor recusou a conexão. Confira no PC se a conexão (Local/Online) e a empresa são as mesmas do celular.'
            : 'Não foi possível conectar ao servidor.';
        _processarQuedaConexao();
        if (!_descartado) notifyListeners();
      }
      return false;
    } finally {
      cliente?.close(force: true);
      if (identical(_clienteConexao, cliente)) _clienteConexao = null;
      if (!completer.isCompleted) completer.complete(false);
      if (identical(_conexaoEmAndamento, completer)) _conexaoEmAndamento = null;
    }
  }

  bool _tentativaConexaoAtual(int geracao) =>
      !_descartado && !_desconexaoIntencional && geracao == _geracaoConexao;

  Future<String?> _resolverEscopoOnline() async {
    final config = await ConfigSharedPreferences().getConexao();
    if (config?.tipoConexao != 'online') return null;
    final empresa = usuarioProvedor.usuario?.empresa ?? '';
    return CanalAtualizacaoOnline.criarEscopo(
            (await Apis().getConexao()).servidor, empresa) ??
        '';
  }

  void _cancelarTentativaConexao() {
    _geracaoConexao++;
    _clienteConexao?.close(force: true);
    _clienteConexao = null;
    final tentativa = _conexaoEmAndamento;
    _conexaoEmAndamento = null;
    if (tentativa != null && !tentativa.isCompleted) tentativa.complete(false);
  }

  Future<void> disconnect() async {
    _desconexaoIntencional = true;
    _erroConexao = null;
    _cancelarTentativaConexao();
    _tentativaReconexao = 0;
    _temporizadorReconexao?.cancel();
    _temporizadorReconexao = null;
    _retentativaImpressao?.cancel();
    _retentativaImpressao = null;
    await _encerrarCanalAtual();
    _escopoOnline = null;
    _empresaOnline = null;
  }

  Future<void> _encerrarCanalAtual() async {
    final WebSocketChannel? canalAtual = channel;
    final bool haviaConexao = channel != null || connected;

    channel = null;
    connected = false;
    _nomeServidorImpressao = '';
    executorPedidosRede = null;

    if (haviaConexao && !_descartado) {
      notifyListeners();
    }

    if (canalAtual != null) {
      try {
        await canalAtual.sink.close().timeout(_timeoutFechamento);
      } catch (_) {
        // Ignora erro no fechamento do canal.
      }
    }
  }

  void _processarQuedaConexao() {
    final bool haviaConexao = channel != null || connected;
    if (haviaConexao) unawaited(_encerrarCanalAtual());

    if (_desconexaoIntencional || _descartado) {
      log('Reconexao ignorada: desconexao intencional.');
      return;
    }

    _agendarReconexao();
  }

  void _agendarReconexao() {
    if (_desconexaoIntencional || _descartado) {
      return;
    }

    if (_temporizadorReconexao != null) {
      return;
    }

    final Duration atraso = _calcularAtrasoReconexao();
    _tentativaReconexao = (_tentativaReconexao + 1).clamp(0, 4);

    log('Tentando reconectar em ${atraso.inSeconds} segundos...');
    _temporizadorReconexao = Timer(atraso, () async {
      _temporizadorReconexao = null;

      if (_desconexaoIntencional || _descartado) {
        return;
      }

      final ConfigSharedPreferences config = ConfigSharedPreferences();
      if (hostname.isNotEmpty && port > 0) {
        await connect(hostname, '$port');
        return;
      }
      final conexao = await config.getConexao();

      if (conexao == null ||
          conexao.servidor.isEmpty ||
          conexao.porta.isEmpty) {
        log('Dados de conexao nao encontrados para reconectar.');
        return;
      }

      await connect(conexao.servidor, conexao.porta);
    });
  }

  Duration _calcularAtrasoReconexao() {
    final int segundos = (2 * (1 << _tentativaReconexao)).clamp(2, 30);
    return Duration(seconds: segundos);
  }

  Future<void> _enviarHandshakeRede() async {
    final canal = channel;
    final String nomeDispositivo = await _obterNomeDispositivo();
    final String? ip = await _obterIpLocal();
    if (_descartado || !connected || !identical(channel, canal)) return;

    final Map<String, dynamic> mensagem = <String, dynamic>{
      'tipo': 'Rede',
      'nomedopc': nomeDispositivo,
      'tipodeempresa': '2',
      'nomedosistema': 'Big Chef Garcom',
      'sistemaoperacional': Platform.operatingSystem,
      'ip': ip ?? '',
    };

    nomedopc = nomeDispositivo;
    write(jsonEncode(mensagem));
  }

  Future<String> _obterNomeDispositivo() async {
    try {
      final DeviceInfoPlugin deviceInfo = DeviceInfoPlugin();

      if (Platform.isAndroid) {
        final AndroidDeviceInfo androidInfo = await deviceInfo.androidInfo;
        final String modeloAndroid = androidInfo.model.trim();
        if (modeloAndroid.isNotEmpty) {
          return modeloAndroid;
        }
      }

      if (Platform.isIOS) {
        final IosDeviceInfo iosInfo = await deviceInfo.iosInfo;
        final String nomeIos = iosInfo.name.trim();
        if (nomeIos.isNotEmpty) {
          return nomeIos;
        }

        final String modeloIos = iosInfo.model.trim();
        if (modeloIos.isNotEmpty) {
          return modeloIos;
        }
      }
    } catch (_) {
      // Ignora erro de leitura do DeviceInfo.
    }

    final String nomeHost = Platform.localHostname.trim();
    if (nomeHost.isNotEmpty) {
      return nomeHost;
    }

    final String fallbackAmbiente = (Platform.environment['COMPUTERNAME'] ??
            Platform.environment['HOSTNAME'] ??
            Platform.environment['USER'] ??
            '')
        .trim();
    if (fallbackAmbiente.isNotEmpty) {
      return fallbackAmbiente;
    }

    return 'Dispositivo';
  }

  Future<String?> _obterIpLocal() async {
    try {
      final String ip = await ConfigSistema.retornarIPMaquina();
      return ip.isEmpty ? null : ip;
    } catch (_) {
      return null;
    }
  }

  String _serializarMensagemEnvelope(Map<String, dynamic> mensagem) {
    return jsonEncode(<String, dynamic>{
      if (_escopoOnline != null)
        CanalAtualizacaoOnline.chaveEscopo: _escopoOnline,
      'type': 'customMessage',
      'data': <String, dynamic>{
        'customType': 'modelo_retorno_socket',
        'customData': mensagem,
      },
      'timestamp': DateTime.now().toIso8601String(),
    });
  }

  Map<String, dynamic>? _desserializarMensagem(Map envelope) {
    final dados = envelope['data'];
    if (envelope['type'] == 'customMessage' && dados is Map) {
      final customData = dados['customData'];
      if (customData is Map && customData['tipo'] != null) {
        return Map<String, dynamic>.from(customData);
      }
    }
    return envelope['tipo'] == null
        ? null
        : Map<String, dynamic>.from(envelope);
  }

  Map<String, dynamic>? _decodificarMensagemParaMapa(String mensagem) {
    try {
      final dynamic mensagemDecodificada = jsonDecode(mensagem);
      if (mensagemDecodificada is Map) {
        return Map<String, dynamic>.from(mensagemDecodificada);
      }
    } catch (_) {
      // Ignora mensagens nao JSON.
    }

    return null;
  }

  String? _obterIdRequisicaoDaMensagemMapa(Map<String, dynamic>? mensagemMapa) {
    if (mensagemMapa == null) {
      return null;
    }

    final dynamic idRequisicao = mensagemMapa['idRequisicao'];
    if (idRequisicao == null) {
      return null;
    }

    final String idRequisicaoNormalizado = idRequisicao.toString().trim();
    if (idRequisicaoNormalizado.isEmpty) {
      return null;
    }

    return idRequisicaoNormalizado;
  }

  bool _mensagemExigeConfirmacaoEntrega(String mensagem) {
    final Map<String, dynamic>? mensagemMapa =
        _decodificarMensagemParaMapa(mensagem);
    if (mensagemMapa == null) {
      return false;
    }

    final bool possuiTipoImpressao = mensagemMapa['tipoImpressao'] != null;
    final bool possuiIdRequisicao =
        _obterIdRequisicaoDaMensagemMapa(mensagemMapa) != null;
    return possuiTipoImpressao && possuiIdRequisicao;
  }

  String? _extrairIdRequisicaoDaReferenciaImpressao(
      String? referenciaImpressaoOrigem) {
    final String referenciaNormalizada =
        (referenciaImpressaoOrigem ?? '').trim();
    if (referenciaNormalizada.isEmpty) {
      return null;
    }

    // Evita depender de `Iterable.last`: referencias incompletas ou alteradas
    // pelo servidor nunca devem gerar "Bad state: No element" no cliente.
    final int ultimoSeparador = referenciaNormalizada.lastIndexOf('|');
    final String ultimoTrecho =
        referenciaNormalizada.substring(ultimoSeparador + 1).trim();
    if (ultimoTrecho.isEmpty || ultimoTrecho == '-') {
      return null;
    }

    return ultimoTrecho;
  }

  // A solicitação expira junto com a cobrança e não pode entrar na fila offline.
  bool solicitarImpressaoC6(Map<String, dynamic> dados) {
    if (!connected || _escopoOnline == '') return false;
    final referencia = dados['id']?.toString() ?? '';
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(referencia)) return false;
    final pc = dados['nomedopc']?.toString().trim() ?? '';
    if (pc.isEmpty && _nomeServidorImpressao.isEmpty) return false;
    return _enviarMensagemNoCanal(jsonEncode({
      ...dados,
      'nomedopc': pc.isEmpty ? _nomeServidorImpressao : pc,
      'tipo': 'CobrancaC6',
      'tipoImpressao': 'qr_c6',
      'idRequisicao':
          'qr-c6-${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 32)}',
      'enviarDeVolta': false,
    }));
  }

  bool _enviarMensagemNoCanal(String mensagem) {
    if (channel == null || !connected) {
      return false;
    }

    var mensagemParaEnviar = mensagem;
    try {
      final dynamic mensagemDecodificada = jsonDecode(mensagem);
      if (mensagemDecodificada is Map && mensagemDecodificada['tipo'] != null) {
        final dadosEnvio = Map<String, dynamic>.from(mensagemDecodificada);
        if (dadosEnvio['tipoImpressao']?.toString() == '3' &&
            (dadosEnvio['nomedopc']?.toString().trim() ?? '').isEmpty &&
            _nomeServidorImpressao.isNotEmpty) {
          // Centrais anteriores devolvem o entregador sem destino ao celular.
          // O servidor descoberto no mesmo escopo resolve a impressora do caixa.
          dadosEnvio['nomedopc'] = _nomeServidorImpressao;
        }
        if (_escopoOnline != null) {
          final escopoMensagem = dadosEnvio[CanalAtualizacaoOnline.chaveEscopo];
          if (escopoMensagem != null && escopoMensagem != _escopoOnline) {
            return false;
          }
          final dados =
              CanalAtualizacaoOnline.mensagem(dadosEnvio, _escopoOnline!);
          if (dados == null) return false;
          mensagemParaEnviar = _serializarMensagemEnvelope(dados);
        } else {
          mensagemParaEnviar = _serializarMensagemEnvelope(dadosEnvio);
        }
      } else if (_escopoOnline != null) {
        return false;
      }
    } catch (_) {
      if (_escopoOnline != null) return false;
      // Mensagem nao e JSON valido. Mantem envio bruto para compatibilidade.
    }

    try {
      channel!.sink.add(mensagemParaEnviar);
      return true;
    } catch (e, stackTrace) {
      log('Falha ao enviar mensagem no socket',
          error: e, stackTrace: stackTrace);
      return false;
    }
  }

  bool write(String message) {
    if (_escopoOnline != null) {
      try {
        if (_obterEscopoOnline == null &&
            usuarioProvedor.usuario?.empresa != _empresaOnline) {
          return false;
        }
        final dados = Map<String, dynamic>.from(jsonDecode(message) as Map);
        final aviso = CanalAtualizacaoOnline.mensagem(dados, _escopoOnline!);
        if (aviso == null) return false;
        message = jsonEncode({
          ...aviso,
          CanalAtualizacaoOnline.chaveEscopo: _escopoOnline,
        });
      } catch (_) {
        return false;
      }
    }
    if (_mensagemExigeConfirmacaoEntrega(message)) {
      unawaited(enviarImpressoes([message])
          .catchError((Object erro, StackTrace stack) {
        log('Falha ao registrar impressao', error: erro, stackTrace: stack);
        final context = navigatorKey?.currentContext;
        if (context != null && context.mounted) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(
            duration: Duration(seconds: 5),
            content: Text(
                'Falha ao salvar a impressao. Confira o pedido com a cozinha antes de sair.'),
          ));
        }
      }));
      return connected;
    }
    final enviado = _enviarMensagemNoCanal(message);
    if (!enviado) unawaited(_enfileirarMensagemPendente(message));
    return enviado;
  }

  Future<List<String>> _carregarMensagensPendentes() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    return prefs.getStringList(_chaveMensagensPendentes) ?? <String>[];
  }

  Future<void> _salvarMensagensPendentes(List<String> mensagens) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    if (mensagens.isEmpty) {
      await prefs.remove(_chaveMensagensPendentes);
      return;
    }

    await prefs.setStringList(_chaveMensagensPendentes, mensagens);
  }

  Future<void> _enfileirarMensagemPendente(String mensagem) async {
    try {
      await filaImpressao.carregar();
      final List<String> pendentes = await _carregarMensagensPendentes();

      if (!pendentes.contains(mensagem)) {
        pendentes.add(mensagem);
      }

      if (pendentes.length > _maximoMensagensPendentes) {
        final int quantidadeParaRemover =
            pendentes.length - _maximoMensagensPendentes;
        pendentes.removeRange(0, quantidadeParaRemover);
      }

      await _salvarMensagensPendentes(pendentes);
    } catch (e, stackTrace) {
      log('Falha ao enfileirar mensagem pendente',
          error: e, stackTrace: stackTrace);
    }
  }

  Future<void> _reenviarMensagensPendentes() async {
    try {
      await filaImpressao.carregar();
    } catch (erro, stack) {
      log('Falha ao recuperar a fila para envio',
          error: erro, stackTrace: stack);
      return;
    }
    if (_reenviandoMensagensPendentes) {
      _novoEnvioSolicitado = true;
      return;
    }
    if (channel == null || !connected) return;

    _reenviandoMensagensPendentes = true;
    _novoEnvioSolicitado = false;
    var loteConcluido = false;

    try {
      await _enviarImpressoesAguardando();
      loteConcluido = true;

      final List<String> pendentes = await _carregarMensagensPendentes();
      if (pendentes.isEmpty) {
        return;
      }

      final List<String> restantes = <String>[];

      for (int indice = 0; indice < pendentes.length; indice++) {
        final String mensagem = pendentes[indice];
        if (_escopoOnline != null) {
          final mapa = _decodificarMensagemParaMapa(mensagem);
          // Avisos antigos/de outra conta nao sao reemitidos no escopo novo.
          if (mapa?[CanalAtualizacaoOnline.chaveEscopo] != _escopoOnline) {
            // Filas locais/legadas permanecem salvas para seu transporte original.
            if (mapa?[CanalAtualizacaoOnline.chaveEscopo] == null ||
                mapa?['tipoImpressao'] != null) {
              restantes.add(mensagem);
            }
            continue;
          }
        }
        final bool enviado = _enviarMensagemNoCanal(mensagem);

        if (!enviado) {
          restantes.addAll(pendentes.sublist(indice));
          break;
        }
      }

      await _salvarMensagensPendentes(restantes);
    } catch (e, stackTrace) {
      log('Falha ao reenviar mensagens pendentes',
          error: e, stackTrace: stackTrace);
      _novoEnvioSolicitado = false;
      loteConcluido = false;
    } finally {
      _reenviandoMensagensPendentes = false;
      if (loteConcluido &&
          !_descartado &&
          connected &&
          (_novoEnvioSolicitado ||
              (filaImpressao.itens.any((item) =>
                  item.estado == EstadoImpressao.aguardandoEnvio &&
                  _pertenceAConexao(item))))) {
        _proximoLoteImpressao ??= Timer(const Duration(milliseconds: 50), () {
          _proximoLoteImpressao = null;
          unawaited(_reenviarMensagensPendentes());
        });
      }
    }
  }

  Future<void> onData(dynamic data) async {
    try {
      final envelope =
          data is String ? _decodificarMensagemParaMapa(data) : data;
      if (envelope is! Map) return;
      if (envelope['type'] == 'heartbeat_ping') {
        channel?.sink.add(jsonEncode({
          'type': 'heartbeat_pong',
          'timestamp': DateTime.now().toIso8601String(),
        }));
        return;
      }

      Map<String, dynamic>? mensagem;
      if (_escopoOnline != null) {
        if (_obterEscopoOnline == null &&
            usuarioProvedor.usuario?.empresa != _empresaOnline) {
          return;
        }
        if (envelope[CanalAtualizacaoOnline.chaveEscopo] != _escopoOnline) {
          return;
        }
        final payload = envelope['data'];
        final mapa = payload is Map ? payload['customData'] : null;
        if (mapa is! Map) return;
        mensagem = CanalAtualizacaoOnline.mensagem(
            Map<String, dynamic>.from(mapa), _escopoOnline!,
            aceitarResposta: true);
      } else {
        mensagem = _desserializarMensagem(envelope);
      }
      if (mensagem == null || mensagem['tipo'] == null) {
        return;
      }

      if (_escopoOnline != null &&
          mensagem['tipo'] == ProtocoloPedidosRede.anuncio) {
        executorPedidosRede = mensagem['executorImpressaoRede'] as String;
        if (!_descartado) notifyListeners();
        return;
      }
      if (_escopoOnline != null &&
          mensagem['tipo'] == ProtocoloPedidosRede.lista) {
        if (mensagem['executorImpressaoRede'] == executorPedidosRede) {
          aoCompartilharPedidosRede?.call(mensagem);
        }
        return;
      }
      if (_escopoOnline != null &&
          mensagem['tipo'] == ProtocoloPedidosRede.resposta) {
        aoResponderPedidoRede?.call(mensagem);
        return;
      }

      // ACKs sao lidos sem desserializar produtos: uma resposta nao precisa de
      // todos os campos obrigatorios de um produto para confirmar a impressao.
      if (mensagem['tipo'] == 'RespostaImpressao' &&
          mensagem['tipoResposta'] == 'impressao') {
        final String? idRequisicao = (mensagem['idRequisicao']?.toString() ??
                _extrairIdRequisicaoDaReferenciaImpressao(
                    mensagem['referenciaImpressaoOrigem']?.toString()))
            ?.trim();

        if (idRequisicao != null && idRequisicao.isNotEmpty) {
          await filaImpressao.carregar();
          final item = filaImpressao.itens
              .where((e) => e.id == idRequisicao)
              .firstOrNull;
          if (item == null ||
              !_pertenceAConexao(item) ||
              item.estado == EstadoImpressao.aguardandoPedido) {
            return;
          }
          final empresaResposta = mensagem['idEmpresa']?.toString() ?? '';
          if (empresaResposta.isNotEmpty &&
              empresaResposta != item.dados['idEmpresa']?.toString()) {
            return;
          }
          final protocoloConfirmado = mensagem['protocoloImpressao'] == 2 ||
              item.dados['tipoImpressao']?.toString() != '1';
          if ((mensagem['statusResposta'] == 'sucesso' ||
                  mensagem['statusResposta'] == 'cancelada' ||
                  mensagem['statusResposta'] == 'dispensada') &&
              protocoloConfirmado) {
            await filaImpressao.confirmar(idRequisicao,
                cancelada: mensagem['statusResposta'] == 'cancelada');
            _consultasImpressao.remove(idRequisicao);
          } else if (item.estado == EstadoImpressao.cancelamentoPendente) {
            return;
          } else if (mensagem['statusResposta'] == 'pausada') {
            await filaImpressao.pausar(
                idRequisicao,
                mensagem['mensagemErro']?.toString() ??
                    'Impressão pausada no servidor.');
          } else if (mensagem['statusResposta'] == 'naoEncontrada' &&
              protocoloConfirmado) {
            if (item.dados['tipoImpressao']?.toString() != '1') {
              // Servidores antigos nao registravam consumo/entregador. A
              // ausencia do registro nao prova que o papel deixou de sair.
              await filaImpressao.registrarErro(idRequisicao,
                  'O servidor nao localizou a confirmacao deste comprovante. Confira se o papel ja saiu antes de reenviar.');
            } else if (item.dados['protocoloImpressao'] == 2) {
              await filaImpressao.autorizarReenvio(idRequisicao);
              unawaited(processarImpressoesPendentes());
            } else {
              await filaImpressao.registrarErro(idRequisicao,
                  'Impressao anterior a atualizacao. Confira com a cozinha antes de reenviar.');
            }
          } else if (mensagem['statusResposta'] == 'erro') {
            await filaImpressao.registrarErro(
                idRequisicao,
                mensagem['mensagemErro']?.toString() ??
                    'Falha no servidor de impressao.');
          } else if (mensagem['statusResposta'] == 'sucesso' &&
              !protocoloConfirmado) {
            await filaImpressao.registrarErro(idRequisicao,
                'Servidor sem confirmacao de execucao. Atualize o servidor de impressao.');
          }
        }

        if (!_descartado) notifyListeners();
        return;
      }

      final ModeloRetornoSocket dados = ModeloRetornoSocket.fromMap(mensagem);

      if (dados.tipo == 'PC') {
        nomedopc = dados.nomedopc ?? '';
        notifyListeners();
        return;
      }

      _notificarAtualizacao(dados.tipo);
      AtualizacaoDeTela().call(dados);
      notifyListeners();
    } catch (e, stackTrace) {
      log('erro em onData', error: e, stackTrace: stackTrace);
    }
  }

  void _notificarAtualizacao(String tipo) {
    if (_descartado) return;
    _avisosDeTela.add(tipo);
    aoAtualizarDados?.call(tipo);
  }

  @override
  void dispose() {
    _descartado = true;
    unawaited(_avisosDeTela.close());
    _proximoLoteImpressao?.cancel();
    _cancelarTentativaConexao();
    unawaited(_encerrarCanalAtual());
    _temporizadorReconexao?.cancel();
    _retentativaImpressao?.cancel();
    filaImpressao.removeListener(_atualizarFilaImpressao);
    filaImpressao.dispose();
    _impressoesAguardandoPedido.dispose();
    super.dispose();
  }
}
