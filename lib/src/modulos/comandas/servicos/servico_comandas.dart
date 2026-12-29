import 'dart:convert';

import 'package:app/src/essencial/api/dio_cliente.dart';
import 'package:app/src/essencial/utils/recursos_atendimento_unicos.dart';
import 'package:app/src/essencial/sincronizacao/sincronizador.dart';
import 'package:app/src/essencial/sincronizacao/atendimentos_locais.dart';
import 'package:app/src/essencial/provedores/usuario/usuario_provedor.dart';
import 'package:app/src/modulos/cardapio/servicos/armazenamento_carrinhos.dart';
import 'package:app/src/modulos/comandas/modelos/modelo_comanda.dart';
import 'package:app/src/modulos/comandas/modelos/modelo_comandas.dart';

class ServicoComandas {
  final DioCliente dio;
  final UsuarioProvedor usuarioProvedor;

  ServicoComandas(this.dio, this.usuarioProvedor);
  int _consultaCarrinhos = 0;

  Future<List<ModeloComandas>> listar(String pesquisa) async {
    final consulta = ++_consultaCarrinhos;
    final empresa = usuarioProvedor.usuario!.empresa;

    final response = await dio.cliente.get(
      'comandas/listar.php',
      queryParameters: {
        'pesquisa': pesquisa,
        'empresa': empresa,
      },
    );

    final sync = Sincronizador.instancia;
    final projetada = sync == null
        ? response.data
        : await AtendimentosLocais(sync.banco, sync.escopo).projetarLista(
            List<dynamic>.from(response.data), 'comanda', pesquisa);
    final lista =
        recursosAtendimentoUnicos(List<dynamic>.from(projetada), 'comanda');
    if (lista.isNotEmpty) {
      final grupos = List<ModeloComandas>.from(lista.map((elemento) {
        return ModeloComandas.fromMap(elemento);
      }));
      if (consulta == _consultaCarrinhos) {
        await _sincronizarCarrinhos(empresa ?? '',
            grupos.expand((grupo) => grupo.comandas ?? <ModeloComanda>[]));
      }
      return grupos;
    }

    return [];
  }

  Future<List<ModeloComanda>> listarLista(String pesquisa) async {
    final empresa = usuarioProvedor.usuario!.empresa;

    final response = await dio.cliente.get(
      'comandas/listar_lista.php',
      queryParameters: {
        'pesquisa': pesquisa,
        'empresa': empresa,
      },
    );

    if (response.data.isNotEmpty) {
      final comandas = List<ModeloComanda>.from(recursosAtendimentoUnicos([
        {'comandas': response.data}
      ], 'comanda')
          .single['comandas']
          .map((elemento) {
        return ModeloComanda.fromMap(elemento);
      }));
      // A lista de cadastro nao informa a ocupacao real dos atendimentos.
      return comandas;
    }

    return [];
  }

  Future<bool> editarAtivo(String id, String ativo) async {
    final empresa = usuarioProvedor.usuario!.empresa;

    const url = 'comandas/editar_ativo_comanda.php';

    final response = await dio.cliente.post(url, data: {
      'id': id,
      'ativo': ativo,
      'empresa': empresa,
    });

    return response.data['sucesso'];
  }

  Future<void> _sincronizarCarrinhos(
          String empresa, Iterable<ModeloComanda> comandas) =>
      ArmazenamentoCarrinhos.instancia.sincronizarRecursos(
        empresa: empresa,
        tipo: 'comanda',
        recursos: comandas.map((comanda) => (
              idRecurso: comanda.id,
              idAtendimento: comanda.idComandaPedido,
              idServidorDaAbertura: null,
              aberto: comanda.comandaOcupada,
              bloqueado: comanda.fechamento == true,
            )),
      );

  Future<Map<String, dynamic>> excluirComanda(String id) async {
    final empresa = usuarioProvedor.usuario!.empresa;

    const url = 'comandas/excluir_comanda.php';

    final response = await dio.cliente.post(url, data: {
      'idComanda': id,
      'empresa': empresa,
    });

    return {
      'sucesso': response.data['sucesso'],
      'mensagem': response.data['mensagem'],
    };
  }

  Future<bool> cadastrarComanda(String nome) async {
    final empresa = usuarioProvedor.usuario!.empresa;

    const url = 'comandas/cadastrar_comanda.php';

    final response = await dio.cliente.post(url, data: {
      'nome': nome,
      'empresa': empresa,
    });

    return response.data['sucesso'];
  }

  Future<bool> editarComanda(String id, String codigo, String nome) async {
    final empresa = usuarioProvedor.usuario!.empresa;
    const url = 'comandas/editar_comanda.php';

    final response = await dio.cliente.post(url, data: {
      'id': id,
      'empresa': empresa,
      'codigo': codigo,
      'nome': nome,
    });

    return response.data['sucesso'];
  }

  Future<List<dynamic>> listarMesa(String pesquisa) async {
    final empresa = usuarioProvedor.usuario!.empresa;

    final response = await dio.cliente.get(
      'comandas/listar_mesas.php',
      queryParameters: {
        'pesquisa': pesquisa,
        'empresa': empresa,
      },
    );

    return response.data;
  }

  Future<List<dynamic>> listarClientes(String pesquisa) async {
    final sync = Sincronizador.instancia;
    if (sync != null && identical(sync.api, dio)) await sync.configurar();
    final empresa = usuarioProvedor.usuario!.empresa;

    final response = await dio.cliente.get(
      'comandas/listar_clientes.php',
      queryParameters: {
        'pesquisa': pesquisa,
        'empresa': empresa,
      },
    );

    return response.data;
  }

  Future<({bool sucesso, String? idcomandapedido})> inserirComandaOcupada(
      String id, String idMesa, String idCliente, String obs) async {
    final sync = Sincronizador.instancia;
    if (sync != null && await sync.prepararAberturasOffline()) {
      final atendimento = await sync.abrirAtendimento(
          tipo: 'comanda',
          idComanda: id,
          idMesa: idMesa,
          idCliente: idCliente,
          obs: obs);
      return (sucesso: true, idcomandapedido: atendimento);
    }
    if (sync != null && dio.cache?.servidorDisponivel == false) {
      throw StateError(
          'O servidor precisa receber a atualizacao de abertura offline.');
    }
    const url = 'comandas/inserir_comanda_ocupada.php';

    final empresa = usuarioProvedor.usuario!.empresa;
    final usuario = usuarioProvedor.usuario!.id;

    final response = await dio.cliente.post(
      url,
      data: {
        'id': id,
        'idMesa': idMesa,
        'idCliente': idCliente,
        'obs': obs,
        'usuario': usuario,
        'empresa': empresa,
      },
    );

    bool sucesso = response.data['sucesso'];
    String? idcomandapedido = response.data['idcomandapedido'];

    return (sucesso: sucesso, idcomandapedido: idcomandapedido);
  }

  Future<bool> editarComandaOcupada(
      String id, String idMesa, String idCliente, String obs) async {
    final sync = Sincronizador.instancia;
    if (sync != null) {
      id = await AtendimentosLocais(sync.banco, sync.escopo).idServidor(id);
    }
    const url = 'comandas/editar_comanda_ocupada.php';

    final empresa = usuarioProvedor.usuario!.empresa;
    final usuario = usuarioProvedor.usuario!.id;

    final response = await dio.cliente.post(
      url,
      data: {
        'id': id,
        'idMesa': idMesa,
        'idCliente': idCliente,
        'obs': obs,
        'usuario': usuario,
        'empresa': empresa,
      },
    );

    return response.data['sucesso'];
  }

  Future<
          ({
            bool sucesso,
            String idcliente,
            String nomecliente,
            String mensagem
          })>
      inserirCliente(
          String nome, String celular, String email, String obs) async {
    const url = 'comandas/inserir_cliente.php';

    final empresa = usuarioProvedor.usuario!.empresa;

    final response = await dio.cliente.post(
      url,
      data: {
        'acao': 'cadastrar',
        'nome': nome,
        'celular': celular,
        'email': email,
        'obs': obs,
        'empresa': empresa,
      },
    );

    final dados = response.data is String
        ? jsonDecode(response.data as String)
        : response.data;
    if (dados is! Map) {
      throw StateError('O servidor não confirmou o cadastro do cliente.');
    }
    final sucesso = dados['sucesso'] == true;
    final idcliente = dados['idcliente']?.toString().trim() ?? '';
    final nomecliente = dados['nomecliente']?.toString() ?? nome.trim();
    final mensagem = dados['mensagem']?.toString() ??
        (sucesso
            ? 'Cliente cadastrado com sucesso'
            : 'Não foi possível cadastrar o cliente.');
    if (sucesso && (int.tryParse(idcliente) ?? 0) <= 0) {
      throw StateError('O servidor não confirmou o cadastro do cliente.');
    }

    return (
      sucesso: sucesso,
      idcliente: idcliente,
      nomecliente: nomecliente,
      mensagem: mensagem,
    );
  }
}
