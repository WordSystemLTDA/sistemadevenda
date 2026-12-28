import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'package:app/src/essencial/utils/normalizar_busca.dart';
import 'dart:io';

import 'package:dio/dio.dart';

import 'banco_local.dart';
import 'pedidos_compartilhados.dart';

class CacheConsultas extends Interceptor {
  final Dio cliente;
  final BancoLocal banco;
  String escopo = '';
  String servidor = '';
  String empresa = '';
  bool servidorDisponivel = true;
  DateTime? _ultimaFalha;
  final Set<String> _atualizando = {};
  int _geracaoAtendimento = 0;
  int get geracaoAtendimento => _geracaoAtendimento;
  int _geracaoProdutos = 0;
  int get geracaoProdutos => _geracaoProdutos;
  int _produtosInvalidadosEm = 0;
  final _leiturasProdutos =
      <(String, int, String), Future<Response<dynamic>>>{};
  void Function()? aoAtualizar;
  void Function()? aoConectar;

  CacheConsultas(this.cliente, this.banco);
  late final pedidosRede = PedidosCompartilhados(banco);

  Future<Object?> _projetarRede(RequestOptions opcoes, Object? dados) {
    if (opcoes.baseUrl != servidor ||
        escopo.isEmpty ||
        opcoes.extra['preparacaoOffline'] == true ||
        !{
          'mesas/listar.php',
          'comandas/listar.php',
          'balcao/listar.php',
          'delivery/listar_opcoes.php',
          'cardapio/listar_por_id.php',
          'delivery/listar_opcoes_por_id.php',
          'balcao/listar_por_id.php'
        }.contains(caminho(opcoes))) {
      return Future.value(dados);
    }
    final empresaConsulta = opcoes.uri.queryParameters['empresa'] ??
        opcoes.uri.queryParameters['id_empresa'];
    if (empresaConsulta != null && empresaConsulta != empresa) {
      return Future.value(dados);
    }
    return pedidosRede.projetar(opcoes, dados);
  }

  static bool _temIdRede(Object? valor) {
    if (valor is Map) return valor.values.any(_temIdRede);
    if (valor is List) return valor.any(_temIdRede);
    if (valor is String) {
      if (PedidosCompartilhados.local(valor)) return true;
      if (valor.startsWith('{') || valor.startsWith('[')) {
        try {
          return _temIdRede(jsonDecode(valor));
        } on FormatException {
          return false;
        }
      }
    }
    return false;
  }

  static const _rotaClientes = 'comandas/listar_clientes.php';

  static bool _atendimento(String rota) =>
      rota != _rotaClientes &&
      (rota.startsWith('mesas/') ||
          rota.startsWith('comandas/') ||
          rota.startsWith('cardapio/') ||
          rota.startsWith('itens_recorrentes/'));

  Future<void> invalidarAtendimentos() async {
    _geracaoAtendimento++;
    final linhas = await banco.db.query('consultas',
        columns: ['chave'], where: 'escopo = ?', whereArgs: [escopo]);
    await banco.db.transaction((tx) async {
      for (final linha in linhas) {
        final chaveConsulta = linha['chave'] as String;
        if (_atendimento((jsonDecode(chaveConsulta) as List).first as String)) {
          await tx.delete('consultas',
              where: 'escopo = ? AND chave = ?',
              whereArgs: [escopo, chaveConsulta]);
        }
      }
    });
  }

  void confirmarConexao() {
    final retomou = !servidorDisponivel;
    servidorDisponivel = true;
    _ultimaFalha = null;
    if (retomou) aoConectar?.call();
  }

  static bool falhaDeConexao(DioException erro) {
    final status = erro.response?.statusCode;
    final causa = erro.error;
    return erro.type == DioExceptionType.connectionError ||
        erro.type == DioExceptionType.connectionTimeout ||
        erro.type == DioExceptionType.receiveTimeout ||
        erro.type == DioExceptionType.sendTimeout ||
        causa is SocketException ||
        (erro.type == DioExceptionType.unknown &&
            erro.response == null &&
            erro.requestOptions.method == 'GET' &&
            causa is HttpException &&
            causa.message.trim().toLowerCase() == 'bad file descriptor') ||
        const {408, 502, 503, 504, 521, 522, 523, 524}.contains(status);
  }

  static String caminho(RequestOptions opcoes) =>
      Uri.parse(opcoes.path).path.replaceFirst(RegExp(r'^/+'), '');

  static bool configuracaoBigchefValida(Object? dados) =>
      dados is Map &&
      dados.isNotEmpty &&
      dados['sucesso'] != false &&
      dados['erro'] == null;

  static String chave(RequestOptions opcoes) => jsonEncode([
        caminho(opcoes),
        SplayTreeMap<String, String>.from(opcoes.uri.queryParameters)
          ..remove('_consulta_atual')
          ..remove('_atualizacao'),
      ]);

  void invalidarProdutos() {
    _geracaoProdutos++;
    _produtosInvalidadosEm = DateTime.now().millisecondsSinceEpoch;
  }

  static bool _produtosUtilizaveis(RequestOptions opcoes, dynamic dados) {
    bool utilizavel(dynamic item) =>
        item is Map &&
        item['ativo'] == 'Sim' &&
        item['descontoProduto'] == null &&
        item['id'] != null &&
        item['valorVenda'] != null;
    if (caminho(opcoes) == 'produtos/listar_por_id.php') {
      return utilizavel(dados) &&
          '${dados['id']}' == '${opcoes.queryParameters['id']}';
    }
    return dados is List && dados.isNotEmpty && dados.every(utilizavel);
  }

  // Em uma conexão lenta, liberar apenas leituras recentes do cardápio.
  // O GET continua alimentando o SQLite mesmo após devolver os dados locais.
  Future<Response<dynamic>> consultarProduto(RequestOptions opcoes) {
    Future<Response<dynamic>> enviar() => cliente.get(opcoes.path,
        queryParameters: opcoes.queryParameters,
        options:
            Options(extra: {...opcoes.extra, 'servidorFixo': opcoes.baseUrl}));

    if (!_permitido(opcoes) ||
        !servidorDisponivel ||
        opcoes.extra['cachePrimeiro'] == true ||
        opcoes.queryParameters['modelo_recorrente'] == 'Sim' ||
        !const {
          'produtos/listar.php',
          'produtos/listar_por_id.php',
          'produtos/listar_por_categoria.php',
        }.contains(caminho(opcoes))) {
      return enviar();
    }

    final alvo = escopo;
    final geracao = _geracaoProdutos;
    final chaveProduto = chave(opcoes);
    final identificador = (alvo, geracao, chaveProduto);
    final pendente = _leiturasProdutos[identificador];
    if (pendente != null) return pendente;

    final resultado = Completer<Response<dynamic>>();
    _leiturasProdutos[identificador] = resultado.future;
    bool mesmoEscopo() => escopo == alvo && servidor == opcoes.baseUrl;
    final espera = Timer(const Duration(milliseconds: 350), () async {
      try {
        final consulta = await banco.consulta(alvo, chaveProduto);
        if (consulta == null ||
            resultado.isCompleted ||
            !mesmoEscopo() ||
            geracao != _geracaoProdutos) {
          return;
        }
        final atualizada = consulta['atualizado'] as int;
        final idade = DateTime.now().millisecondsSinceEpoch - atualizada;
        if (atualizada <= _produtosInvalidadosEm ||
            idade < 0 ||
            idade > const Duration(minutes: 2).inMilliseconds) {
          return;
        }
        final dados = jsonDecode(consulta['valor'] as String);
        if (!_produtosUtilizaveis(opcoes, dados)) return;
        resultado.complete(Response(
            requestOptions: opcoes,
            statusCode: 200,
            data: dados,
            extra: {'cacheLocal': true, 'atualizandoEmSegundoPlano': true}));
      } catch (_) {
        // Sem um retrato utilizavel, manter a consulta original.
      }
    });
    unawaited(enviar().then<void>((resposta) {
      if (resultado.isCompleted) return;
      if (!mesmoEscopo()) {
        resultado.completeError(DioException(
            requestOptions: opcoes, type: DioExceptionType.cancel));
        return;
      }
      resultado.complete(resposta);
    }, onError: (Object erro, StackTrace pilha) {
      if (!resultado.isCompleted) resultado.completeError(erro, pilha);
    }).whenComplete(() {
      espera.cancel();
      _leiturasProdutos.remove(identificador);
    }));
    return resultado.future;
  }

  // Iniciar o HTTP antes de qualquer leitura em disco quando houver rede.
  static bool _exigeConsultaAtual(String rota) =>
      _atendimento(rota) ||
      rota == _rotaClientes ||
      rota.startsWith('balcao/') ||
      rota.startsWith('delivery/') ||
      rota.startsWith('recorrentes/') ||
      rota.startsWith('enderecos_clientes/') ||
      rota.startsWith('permissoes_bigchef/') ||
      rota.startsWith('produtos/') ||
      rota.startsWith('categorias/') ||
      rota.startsWith('tela_nfe_saida/');

  bool _permitido(RequestOptions opcoes) {
    if (escopo.isEmpty ||
        (opcoes.method != 'GET' && caminho(opcoes) != 'balcao/listar.php') ||
        opcoes.extra['semCache'] == true ||
        opcoes.baseUrl != servidor) {
      return false;
    }
    final parametros = opcoes.uri.queryParameters;
    final empresaConsulta = parametros['empresa'] ?? parametros['id_empresa'];
    if (empresaConsulta != null && empresaConsulta != empresa) {
      return false;
    }
    final rota = caminho(opcoes);
    if ([
      'tela_nfe_saida/listar_banco_pix.php',
      'tela_nfe_saida/listar_datas_vendas.php',
      'tela_nfe_saida/listar_bancos.php',
      'balcao/listar.php',
      'delivery/listar_opcoes.php',
      'permissoes_bigchef/listar_permissoes_bigchef.php',
      'enderecos_clientes/listar_por_cliente.php',
      'recorrentes/listar.php',
    ].contains(rota)) {
      return true;
    }
    if (rota == 'cardapio/listar_por_id.php') {
      return ['Mesa', 'Comanda'].contains(parametros['tipo']) &&
          parametros['imprimir'] != 'true';
    }
    return RegExp(r'^(produtos|categorias|mesas|comandas|cardapio|'
            r'itens_recorrentes|config|config_bigchef)/listar[^/]*\.php$')
        .hasMatch(rota);
  }

  Future<Map<String, List<dynamic>>> lerPrimeirasPaginasDoCardapio(
      Map<String, RequestOptions> consultas) async {
    final alvo = escopo;
    Future<Map<String, dynamic>?>? leituraCatalogo;
    final paginas = await Future.wait(consultas.entries
        .where((entrada) => _permitido(entrada.value))
        .map((entrada) async {
      final opcoes = entrada.value;
      final consulta = await banco.consulta(alvo, chave(opcoes));
      final lista = consulta == null
          ? _paginaDoCatalogo(
              await (leituraCatalogo ??= _lerCatalogo(alvo)), opcoes)
          : jsonDecode(consulta['valor'] as String);
      return (entrada.key, lista);
    }));
    if (alvo != escopo) return {};
    return {
      for (final (categoria, lista) in paginas)
        if (lista is List && lista.isNotEmpty) categoria: lista,
    };
  }

  Future<Map<String, dynamic>?> _lerCatalogo(String alvo) async {
    final salvo = await banco.ler('catalogo:$alvo');
    return salvo == null ? null : jsonDecode(salvo) as Map<String, dynamic>;
  }

  List<Map<String, dynamic>>? _paginaDoCatalogo(
      Map<String, dynamic>? catalogo, RequestOptions opcoes) {
    if (catalogo == null) return null;
    final pagina =
        int.tryParse(opcoes.uri.queryParameters['pagina'] ?? '') ?? 1;
    return _produtosDoCatalogo(catalogo, opcoes.uri.queryParameters)
        .skip((pagina - 1).clamp(0, 1000000) * 15)
        .take(15)
        .toList();
  }

  Iterable<Map<String, dynamic>> _produtosDoCatalogo(
      Map<String, dynamic> catalogo, Map<String, String> parametros) {
    final categoria = parametros['categoria'] ?? '0';
    final idsPromocao =
        ((catalogo['categoriasEspeciais'] as Map?)?[categoria] as List?)
            ?.map((id) => id.toString())
            .toSet();
    final somentePersonalizados =
        parametros['mostrar_apenas_produtos_ativo_venda'] == 'Sim';
    return (catalogo['produtos'] as List).cast<Map<String, dynamic>>().where(
      (produto) {
        if (somentePersonalizados &&
            (produto['ativarProdutoPersonalizadoNoCardapio'] ??
                        produto['ativar_produto_personalizado_no_cardapio'])
                    ?.toString()
                    .trim()
                    .toLowerCase() !=
                'sim') {
          return false;
        }
        if (categoria == '0' || categoria.isEmpty) return true;
        return idsPromocao?.contains(produto['id'].toString()) ??
            produto['categoria'].toString() == categoria;
      },
    );
  }

  @override
  void onRequest(
      RequestOptions options, RequestInterceptorHandler handler) async {
    if (_temIdRede(options.uri.queryParameters) || _temIdRede(options.data)) {
      if (options.method == 'GET' &&
          options.uri.queryParameters['imprimir'] != 'true') {
        final dados = await _projetarRede(options, null);
        if (dados != null) {
          return handler.resolve(Response(
              requestOptions: options,
              statusCode: 200,
              data: dados,
              extra: {'cacheLocal': true}));
        }
      }
      return handler.reject(DioException(
          requestOptions: options,
          error: StateError(
              'Pedido recebido pelo Wi-Fi. Aguarde a confirmacao no servidor antes de alterar ou receber.')));
    }
    if (!_permitido(options)) return handler.next(options);
    final alvo = escopo;
    options.extra['escopoCache'] = alvo;
    options.extra['geracaoAtendimento'] = _geracaoAtendimento;
    if (caminho(options).startsWith('produtos/')) {
      options.extra['geracaoProdutos'] = _geracaoProdutos;
    }
    if (options.extra['cachePrimeiro'] == true) {
      try {
        final consulta = await banco.consulta(alvo, chave(options));
        final dados = consulta == null
            ? await _derivar(options, alvo)
            : jsonDecode(consulta['valor'] as String);
        // Uma pagina vazia salva antes de uma alteracao nao deve piscar na
        // troca de aba enquanto a consulta atual ainda esta pendente.
        if (dados != null &&
            !(dados is List &&
                dados.isEmpty &&
                caminho(options) == 'produtos/listar_por_categoria.php')) {
          _atualizar(options, alvo, anterior: consulta?['valor'] as String?);
          return handler.resolve(Response(
              requestOptions: options,
              statusCode: 200,
              data: await _projetarRede(options, dados),
              extra: {'cacheLocal': true, 'atualizandoEmSegundoPlano': true}));
        }
      } catch (_) {
        // Sem retrato local, a consulta online abaixo continua normalmente.
      }
    }
    final falhouRecentemente = _ultimaFalha != null &&
        DateTime.now().difference(_ultimaFalha!) < const Duration(seconds: 5);
    final usarOffline = !servidorDisponivel || falhouRecentemente;
    options.connectTimeout = const Duration(seconds: 3);
    options.receiveTimeout = const Duration(seconds: 8);
    // Online o retrato nao sera usado: nao ler SQLite nem decodificar todo o
    // catalogo antes de iniciar o HTTP. A falha continua usando onError abaixo.
    if (!usarOffline && _exigeConsultaAtual(caminho(options))) {
      return handler.next(options);
    }
    try {
      final consulta = await banco.consulta(alvo, chave(options));
      Object? dados =
          consulta == null ? null : jsonDecode(consulta['valor'] as String);
      if (usarOffline && caminho(options) == _rotaClientes) {
        dados = await _derivar(options, alvo) ?? dados;
      }
      dados ??= await _derivar(options, alvo);
      final projetado = await _projetarRede(options, dados);
      if (projetado != null &&
          (usarOffline || !_exigeConsultaAtual(caminho(options)))) {
        final recente = consulta != null &&
            DateTime.now().millisecondsSinceEpoch -
                    (consulta['atualizado'] as int) <
                10000;
        if (usarOffline || !recente) _atualizar(options, alvo);
        return handler.resolve(Response(
            requestOptions: options,
            statusCode: 200,
            data: projetado,
            extra: {'cacheLocal': true}));
      }
      if (falhouRecentemente) {
        return handler.reject(DioException(
            requestOptions: options,
            type: DioExceptionType.connectionError,
            message: 'Estes dados ainda nao estao salvos no aparelho.'));
      }
    } catch (erro) {
      return handler.reject(DioException(requestOptions: options, error: erro));
    }
    handler.next(options);
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) async {
    final alvo = response.requestOptions.extra['escopoCache'] as String?;
    if (alvo != null &&
        alvo == escopo &&
        (response.requestOptions.extra['geracaoProdutos'] ??
                _geracaoProdutos) ==
            _geracaoProdutos &&
        (!_atendimento(caminho(response.requestOptions)) ||
            (response.requestOptions.extra['geracaoAtendimento'] ??
                    _geracaoAtendimento) ==
                _geracaoAtendimento) &&
        response.extra['cacheLocal'] != true &&
        response.statusCode == 200 &&
        (response.data is List || response.data is Map) &&
        (caminho(response.requestOptions) != 'config_bigchef/listar.php' ||
            configuracaoBigchefValida(response.data)) &&
        !(response.data is Map && response.data['sucesso'] == false)) {
      try {
        await banco.guardarConsulta(
            alvo, chave(response.requestOptions), response.data);
        if (caminho(response.requestOptions) == 'cardapio/listar_por_id.php' &&
            response.data is Map &&
            response.data['id'] != null &&
            response.data['versao_atendimento'] != null) {
          await banco.gravar('versao:$alvo:${response.data['id']}',
              response.data['versao_atendimento'].toString());
        }
        confirmarConexao();
      } catch (_) {
        // Uma consulta online ainda pode ser exibida se o cache nao couber.
      }
    }
    if (response.statusCode == 200 &&
        (response.data is Map || response.data is List)) {
      response.data =
          await _projetarRede(response.requestOptions, response.data);
    }
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) async {
    if (falhaDeConexao(err)) {
      servidorDisponivel = false;
      _ultimaFalha = DateTime.now();
      final alvo = err.requestOptions.extra['escopoCache'] as String?;
      if (alvo != null && alvo == escopo) {
        try {
          final consulta =
              await banco.consulta(alvo, chave(err.requestOptions));
          final derivadoCompleto = caminho(err.requestOptions) == _rotaClientes
              ? await _derivar(err.requestOptions, alvo)
              : null;
          final base = derivadoCompleto ??
              (consulta == null
                  ? await _derivar(err.requestOptions, alvo)
                  : jsonDecode(consulta['valor'] as String));
          final dados = await _projetarRede(err.requestOptions, base);
          if (dados != null) {
            return handler.resolve(Response(
                requestOptions: err.requestOptions,
                data: dados,
                statusCode: 200,
                extra: {'cacheLocal': true}));
          }
        } catch (_) {}
      }
    }
    handler.next(err);
  }

  void _atualizar(RequestOptions opcoes, String alvo, {String? anterior}) {
    final identificador = '$alvo:${chave(opcoes)}';
    if (!_atualizando.add(identificador)) return;
    if (_ultimaFalha != null &&
        DateTime.now().difference(_ultimaFalha!) < const Duration(seconds: 5)) {
      _atualizando.remove(identificador);
      return;
    }
    unawaited(() async {
      try {
        final resposta = await cliente.fetch(opcoes.copyWith(
          connectTimeout: const Duration(seconds: 3),
          receiveTimeout: const Duration(seconds: 8),
          extra: {
            ...opcoes.extra,
            'semCache': true,
            'servidorFixo': opcoes.baseUrl
          },
        ));
        if (alvo != escopo) return;
        if (anterior != null &&
            (caminho(opcoes).startsWith('produtos/') ||
                caminho(opcoes).startsWith('categorias/')) &&
            jsonEncode(resposta.data) == anterior) {
          return;
        }
        aoAtualizar?.call();
      } catch (_) {
        // O ultimo retrato valido continua disponivel durante a reconexao.
      } finally {
        _atualizando.remove(identificador);
      }
    }());
  }

  Future<Object?> _derivar(RequestOptions opcoes, String alvo) async {
    final rota = caminho(opcoes);
    final q = opcoes.uri.queryParameters;
    if (rota == 'produtos/listar_por_id.php' ||
        rota == 'cardapio/listar_por_id.php') {
      final detalhe = await _detalheCompativel(opcoes, alvo);
      if (detalhe != null) return detalhe;
    }
    if (rota == _rotaClientes) {
      final preparados = await _clientesPreparados(alvo);
      if (preparados != null) {
        final termo = normalizarBusca(q['pesquisa'] ?? '');
        final numeros = termo.replaceAll(RegExp(r'\D'), '');
        final encontrados = preparados
            .whereType<Map>()
            .where((cliente) =>
                [
                  'id',
                  'nome',
                  'nome_puro',
                  'razao_social',
                  'razaoSocial',
                  'celular',
                  'email'
                ].any((campo) => normalizarBusca('${cliente[campo] ?? ''}')
                    .contains(termo)) ||
                numeros.isNotEmpty &&
                    '${cliente['celular'] ?? ''}'
                        .replaceAll(RegExp(r'\D'), '')
                        .contains(numeros))
            .toList();
        if (q['paginado'] != '1') return encontrados;
        final antes = int.tryParse(q['antes_id'] ?? '');
        final pagina = encontrados
            .where((cliente) =>
                antes == null ||
                (int.tryParse('${cliente['id']}') ?? 0) < antes)
            .toList()
          ..sort((a, b) => (int.tryParse('${b['id']}') ?? 0)
              .compareTo(int.tryParse('${a['id']}') ?? 0));
        final dados = pagina.take(15).toList();
        return {
          'dados': dados,
          'tem_mais': pagina.length > 15,
          'proximo_id': pagina.length > 15 ? '${dados.last['id']}' : null
        };
      }
    }
    if (rota == 'categorias/listar.php') {
      return (await _lerCatalogo(alvo))?['categorias'];
    }
    if (rota.startsWith('produtos/')) {
      final catalogo = await _lerCatalogo(alvo);
      if (catalogo == null) return null;
      if (rota == 'produtos/listar_por_id.php') {
        // O catalogo geral nao contem modelos de itens recorrentes.
        if (q['modelo_recorrente'] == 'Sim') return null;
        final tamanho = (q['id_tamanhos_pizza'] ?? '').isEmpty
            ? '0'
            : q['id_tamanhos_pizza'];
        final detalhes = catalogo['detalhes'] as Map?;
        return detalhes?['${q['id']}:$tamanho'] ??
            (tamanho == '0' ? (detalhes?['${q['id']}:']) : null);
      }
      if (rota == 'produtos/listar_por_categoria.php') {
        return _paginaDoCatalogo(catalogo, opcoes);
      }
      if (rota == 'produtos/listar.php') {
        final pesquisa = normalizarBusca(q['pesquisa'] ?? '');
        final exato = q['codigo_exato'] == 'Sim';
        final itens = _produtosDoCatalogo(catalogo, q)
            .where((p) => exato
                ? _codigo(p['codigo'].toString()) == _codigo(pesquisa)
                : ['nome', 'codigo', 'valorVenda'].any((campo) =>
                    normalizarBusca(p[campo].toString()).contains(pesquisa)))
            .toList();
        itens.sort(
            (a, b) => a['nome'].toString().compareTo(b['nome'].toString()));
        return itens;
      }
      return null;
    }
    if (q['pesquisa']?.isNotEmpty == true) {
      final semBusca =
          opcoes.copyWith(path: rota, queryParameters: {...q, 'pesquisa': ''});
      final base = await banco.consulta(alvo, chave(semBusca));
      if (base == null) return null;
      final dados = jsonDecode(base['valor'] as String);
      final termo = q['pesquisa']!.toLowerCase();
      if (rota == _rotaClientes && dados is List) {
        final texto = termo.trim();
        final numeros = texto.replaceAll(RegExp(r'\D'), '');
        // Mesmo contrato da busca de clientes da API: nome/razao, ID e
        // celular com ou sem mascara. Nao ampliar a busca de atendimentos.
        return dados.whereType<Map>().where((cliente) {
          final correspondeTexto = [
            'id',
            'nome',
            'nome_puro',
            'razao_social',
            'celular'
          ].any((campo) =>
              (cliente[campo] ?? '').toString().toLowerCase().contains(texto));
          final celular = (cliente['celular'] ?? '')
              .toString()
              .replaceAll(RegExp(r'\D'), '');
          return correspondeTexto ||
              (numeros.isNotEmpty && celular.contains(numeros));
        }).toList();
      }
      bool corresponde(Map item) =>
          ['nome', 'codigo', 'nomeCliente', 'obs'].any((key) =>
              (item[key] ?? '').toString().toLowerCase().contains(termo));
      if (dados is List) {
        final campo = rota.startsWith('mesas/') ? 'mesas' : 'comandas';
        return dados
            .whereType<Map>()
            .map((e) => e[campo] is List
                ? {
                    ...e,
                    campo: (e[campo] as List)
                        .whereType<Map>()
                        .where(corresponde)
                        .toList()
                  }
                : e)
            .where((e) => e[campo] is List || corresponde(e))
            .toList();
      }
    }
    return null;
  }

  Future<List<dynamic>?> _clientesPreparados(String alvo) async {
    final completo = await banco.ler('clientes-completos:$alvo');
    if (completo != null) return jsonDecode(completo) as List;

    // Instalacoes que ainda nao terminaram a primeira preparacao aproveitam
    // as paginas ja salvas. Nunca misturar buscas filtradas nem outra empresa.
    final consultas = await banco.db.query('consultas',
        columns: ['chave', 'valor'],
        where: 'escopo = ? AND chave LIKE ?',
        whereArgs: [alvo, '["$_rotaClientes",%'],
        orderBy: 'atualizado DESC');
    final clientes = <String, Map>{};
    var temRetrato = false;
    for (final consulta in consultas) {
      final chaveSalva = jsonDecode(consulta['chave'] as String) as List;
      if (chaveSalva.first != _rotaClientes) continue;
      final parametros = chaveSalva[1] as Map;
      if (parametros['empresa'] != empresa ||
          '${parametros['pesquisa'] ?? ''}'.trim().isNotEmpty) {
        continue;
      }
      final resposta = jsonDecode(consulta['valor'] as String);
      final dados = resposta is List
          ? resposta
          : resposta is Map
              ? resposta['dados']
              : null;
      if (dados is! List) continue;
      temRetrato = true;
      for (final cliente in dados.whereType<Map>()) {
        final id = '${cliente['id'] ?? ''}';
        if ((int.tryParse(id) ?? 0) > 0) {
          clientes.putIfAbsent(id, () => cliente);
        }
      }
    }
    return temRetrato ? clientes.values.toList() : null;
  }

  Future<Object?> _detalheCompativel(RequestOptions opcoes, String alvo) async {
    final rota = caminho(opcoes);
    final parametros = opcoes.uri.queryParameters;
    final id = parametros['id'];
    if (id == null || id.isEmpty || id == '0') return null;

    Map<String, String> normalizar(Map<String, String> origem) {
      final copia = SplayTreeMap<String, String>.from(origem)
        ..remove('_consulta_atual')
        ..remove('_atualizacao');
      if (rota == 'produtos/listar_por_id.php') {
        if ((copia['id_tamanhos_pizza'] ?? '').isEmpty) {
          copia['id_tamanhos_pizza'] = '0';
        }
      } else {
        // Com ID definitivo, o QR foi apenas o caminho para abrir a conta.
        // Sem ID nao se pode reaproveitar o atendimento de outro QR.
        copia.remove('codigoQrcode');
      }
      return copia;
    }

    final esperado = normalizar(parametros);
    final linhas = await banco.db.query('consultas',
        columns: ['chave', 'valor'],
        where: 'escopo = ? AND chave LIKE ?',
        whereArgs: [alvo, '["$rota",%'],
        orderBy: 'atualizado DESC');
    for (final linha in linhas) {
      try {
        final chaveSalva = jsonDecode(linha['chave'] as String) as List;
        final salvo =
            normalizar(Map<String, String>.from(chaveSalva[1] as Map));
        // A consulta completa pode atender ao resumo, nunca o inverso.
        if (rota == 'cardapio/listar_por_id.php' &&
            esperado['mostrar_itens'] == 'Não' &&
            salvo['mostrar_itens'] == 'Sim') {
          salvo['mostrar_itens'] = 'Não';
        }
        if (jsonEncode(salvo) != jsonEncode(esperado)) continue;
        final dados = jsonDecode(linha['valor'] as String);
        if (dados is Map && '${dados['id']}' == id) return dados;
      } on FormatException {
        continue;
      }
    }
    return null;
  }

  static String _codigo(String valor) {
    final codigo = valor.trim().toLowerCase();
    if (!RegExp(r'^\d+$').hasMatch(codigo)) return codigo;
    final numero = codigo.replaceFirst(RegExp(r'^0+'), '');
    return numero.isEmpty ? '0' : numero;
  }
}
