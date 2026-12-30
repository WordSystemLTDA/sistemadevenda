import 'dart:async';

import 'package:flutter/foundation.dart';

typedef ResultadoComprovantes = ({List<Map<String, dynamic>> itens, bool incompleto});

/// O termo bancário vai apenas no corpo da consulta de pagamentos.
/// O carrossel recebe o vínculo do pedido encontrado, nunca o QR Code.
class PesquisaPedidosDelivery extends ChangeNotifier {
  PesquisaPedidosDelivery({required this.consultar, required this.filtrar});

  final Future<ResultadoComprovantes> Function(String) consultar;
  final ValueChanged<String> filtrar;
  Timer? _espera;
  int _revisao = 0;
  String filtro = '';
  ResultadoComprovantes? resultado;
  String? aviso;
  bool buscando = false;

  static final _bancario = RegExp(
    r'^(?:000201|(?:pix)?e\d{8}|mpqrinter|empresa-\d+-delivery-|caixa-\d+-|[0-9a-f]{24,}$)|br\.gov\.bcb\.pix',
    caseSensitive: false,
  );

  void pesquisar(String texto, {bool agora = false}) {
    _espera?.cancel();
    final revisao = ++_revisao;
    final termo = texto.trim();
    resultado = null;
    aviso = null;
    buscando = false;
    notifyListeners();
    if (agora || termo.isEmpty) {
      unawaited(_executar(termo, revisao));
    } else {
      _espera = Timer(const Duration(milliseconds: 350), () => _executar(termo, revisao));
    }
  }

  void _aplicar(String busca) {
    filtro = busca;
    filtrar(busca);
  }

  Future<void> _executar(String termo, int revisao) async {
    final codigo = termo.replaceAll(RegExp(r'\s+'), '');
    final bancario = _bancario.hasMatch(codigo) || codigo.length > 80;
    final numeroLongo = RegExp(r'^\d{12,}$').hasMatch(codigo);
    if (!bancario) _aplicar(termo);
    if (codigo.length < 2 && !RegExp(r'^[1-9]$').hasMatch(codigo)) return;
    buscando = true;
    notifyListeners();
    try {
      final resposta = await consultar(termo);
      if (revisao != _revisao) return;
      resultado = resposta;
      final exatos = resposta.itens.where((item) => item['exato'] == true);
      if (exatos.isNotEmpty) {
        final alvos = exatos.map((item) {
          // Sem o vínculo de sincronização, um número de outra base pode
          // apontar para um pedido local sem relação com a transação.
          return item['vinculo'] ?? (item['outraBase'] == true ? 0 : item['pedido']);
        }).toSet();
        // Nunca escolher um pedido arbitrariamente em caso de ambiguidade.
        _aplicar(alvos.length == 1 ? '@${alvos.single}' : '@0');
      } else if (bancario) {
        _aplicar('@0');
      }
      if (resposta.incompleto) {
        aviso = 'Consulta online indisponível. Apenas registros locais.';
      } else if (resposta.itens.isEmpty && (bancario || numeroLongo)) {
        aviso = 'Nenhuma transação encontrada. Confira o código completo.';
      }
    } catch (erro) {
      if (revisao != _revisao) return;
      if (bancario) _aplicar('@0');
      aviso = erro is FormatException ? erro.message : 'Pagamentos indisponíveis. Tente novamente.';
    } finally {
      if (revisao == _revisao) {
        buscando = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _revisao++;
    _espera?.cancel();
    super.dispose();
  }
}
