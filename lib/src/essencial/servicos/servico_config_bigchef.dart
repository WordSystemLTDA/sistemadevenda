import 'dart:convert';
import 'package:app/src/essencial/diagnosticos/registrador_diagnostico.dart';

import 'package:app/src/essencial/api/dio_cliente.dart';
import 'package:app/src/essencial/provedores/usuario/usuario_provedor.dart';
import 'package:app/src/essencial/provedores/usuario/usuario_modelo.dart';
import 'package:app/src/essencial/servicos/modelos/modelo_config_bigchef.dart';
import 'package:app/src/essencial/sincronizacao/banco_local.dart';
import 'package:app/src/essencial/sincronizacao/cache_consultas.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

class ServicoConfigBigchef {
  final DioCliente dio;
  final UsuarioProvedor usuarioProvedor;
  ServicoConfigBigchef(this.dio, this.usuarioProvedor);

  static const caminhoAPI = 'config_bigchef';
  static final Map<String, ModeloConfigBigchef> _cachePorDestino = {};
  // O Modular cria serviços distintos para o carrinho, cardápio e detalhes.
  // Compartilha só a leitura em curso, nunca uma resposta já concluída.
  static final _consultas = <(DioCliente, UsuarioProvedor, UsuarioModelo, String, bool), Future<ModeloConfigBigchef?>>{};
  static const _prazoConexao = Duration(seconds: 3);
  static const _prazoResposta = Duration(seconds: 8);

  /// Le somente a copia local, inclusive antes de o sincronizador iniciar.
  Future<ModeloConfigBigchef?> listarSalva() async {
    final conta = usuarioProvedor.usuario;
    final empresa = conta?.empresa;
    if (conta == null || empresa == null || empresa.isEmpty) return null;
    final servidor = await dio.obterServidor();
    final config = await _lerSalva(servidor, empresa, conta.id ?? '');
    return _aplicar(config, conta, servidor);
  }

  Future<ModeloConfigBigchef?> listar({bool forcarAtualizacao = false}) async {
    final conta = usuarioProvedor.usuario;
    final idEmpresa = conta?.empresa;
    if (conta == null || idEmpresa == null || idEmpresa.isEmpty) return null;
    final servidor = await dio.obterServidor();
    if (!identical(usuarioProvedor.usuario, conta)) return null;
    final chave = (dio, usuarioProvedor, conta, servidor, forcarAtualizacao);
    return _consultas.putIfAbsent(
      chave,
      () => _listar(conta, servidor, idEmpresa, forcarAtualizacao)
          .whenComplete(() {
        _consultas.remove(chave);
      }),
    );
  }

  Future<ModeloConfigBigchef?> _listar(UsuarioModelo conta, String servidor,
      String idEmpresa, bool forcarAtualizacao) async {
    final chaveCache = BancoLocal.escopo(servidor, idEmpresa, conta.id ?? '');

    try {
      final response = await _consultarPrincipal(servidor, idEmpresa,
          forcarAtualizacao: forcarAtualizacao);
      final jsonData = response.data;
      if (jsonData is! Map ||
          !CacheConsultas.configuracaoBigchefValida(jsonData)) {
        final configCache =
            await _lerSalva(servidor, idEmpresa, conta.id ?? '');
        return await _aplicar(configCache, conta, servidor);
      }

      final dados = Map<String, dynamic>.from(jsonData);
      if (_precisaCompletarComDesktop(dados)) {
        final dadosDesktop = await _listarConfiguracaoDesktop(
          response.requestOptions.baseUrl,
          idEmpresa,
        );
        if (dadosDesktop != null) {
          _completarTipoImpressaoAcompanhamento(dados,
              ModeloConfigBigchef.lerTipoImpressaoAcompanhamento(dadosDesktop));
          for (final entrada in dadosDesktop.entries) {
            dados.putIfAbsent(entrada.key, () => entrada.value);
          }
        }
      }
      if (ModeloConfigBigchef.lerTipoImpressaoAcompanhamento(dados) == null) {
        final anterior = await _lerSalva(servidor, idEmpresa, conta.id ?? '');
        _completarTipoImpressaoAcompanhamento(
            dados, anterior?.tipoImpressaoAcompanhamento);
      }

      final config = ModeloConfigBigchef.fromMap(dados);
      _cachePorDestino[chaveCache] = config;
      // A consulta forcada tambem precisa sobreviver ao encerramento do app.
      try {
        if (response.extra['cacheLocal'] != true) {
          await (dio.cache?.banco ?? BancoLocal.instancia)?.guardarConsulta(
              chaveCache, CacheConsultas.chave(response.requestOptions), dados);
        }
      } catch (erro, stack) {
        log('Falha ao salvar configuracao local',
            error: erro, stackTrace: stack);
      }
      return await _aplicar(config, conta, servidor);
    } on DioException catch (e) {
      if (e.response == null) {
        if (kDebugMode) {
          log('ERRO API', error: e.error);
        }
      }

      final configCache = await _lerSalva(servidor, idEmpresa, conta.id ?? '');
      return _aplicar(configCache, conta, servidor);
    }
  }

  Future<Response<dynamic>> _consultar(String servidor, String empresa,
          {required bool forcarAtualizacao}) =>
      dio.cliente.get('$caminhoAPI/listar.php',
          queryParameters: {
            'empresa': empresa,
            if (forcarAtualizacao)
              '_atualizacao': DateTime.now().microsecondsSinceEpoch,
          },
          options: Options(
            connectTimeout: _prazoConexao,
            receiveTimeout: _prazoResposta,
            extra: {
              'semCache': forcarAtualizacao,
              'servidorFixo': servidor,
            },
          ));

  Future<Response<dynamic>> _consultarPrincipal(String servidor, String empresa,
      {required bool forcarAtualizacao}) async {
    try {
      final resposta = await _consultar(servidor, empresa,
          forcarAtualizacao: forcarAtualizacao);
      final dados = resposta.data;
      if (dados is! Map || dados.isEmpty) {
        return await _consultarConfiguracaoAnterior(servidor, empresa) ??
            resposta;
      }
      return resposta;
    } on DioException catch (erro) {
      final status = erro.response?.statusCode ?? 0;
      if (status == 404 ||
          status >= 500 ||
          (status == 0 && erro.error is FormatException)) {
        final resposta =
            await _consultarConfiguracaoAnterior(servidor, empresa);
        if (resposta != null) return resposta;
      }
      rethrow;
    }
  }

  Future<Response<dynamic>?> _consultarConfiguracaoAnterior(
      String servidor, String empresa) async {
    final uri = Uri.tryParse(servidor);
    const caminhoApi47 = '/api_restaurantes_venda/api47/';
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host != 'bigchef.com.br' ||
        !uri.path.endsWith(caminhoApi47)) {
      return null;
    }

    // A leitura usa a mesma empresa na hospedagem. As operacoes seguem pela API47.
    final anterior = uri.replace(
        path: uri.path
            .replaceFirst(caminhoApi47, '/api_restaurantes_venda/api46/'));
    try {
      final resposta = await _consultar(anterior.toString(), empresa,
          forcarAtualizacao: true);
      return CacheConsultas.configuracaoBigchefValida(resposta.data)
          ? resposta
          : null;
    } on DioException {
      return null;
    }
  }

  Future<ModeloConfigBigchef?> _lerSalva(
      String servidor, String empresa, String usuario) async {
    final escopo = BancoLocal.escopo(servidor, empresa, usuario);
    final memoria = _cachePorDestino[escopo];
    try {
      final requisicao = RequestOptions(
        path: '$caminhoAPI/listar.php',
        baseUrl: servidor,
        queryParameters: {'empresa': empresa},
      );
      final registro = await (dio.cache?.banco ?? BancoLocal.instancia)
          ?.consulta(escopo, CacheConsultas.chave(requisicao));
      if (registro == null) return memoria;
      final dados = jsonDecode(registro['valor'] as String);
      if (dados is! Map || !CacheConsultas.configuracaoBigchefValida(dados)) {
        return memoria;
      }
      final configuracao = Map<String, dynamic>.from(dados);
      _completarTipoImpressaoAcompanhamento(
          configuracao, memoria?.tipoImpressaoAcompanhamento);
      return ModeloConfigBigchef.fromMap(configuracao);
    } catch (erro, stack) {
      log('Falha ao ler configuracao local', error: erro, stackTrace: stack);
      return memoria;
    }
  }

  void _completarTipoImpressaoAcompanhamento(
      Map<String, dynamic> dados, String? modo) {
    if (modo != null &&
        ModeloConfigBigchef.lerTipoImpressaoAcompanhamento(dados) == null) {
      dados[ModeloConfigBigchef.chaveTipoImpressaoAcompanhamento] = modo;
    }
  }

  Future<ModeloConfigBigchef?> _aplicar(
      ModeloConfigBigchef? config, UsuarioModelo conta, String servidor) async {
    if (config == null ||
        await dio.obterServidor() != servidor ||
        !identical(usuarioProvedor.usuario, conta)) {
      return null;
    }
    usuarioProvedor.setConfigBigChef(config);
    return config;
  }

  bool _possuiValorEmbalagemSeparada(Map<String, dynamic> dados) =>
      dados.containsKey('valorembalagemseparada') ||
      dados.containsKey('valor_embalagem_separada');

  bool _possuiConfiguracaoRecorrentes(Map<String, dynamic> dados) =>
      dados.containsKey('clientecompedidosdecorrentes') ||
      dados.containsKey('cliente_com_pedidos_decorrentes');

  bool _possuiFiltroProdutosPersonalizados(Map<String, dynamic> dados) =>
      dados.containsKey('mostrarapenasprodutosativovenda') ||
      dados.containsKey('mostrar_apenas_produtos_ativo_venda');

  bool _possuiCodigoSaboresPizza(Map<String, dynamic> dados) =>
      dados.containsKey('imprimircodigoprodutopreparo') ||
      dados.containsKey('imprimir_codigo_produto_preparo');

  bool _precisaCompletarComDesktop(Map<String, dynamic> dados) =>
      !(dados.containsKey('aumentarfontenumeropedidoentregador') ||
          dados.containsKey('aumentar_fonte_numero_pedido_entregador')) ||
      !(dados.containsKey('aumentarfontetotaisentregador') ||
          dados.containsKey('aumentar_fonte_totais_entregador')) ||
      !(dados.containsKey('aumentarfontepagamentoentregador') ||
          dados.containsKey('aumentar_fonte_pagamento_entregador')) ||
      !_possuiValorEmbalagemSeparada(dados) ||
      !_possuiConfiguracaoRecorrentes(dados) ||
      !_possuiFiltroProdutosPersonalizados(dados) ||
      !_possuiCodigoSaboresPizza(dados) ||
      ModeloConfigBigchef.lerTipoImpressaoAcompanhamento(dados) == null;

  String? _baseDesktop(String baseGarcom) {
    if (baseGarcom.isEmpty) return null;
    final normalizada = baseGarcom.endsWith('/') ? baseGarcom : '$baseGarcom/';
    final desktop = normalizada.replaceFirst(
      RegExp(r'/api_restaurantes_venda/api\d+/'),
      '/api_desktop/1.0.01/',
    );
    return desktop == normalizada ? null : desktop;
  }

  Future<Map<String, dynamic>?> _listarConfiguracaoDesktop(
    String baseGarcom,
    String empresa,
  ) async {
    final baseDesktop = _baseDesktop(baseGarcom);
    if (baseDesktop == null) return null;

    try {
      final response =
          await _consultar(baseDesktop, empresa, forcarAtualizacao: true);
      final dados = response.data;
      if (dados is! Map || !CacheConsultas.configuracaoBigchefValida(dados)) {
        return null;
      }
      return Map<String, dynamic>.from(dados);
    } on DioException {
      return null;
    }
  }
}
