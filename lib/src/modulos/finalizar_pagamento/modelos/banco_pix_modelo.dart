import 'dart:convert';

class BancoPixModelo {
  final String id;
  final String nome;
  final int tipoBancoPix;

  bool get exigeC6 => tipoBancoPix == 7 || tipoBancoPix == 8;
  bool get permiteEnviarChavePix {
    final codigo = int.tryParse(id) ?? 0;
    return codigo >= 5 &&
        tipoBancoPix < 6 &&
        (codigo == 5 ||
            (tipoBancoPix >= 2 && tipoBancoPix <= 5) ||
            nome.toLowerCase().contains('pix'));
  }
  int get idCadastro => int.parse(id) - 1000000;

  BancoPixModelo({
    required this.id,
    required this.nome,
    this.tipoBancoPix = 0,
  });

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'id': id,
      'nome': nome,
      if (tipoBancoPix != 0) 'tipoBancoPix': tipoBancoPix,
    };
  }

  factory BancoPixModelo.fromMap(Map<String, dynamic> map) {
    return BancoPixModelo(
      id: map['id'] as String,
      nome: map['nome'] as String,
      tipoBancoPix: int.tryParse('${map['tipoBancoPix']}') ?? 0,
    );
  }

  String toJson() => json.encode(toMap());

  factory BancoPixModelo.fromJson(String source) => BancoPixModelo.fromMap(json.decode(source) as Map<String, dynamic>);
}
