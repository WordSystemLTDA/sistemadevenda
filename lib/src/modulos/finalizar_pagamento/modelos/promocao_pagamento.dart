import 'package:brasil_fields/brasil_fields.dart';
import 'package:intl/intl.dart';

class PromocaoPagamento {
  static final _formatoCodigo = RegExp(r'^[A-Z0-9]{3,30}$');
  static bool codigoValido(String codigo) => _formatoCodigo.hasMatch(codigo);

  PromocaoPagamento._(
      this.codigo, this.descontoCentavos, this.aviso, this.campanhas);

  final String codigo;
  final int descontoCentavos;
  final String aviso;
  final List<CampanhaPagamento> campanhas;

  bool get automatica => codigo.isEmpty || codigo == 'OFERTA';
  bool get podeAplicar =>
      codigo.isNotEmpty && descontoCentavos > 0 && aviso.isEmpty;

  static List<PromocaoPagamento> lerResposta(dynamic dados, int baseCentavos) {
    if (dados is! Map ||
        dados['sucesso'] != true ||
        dados['promocoes'] is! List) {
      throw StateError(dados is Map && dados['mensagem'] is String
          ? dados['mensagem'] as String
          : 'Não foi possível consultar as promoções.');
    }
    return (dados['promocoes'] as List).map((item) {
      final campanhas = (item['campanhas'] as List)
          .map((c) => CampanhaPagamento.fromMap(c as Map))
          .toList();
      final desconto = item['desconto_centavos'] as int;
      final codigo = item['codigo'] as String? ?? '';
      if (campanhas.isEmpty ||
          desconto < 0 ||
          desconto > baseCentavos ||
          (desconto > 0 && !codigoValido(codigo))) {
        throw const FormatException('Promoção inválida.');
      }
      return PromocaoPagamento._(
          codigo, desconto, item['aviso'] as String, campanhas);
    }).toList();
  }
}

class CampanhaPagamento {
  CampanhaPagamento.fromMap(Map dados)
      : nome = dados['nome'] as String,
        validade = DateFormat('dd/MM/yyyy HH:mm')
            .format(DateTime.parse(dados['fim'] as String)),
        beneficio = _beneficio(dados),
        condicoes = _condicoes(dados),
        limite = dados['limite'] as int,
        restantes = dados['restantes'] as int?,
        unidade = dados['unidade'] as String,
        grupo = dados['grupo'] == 'delivery' ? 'Delivery Interno' : 'Salão',
        diaria = dados['diaria'] == true,
        usoUnico = dados['uso_unico'] == true;

  final String nome, validade, beneficio, unidade, grupo;
  final List<String> condicoes;
  final int limite;
  final int? restantes;
  final bool diaria, usoUnico;

  String get cota {
    if (usoUnico) return 'Uso único';
    if (limite == 0 || restantes == null) return 'Sem limite de usos';
    final plural = unidade == 'unidade' ? 'unidades' : '${unidade}s';
    return '${restantes == 1 ? "Resta" : "Restam"} $restantes de $limite '
        '${limite == 1 ? unidade : plural} · $grupo${diaria ? " · Hoje" : ""}';
  }

  static String _moeda(num valor) => (valor / 100).obterReal();

  static String _beneficio(Map dados) {
    final valor = dados['valor'] as num;
    final unidade = dados['base'] == 'unidade' ? ' por unidade' : '';
    return switch (dados['tipo']) {
      'percentual' =>
        '${NumberFormat('0.##', 'pt_BR').format(valor)}% de desconto',
      'fixo' => '${_moeda(valor)} de desconto$unidade',
      'preco' => 'Preço final de ${_moeda(valor)}$unidade',
      'gratis' => 'Produto grátis',
      'vale' => 'Vale de ${_moeda(valor)}',
      'bloco' => '${_moeda(valor)} a cada ${_moeda(dados['bloco'])}',
      _ => 'Desconto por faixa',
    };
  }

  static List<String> _condicoes(Map dados) {
    final usos = dados['por_cliente'] as int;
    final itens = dados['itens'] as String? ?? '';
    final outro = dados['outro'] as String? ?? '';
    return [
      if (dados['plataforma_cupom'] == 'todos') 'Presencial e Delivery',
      if (dados['plataforma_cupom'] == 'presencial') 'Atendimento presencial',
      if (dados['publico_cupom'] == 'cliente') 'Exclusivo do cliente vinculado',
      if (itens.isNotEmpty) itens,
      if (outro.isNotEmpty)
        dados['tipo'] == 'gratis' ? 'Brinde · $outro' : outro,
      if (dados['minimo'] > 0) 'Pedido mínimo ${_moeda(dados['minimo'])}',
      if (dados['teto'] > 0) 'Desconto máximo ${_moeda(dados['teto'])}',
      if (dados['quantidade'] > 0) 'Qtd. mínima ${dados['quantidade']}',
      if (usos > 0) '$usos ${usos == 1 ? "uso" : "usos"} por cliente',
      if (dados['de'] != '00:00' || dados['ate'] != '24:00')
        '${dados['de']} às ${dados['ate']}',
    ];
  }
}
