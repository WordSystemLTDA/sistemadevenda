import 'dart:convert';
import 'dart:math';

import 'package:app/src/essencial/api/dio_cliente.dart';
import 'package:app/src/essencial/api/socket/server.dart';
import 'package:app/src/essencial/provedores/usuario/usuario_provedor.dart';
import 'package:dio/dio.dart';
import 'package:flutter_modular/flutter_modular.dart';

import '../modelos/banco_pix_modelo.dart';

class ServicoC6 {
  final DioCliente dio;
  final UsuarioProvedor sessao;
  final BancoPixModelo forma;
  final String titulo;
  final int centavos;
  final String origem;
  final int pedido;
  final String cliente;
  String _referencia;
  final String? anteriorPix;
  bool _iniciou = false;
  String get referencia => _referencia;
  final String _token;
  final String? _empresa, _usuario;

  ServicoC6({
    required this.dio,
    required this.sessao,
    required this.forma,
    required this.titulo,
    required this.centavos,
    required this.origem,
    required this.pedido,
    required this.cliente,
    this.anteriorPix,
    String? referencia,
  })  : _referencia = referencia ?? _novaReferencia(),
        _token = sessao.tokenC6,
        _empresa = sessao.usuario?.empresa,
        _usuario = sessao.usuario?.id;

  static String _novaReferencia() {
    final random = Random.secure();
    return List.generate(
            16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'))
        .join();
  }

  bool get pix => forma.mercadoPagoPix || forma.tipoBancoPix == 7;
  bool get sessaoAtiva =>
      _token.isNotEmpty &&
      sessao.tokenC6 == _token &&
      sessao.usuario?.id == _usuario &&
      sessao.usuario?.empresa == _empresa;

  Future<Map<String, dynamic>> _chamar(Map<String, dynamic> acao) async {
    if (!sessaoAtiva) {
      throw StateError('Entre novamente no aplicativo para receber pelo banco.');
    }
    final resposta = await dio.cliente.post(
      switch (forma.tipoBancoPix) {
        5 => 'integracoes/mercado_pago_pix.php',
        6 => 'integracoes/mercado_pago_cartao.php',
        _ => 'integracoes/c6_cobrar.php',
      },
      data: {
        'empresa': _empresa,
        'id_usuario': _usuario,
        'token_c6': _token,
        'pedido': pedido,
        'origem': origem,
        'cliente': cliente,
        'tipo': forma.tipoBancoPix,
        'centavos': centavos,
        'forma': forma.idCadastro,
        'referencia': referencia,
        ...acao,
      },
      options: Options(receiveTimeout: const Duration(seconds: 45)),
    );
    if (!sessaoAtiva) throw StateError('A sessão mudou. Confira a conta.');
    final dados =
        resposta.data is String ? jsonDecode(resposta.data) : resposta.data;
    if (dados is! Map || dados['sucesso'] != true) {
      if (dados is Map &&
          dados['repetir'] == false &&
          dados['mensagem'] is String) {
        throw StateError(dados['mensagem']);
      }
      throw const FormatException('Resposta do banco não confirmada.');
    }
    return Map<String, dynamic>.from(dados);
  }

  Future<Map<String, dynamic>> acompanhar(
      {bool trocar = false, int parcelas = 0}) async {
    final dados = await _chamar({
      if (trocar) 'trocar': true,
      if (!trocar && pix && !_iniciou) 'alterar_valor_pix': true,
      if (!trocar && pix && !_iniciou && anteriorPix != null) 'anterior_pix': anteriorPix,
      if (!pix) 'parcelas': parcelas,
    });
    return _conferir(dados);
  }

  Future<Map<String, dynamic>> consultarCartao(Map<String, dynamic> acao) async {
    if (!forma.mercadoPagoCartao) throw StateError('Forma de pagamento inválida.');
    return _conferir(await _chamar(acao));
  }

  Map<String, dynamic> _conferir(Map<String, dynamic> dados) {
    final anterior = dados['referencia'];
    final retomada = (pix || forma.mercadoPagoCartao || dados['status'] == 'approved') &&
        dados['referencia_solicitada'] == referencia &&
        anterior is String &&
        RegExp(r'^[0-9a-f]{32}$').hasMatch(anterior);
    if ((anterior != referencia && !retomada) ||
        dados['centavos'] != centavos ||
        dados['tipo'] != forma.tipoBancoPix ||
        !const {'sandbox', 'producao'}.contains(dados['ambiente'])) {
      throw StateError('Os dados do pagamento mudaram. Confira a conta.');
    }
    _iniciou = true;
    if (retomada) _referencia = anterior;
    return dados;
  }

  Future<Map<String, dynamic>> whatsapp(String destino, [String? celular]) =>
      _chamar({
        'whatsapp': {
          'destinatario': destino,
          if (celular != null) 'celular': celular
        }
      });

  Future<void> imprimir(int? vencimento, bool Function() ativa) async {
    final resposta = await _chamar({'acao': 'impressao'});
    final destino = resposta['impressora'];
    if (!ativa()) return;
    if (destino is! Map ||
        (destino['nomeDaImpressora']?.toString().trim() ?? '').isEmpty) {
      throw StateError('Confira a impressora de caixa configurada.');
    }
    final enviada = Modular.get<Server>().solicitarImpressaoC6({
      'id': referencia,
      'idUsuario': _usuario,
      'idEmpresa': _empresa,
      'nome': titulo,
      'nomeCliente': resposta['cliente'],
      if (vencimento != null) 'vencimentoQr': vencimento * 1000,
      for (final chave in [
        'nomedopc',
        'nomeDaImpressora',
        'tamanhoDoPapel',
        'avancoPapel',
        'avancoPapelInicio',
        'avisoSonoro',
        'aplicarAvancoInicio'
      ])
        chave: destino[chave]?.toString(),
    });
    if (!enviada) {
      throw StateError('Confira a conexão com o computador da impressora.');
    }
  }
}
