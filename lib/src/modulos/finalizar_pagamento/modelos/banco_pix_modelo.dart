import 'dart:convert';

class BancoPixModelo {
  final String id;
  final String nome;
  final int tipoBancoPix;
  final int? _idCadastro;
  final Map<String, dynamic>? taxaConveniencia;

  int taxaCliente(int base) {
    final regra = taxaConveniencia;
    if (base <= 0 || regra == null || !const {5,6,7,8}.contains(tipoBancoPix)) return 0;
    final valor = regra['valor'] as int;
    return regra['modo'] == 'fixo' ? valor : (base * valor + 5000) ~/ 10000;
  }

  bool get exigeC6 => tipoBancoPix == 7 || tipoBancoPix == 8;
  bool get mercadoPagoPix => tipoBancoPix == 5;
  bool get mercadoPagoCartao => tipoBancoPix == 6;
  bool get exigeCobranca => mercadoPagoPix || mercadoPagoCartao || exigeC6;
  bool get permiteEnviarChavePix {
    final codigo = int.tryParse(id) ?? 0;
    return codigo >= 5 &&
        tipoBancoPix < 5 &&
        (codigo == 5 ||
            tipoBancoPix >= 2 ||
            nome.toLowerCase().contains('pix'));
  }
  int get idCadastro => _idCadastro ?? int.parse(id) - 1000000;

  BancoPixModelo({
    required this.id,
    required this.nome,
    this.tipoBancoPix = 0,
    this.taxaConveniencia,
    int? idCadastro,
  }) : _idCadastro = idCadastro;

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'id': id,
      if (_idCadastro != null) 'idCadastro': _idCadastro,
      'nome': nome,
      if (taxaConveniencia != null) 'taxaConveniencia': taxaConveniencia,
      if (tipoBancoPix != 0) 'tipoBancoPix': tipoBancoPix,
    };
  }

  factory BancoPixModelo.fromMap(Map<String, dynamic> map) {
    return BancoPixModelo(
      id: map['id'] as String,
      idCadastro: int.tryParse('${map['idCadastro']}'),
      nome: map['nome'] as String,
      taxaConveniencia: map['taxaConveniencia'] is Map ? Map<String,dynamic>.from(map['taxaConveniencia']) : null,
      tipoBancoPix: int.tryParse('${map['tipoBancoPix']}') ?? 0,
    );
  }

  String toJson() => json.encode(toMap());

  factory BancoPixModelo.fromJson(String source) => BancoPixModelo.fromMap(json.decode(source) as Map<String, dynamic>);
}
