import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:app/src/essencial/api/dio_cliente.dart';
import 'package:app/src/essencial/provedores/usuario/usuario_modelo.dart';
import 'package:app/src/essencial/provedores/usuario/usuario_provedor.dart';
import 'package:app/src/essencial/sincronizacao/banco_local.dart';
import 'package:app/src/essencial/sincronizacao/cache_consultas.dart';
import 'package:app/src/modulos/produto/servicos/servico_produto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _CatalogoAdapter implements HttpClientAdapter {
  dynamic resposta;
  bool offline = false;
  Completer<void>? liberar;
  int status = 200;
  int consultas = 0;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    consultas++;
    await liberar?.future;
    if (offline) {
      throw DioException(
          requestOptions: options, type: DioExceptionType.connectionError);
    }
    return ResponseBody.fromString(jsonEncode(resposta), status, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType]
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  const servidor = 'http://cozinha/api1/';
  late BancoLocal banco;
  late DioCliente api;
  late UsuarioProvedor usuario;
  late ServicoProduto produtos;
  late _CatalogoAdapter adapter;
  late Map<String, dynamic> almoco;

  setUp(() async {
    banco = await BancoLocal.abrir(
        factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    BancoLocal.instancia = banco;
    api = DioCliente(servidor: servidor);
    api.cache!
      ..servidor = servidor
      ..empresa = '32'
      ..escopo = 'teste-cardapio';
    adapter = _CatalogoAdapter();
    api.cliente.httpClientAdapter = adapter;
    usuario = UsuarioProvedor()
      ..setUsuario(UsuarioModelo(id: '1', empresa: '32'));
    produtos = ServicoProduto(api, usuario);
    almoco = jsonDecode(
            File('test/fixtures/almoco_livre_cardapio.json').readAsStringSync())
        as Map<String, dynamic>;
  });

  tearDown(() async {
    if (adapter.liberar?.isCompleted == false) adapter.liberar!.complete();
    api.cliente.close(force: true);
    usuario.dispose();
    BancoLocal.instancia = null;
    await banco.db.close();
  });

  Future<void> guardar(
          String rota, Map<String, dynamic> parametros, dynamic valor) =>
      banco.guardarConsulta(
          'teste-cardapio',
          CacheConsultas.chave(RequestOptions(
            path: rota,
            baseUrl: servidor,
            queryParameters: parametros,
          )),
          valor);

  Map<String, dynamic> getDetalhe() => {
        'id': '436',
        'empresa': '32',
        'id_usuario': '1',
        'id_tamanhos_pizza': '0',
      };

  test(
      'primeiro acesso substitui catalogo antigo sem vinculo por resposta nova',
      () async {
    final antigo = Map<String, dynamic>.from(almoco)
      ..remove('idCategoriaCardapio')
      ..remove('id_categoria_cardapio')
      ..['opcoesPacotes'] = [];
    await guardar('produtos/listar_por_categoria.php', {
      'categoria': '62',
      'empresa': '32',
      'id_usuario': '1',
      'pagina': '1',
    }, [
      antigo
    ]);
    adapter.resposta = [almoco];
    final lista = await produtos.listarPorCategoria('62', 1);
    expect(adapter.consultas, 1);
    expect(lista.single.idCategoriaCardapio, '3');
    expect(lista.single.opcoesPacotes!.first.dados, hasLength(3));
    await produtos.listarPorCategoria('62', 1);
    expect(adapter.consultas, 2);
  });

  test(
      'detalhe atualiza ingredientes mesmo com cache recente e preserva offline',
      () async {
    final antigo = Map<String, dynamic>.from(almoco)..['opcoesPacotes'] = [];
    await guardar('produtos/listar_por_id.php', getDetalhe(), antigo);
    adapter.resposta = almoco;
    final online = await produtos.listarPorId('436', '0');
    expect(adapter.consultas, 1);
    expect(online!.opcoesPacotes!.first.dados, hasLength(3));
    adapter.offline = true;
    final offline = await produtos.listarPorId('436', '0');
    expect(offline!.idCategoriaCardapio, '3');
    expect(offline.opcoesPacotes!.first.dados!.map((i) => i.nome),
        ['Arroz', 'Carne de Panela', 'Feijão']);
    await produtos.listarPorId('436', '0');
    expect(adapter.consultas, 2);
  });

  test('produto comum tambem consulta o preco atual com cache recente',
      () async {
    final comum = Map<String, dynamic>.from(almoco)
      ..['idCategoriaCardapio'] = '0'
      ..['id_categoria_cardapio'] = '0'
      ..['opcoesPacotes'] = [];
    await guardar('produtos/listar_por_id.php', getDetalhe(), comum);
    adapter.resposta = {...comum, 'valorVenda': '23.00'};
    final produto = await produtos.listarPorId('436', '0');
    expect(produto!.opcoesPacotes, isEmpty);
    expect(produto.valorVenda, '23.00');
    expect(adapter.consultas, 1);
  });

  test('33 leituras iguais usam um GET e liberam o produto antes da resposta',
      () async {
    await guardar('produtos/listar_por_id.php', getDetalhe(), almoco);
    adapter.resposta = {...almoco, 'valorVenda': '47.00'};
    final liberar = adapter.liberar = Completer<void>();
    final atualizado = Completer<void>();
    api.cliente.interceptors
        .add(InterceptorsWrapper(onResponse: (res, handler) {
      if (!atualizado.isCompleted) atualizado.complete();
      handler.next(res);
    }));
    final lista = await Future.wait(
      List.generate(33, (_) => produtos.listarPorId('436', '0')),
    ).timeout(const Duration(seconds: 3));
    expect(adapter.consultas, 1);
    expect(lista.map((p) => p?.valorVenda), everyElement('45.00'));
    expect(lista.first!.opcoesPacotes!.first.dados, hasLength(3));
    expect(api.cache!.servidorDisponivel, isTrue);
    liberar.complete();
    await atualizado.future.timeout(const Duration(seconds: 3));
    final salva = await banco.consulta(
        api.cache!.escopo,
        CacheConsultas.chave(RequestOptions(
            path: 'produtos/listar_por_id.php',
            queryParameters: getDetalhe())));
    expect(jsonDecode(salva!['valor'] as String)['valorVenda'], '47.00');
  });

  test('lentidao nao libera dados expirados, invalidados ou de outra sessao',
      () async {
    final parametros = getDetalhe();
    const rota = 'produtos/listar_por_id.php';
    for (final caso in ['expirado', 'evento', 'outra loja', 'promocao']) {
      await guardar(rota, parametros, {
        ...almoco,
        if (caso == 'promocao') 'descontoProduto': {'ativo': 'Sim'},
      });
      if (caso == 'expirado') {
        await banco.db.update('consultas', {'atualizado': 1});
      }
      if (caso == 'evento') api.cache!.invalidarProdutos();
      if (caso == 'outra loja') api.cache!.escopo = 'outra';
      adapter.resposta = {...almoco, 'valorVenda': '50.00'};
      final liberar = adapter.liberar = Completer<void>();
      final busca = produtos.listarPorId('436', '0');
      await Future<void>.delayed(const Duration(milliseconds: 550));
      liberar.complete();
      expect((await busca)!.valorVenda, '50.00', reason: caso);
      api.cache!.escopo = 'teste-cardapio';
    }
  });

  test(
      'recusa do servidor prevalece sobre produto salvo e permite nova leitura',
      () async {
    await guardar('produtos/listar_por_id.php', getDetalhe(), almoco);
    adapter.status = 403;
    await expectLater(
        produtos.listarPorId('436', '0'), throwsA(isA<DioException>()));
    adapter.status = 200;
    adapter.resposta = {...almoco, 'valorVenda': '52.00'};
    expect((await produtos.listarPorId('436', '0'))!.valorVenda, '52.00');
    expect(adapter.consultas, 2);
  });

  test('produto novo aparece na proxima leitura sem esperar expirar cache',
      () async {
    adapter.resposta = [almoco];
    expect(await produtos.listarPorCategoria('62', 1), hasLength(1));
    adapter.resposta = [
      almoco,
      {...almoco, 'id': '999', 'nome': 'Produto novo'}
    ];
    expect(await produtos.listarPorCategoria('62', 1), hasLength(2));
    expect(adapter.consultas, 2);
  });

  test('prepara abas pelo SQLite e pelo catalogo sem consultar o servidor',
      () async {
    await guardar('produtos/listar_por_categoria.php', {
      'categoria': '62',
      'empresa': '32',
      'id_usuario': '1',
      'pagina': '1',
    }, [
      almoco,
    ]);
    await banco.gravar(
        'catalogo:teste-cardapio',
        jsonEncode({
          'produtos': [
            {...almoco, 'id': 999, 'categoria': 63},
            {...almoco, 'id': '1000', 'categoria': '63'},
          ],
          'categoriasEspeciais': {
            '64': ['999']
          },
        }));
    adapter.offline = true;

    final paginas =
        await produtos.lerPrimeirasPaginasEmCache(['62', '63', '64', '65']);
    expect(paginas['62']!.single.id, '436');
    expect(paginas['63']!.map((p) => p.id), ['999', '1000']);
    expect(paginas['64']!.single.id, '999');
    expect(paginas, isNot(contains('65')));
    expect(adapter.consultas, 0);

    api.cache!.servidorDisponivel = false;
    final offline = await produtos.listarPorCategoria('64', 1);
    expect(offline.single.id, '999');
  });

  for (final mudou in [false, true]) {
    test('revalidação só avisa as telas se o catálogo mudou (mudou=$mudou)',
        () async {
      await guardar('produtos/listar_por_categoria.php', {
        'categoria': '62',
        'empresa': '32',
        'id_usuario': '1',
        'pagina': '1',
      }, [
        almoco
      ]);
      adapter.resposta = [
        {...almoco, if (mudou) 'valorVenda': '49.00'}
      ];
      var avisos = 0;
      api.cache!.aoAtualizar = () => avisos++;
      final resposta = Completer<void>();
      api.cliente.interceptors
          .add(InterceptorsWrapper(onResponse: (res, handler) {
        handler.next(res);
        if (res.requestOptions.extra['semCache'] == true) resposta.complete();
      }));
      final lista =
          await produtos.listarPorCategoria('62', 1, cachePrimeiro: true);
      expect(lista.single.id, '436');
      await resposta.future.timeout(const Duration(seconds: 3));
      await Future<void>.delayed(Duration.zero);
      expect(avisos, mudou ? 1 : 0);
      expect(adapter.consultas, 1);
    });
  }

  test('servidor local pode preencher uma primeira pagina salva vazia',
      () async {
    await guardar('produtos/listar_por_categoria.php', {
      'categoria': '62',
      'empresa': '32',
      'id_usuario': '1',
      'pagina': '1',
    }, []);
    adapter.resposta = [almoco];

    final lista =
        await produtos.listarPorCategoria('62', 1, cachePrimeiro: true);
    expect(lista.single.id, '436');
    expect(adapter.consultas, 1);
  });

  for (final rota in [
    'categorias/listar.php',
    'tela_nfe_saida/listar_bancos.php',
    'mesas/listar.php',
    'comandas/listar.php',
    'balcao/listar.php',
  ]) {
    test('$rota consulta inclusoes mesmo com retrato recente', () async {
      final parametros = rota.startsWith('tela_nfe_saida')
          ? {'id_empresa': '32'}
          : {'empresa': '32'};
      await guardar(rota, parametros, {'nome': 'Antigo'});
      adapter.resposta = {'nome': 'Novo'};
      final resposta = await api.cliente.get(rota, queryParameters: parametros);
      expect(resposta.data['nome'], 'Novo');
      expect(resposta.extra['cacheLocal'], isNot(true));
    });
  }

  test('parametro anticache nao multiplica as chaves offline', () {
    RequestOptions consulta(String token) => RequestOptions(
          path: 'produtos/listar.php',
          queryParameters: {'empresa': '32', '_consulta_atual': token},
        );
    expect(CacheConsultas.chave(consulta('1')),
        CacheConsultas.chave(consulta('2')));
  });

  test('atendimento aberto pelo QR usa o mesmo retrato completo offline',
      () async {
    final parametros = {
      'id': '104',
      'empresa': '32',
      'id_usuario': '1',
      'tipo': 'Comanda',
      'mostrar_itens': 'Sim',
      'codigoQrcode': 'null',
    };
    final atendimento = {
      'id': '104',
      'valorTotal': '51.00',
      'versao_atendimento': 'versao-1',
      'produtos': [almoco],
    };
    await guardar('cardapio/listar_por_id.php', parametros, atendimento);
    adapter.offline = true;
    final resposta =
        await api.cliente.get('cardapio/listar_por_id.php', queryParameters: {
      ...parametros,
      'codigoQrcode': '4',
      'mostrar_itens': 'Não',
    });
    expect(resposta.extra['cacheLocal'], isTrue);
    expect(resposta.data, atendimento);

    // Outro atendimento, empresa ou tipo nunca recebe esse retrato.
    for (final alteracao in [
      {'id': '105'},
      {'empresa': '33'},
      {'tipo': 'Mesa'},
      {'imprimir': 'true'},
    ]) {
      await expectLater(
          api.cliente.get('cardapio/listar_por_id.php', queryParameters: {
            ...parametros,
            'codigoQrcode': '4',
            ...alteracao,
          }),
          throwsA(isA<DioException>()));
    }
  });

  test('detalhe offline aceita tamanho padrao vazio e preserva opcoes',
      () async {
    await guardar(
        'produtos/listar_por_id.php',
        {
          ...getDetalhe(),
          'id_tamanhos_pizza': '',
        },
        almoco);
    adapter.offline = true;
    final produto = await produtos.listarPorId('436', '0');
    expect(produto!.opcoesPacotes!.first.dados, hasLength(3));
    await expectLater(
        produtos.listarPorId('436', 'G'), throwsA(isA<DioException>()));
    await expectLater(produtos.listarPorId('436', '0', modeloRecorrente: true),
        throwsA(isA<DioException>()));
  });

  test('clientes offline permitem celular sem mascara, ID e razao social',
      () async {
    await guardar('comandas/listar_clientes.php', {
      'empresa': '32',
      'pesquisa': '',
    }, [
      {
        'id': '209',
        'nome': 'Ana - (44) 99921-3336',
        'nome_puro': 'Ana',
        'razao_social': 'Restaurante Exemplo',
        'celular': '(44) 99921-3336',
      },
      {
        'id': '310',
        'nome': 'Bruno - 41988882222',
        'nome_puro': 'Bruno',
        'razao_social': 'Outra empresa',
        'celular': '41988882222',
      },
    ]);
    adapter.offline = true;
    for (final (termo, id) in [
      ('44999213336', '209'),
      ('99921-3336', '209'),
      ('(41) 98888-2222', '310'),
      ('209', '209'),
      ('restaurante exemplo', '209'),
      ('ANA', '209'),
    ]) {
      final resposta = await api.cliente.get('comandas/listar_clientes.php',
          queryParameters: {'empresa': '32', 'pesquisa': termo});
      expect((resposta.data as List).single['id'], id, reason: termo);
      expect(resposta.extra['cacheLocal'], isTrue);
    }
    final nenhuma = await api.cliente.get('comandas/listar_clientes.php',
        queryParameters: {'empresa': '32', 'pesquisa': '55999999999'});
    expect(nenhuma.data, isEmpty);
  });

  test('clientes continuam consultando inclusoes online apos preservar cache',
      () async {
    await guardar('comandas/listar_clientes.php', {
      'empresa': '32',
      'pesquisa': ''
    }, [
      {'id': '1', 'nome': 'Antigo'}
    ]);
    adapter.resposta = [
      {'id': '1', 'nome': 'Antigo'},
      {'id': '2', 'nome': 'Novo'},
    ];
    final resposta = await api.cliente.get('comandas/listar_clientes.php',
        queryParameters: {'empresa': '32', 'pesquisa': ''});
    expect(resposta.data, hasLength(2));
    expect(adapter.consultas, 1);
    expect(resposta.extra['cacheLocal'], isNot(true));
  });

  test('transferir atendimento nao apaga clientes preparados no aparelho',
      () async {
    const parametros = {'empresa': '32', 'pesquisa': ''};
    for (final rota in [
      'comandas/listar_clientes.php',
      'comandas/listar.php',
      'mesas/listar.php',
      'cardapio/listar_por_id.php',
    ]) {
      await guardar(rota, parametros, [
        {'id': '1', 'nome': 'Preparado'}
      ]);
    }
    await api.cache!.invalidarAtendimentos();
    for (final rota in [
      'comandas/listar_clientes.php',
      'comandas/listar.php',
      'mesas/listar.php',
      'cardapio/listar_por_id.php',
    ]) {
      final salvo = await banco.consulta(
          'teste-cardapio',
          CacheConsultas.chave(
              RequestOptions(path: rota, queryParameters: parametros)));
      expect(salvo, rota == 'comandas/listar_clientes.php' ? isNotNull : isNull,
          reason: rota);
    }
    adapter.offline = true;
    final resposta = await api.cliente
        .get('comandas/listar_clientes.php', queryParameters: parametros);
    expect((resposta.data as List).single['nome'], 'Preparado');
  });

  test('busca de celular de clientes nao muda filtro de outras consultas',
      () async {
    await guardar('comandas/listar.php', {
      'empresa': '32',
      'pesquisa': ''
    }, [
      {'id': '1', 'nome': 'Ana', 'celular': '44999213336'}
    ]);
    adapter.offline = true;
    final resposta = await api.cliente.get('comandas/listar.php',
        queryParameters: {'empresa': '32', 'pesquisa': '44999213336'});
    expect(resposta.data, isEmpty);
  });
}
