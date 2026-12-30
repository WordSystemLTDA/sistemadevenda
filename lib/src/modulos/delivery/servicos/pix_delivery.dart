import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:app/src/essencial/api/dio_cliente.dart';
import 'package:app/src/essencial/provedores/usuario/usuario_provedor.dart';

/// A referência é a do QR já emitido. Esta rota não cria cobranças.
class PixDelivery {
  PixDelivery(this.dio, this.sessao, this.pedido, this.referencia)
      : _usuario = sessao.usuario?.id,
        _empresa = sessao.usuario?.empresa,
        _sessao = sessao.tokenC6,
        _servidor = dio.cliente.options.baseUrl;

  final DioCliente dio;
  final UsuarioProvedor sessao;
  final String pedido, referencia, _servidor;
  final String? _usuario, _empresa;
  final String _sessao;
  bool get _ativa =>
      _usuario != null &&
      _empresa != null &&
      _sessao == sessao.tokenC6 &&
      _usuario == sessao.usuario?.id &&
      _empresa == sessao.usuario?.empresa &&
      _servidor == dio.cliente.options.baseUrl;

  Future<Map<String, dynamic>> executar(String acao,
      {Map<String, dynamic>? ajustes, Map<String, String>? envio}) async {
    if (!_ativa) throw StateError('A sessão mudou. Abra o pedido novamente.');
    final r = await dio.cliente.post('delivery/pix_caixa.php',
        data: {
          'id_usuario': _usuario,
          'empresa': _empresa,
          'pedido': pedido,
          'referencia': referencia,
          'token_c6': _sessao,
          'acao': acao,
          if (ajustes != null) 'ajustes': ajustes,
          if (envio != null) 'whatsapp': envio,
        },
        options: Options(
            followRedirects: false,
            receiveTimeout: const Duration(seconds: 45)));
    if (!_ativa) throw StateError('A sessão mudou. Abra o pedido novamente.');
    final dados = r.data is String ? jsonDecode(r.data) : r.data;
    if (dados is! Map || dados['sucesso'] != true) {
      throw StateError(dados is Map && dados['mensagem'] is String
          ? dados['mensagem']
          : 'Atualize o pedido para consultar o Pix.');
    }
    if (acao != 'whatsapp' && dados['referencia'] != referencia) {
      throw const FormatException('Pix divergente.');
    }
    return Map<String, dynamic>.from(dados);
  }

  Future<void> aguardar(Map<String, dynamic> ajustes) async {
    final r = await executar('aguardar', ajustes: ajustes);
    if (r['aguardando'] != true) {
      throw StateError('Confira a etapa do Delivery.');
    }
    acompanhar();
  }

  // Continua durante as próximas vendas. O quadro retoma a consulta ao reabrir o app.
  static final _pendentes = <String, Future<void>>{};
  Future<void> acompanhar() {
    final chave = '$_servidor/$_empresa/$_usuario/$pedido/$referencia';
    return _pendentes.putIfAbsent(
        chave,
        () => _consultarAteConcluir().whenComplete(() {
              _pendentes.remove(chave);
            }));
  }

  Future<void> _consultarAteConcluir() async {
    var falhas = 0;
    while (_ativa && falhas < 3) {
      await Future<void>.delayed(Duration(seconds: falhas > 0 ? 20 : 8));
      if (!_ativa) return;
      try {
        final resposta = await executar('consultar');
        if (resposta['status'] != 'pending') return;
        falhas = 0;
      } catch (_) {
        falhas++;
      }
    }
  }
}

Map<String, dynamic> itensPix(Map<dynamic, dynamic> item) => {
      for (final campo in [
        'id',
        'iditensvenda',
        'id_itens_venda',
        'quantidadePessoa',
        'quantidade',
        'valorpago'
      ])
        if (item[campo] != null) campo: item[campo],
    };
