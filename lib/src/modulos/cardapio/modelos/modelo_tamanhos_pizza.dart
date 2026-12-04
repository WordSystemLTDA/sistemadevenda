// ignore_for_file: public_member_api_docs, sort_constructors_first
import 'dart:convert';

class ModeloTamanhosPizza {
  final String id;
  final String nomedotamanho;
  final String quantpedacos;
  final String saboreslimite;
  final String? tituloEtapa;
  final String? descricaoEtapa;

  ModeloTamanhosPizza(
      {required this.id,
      required this.nomedotamanho,
      required this.quantpedacos,
      required this.saboreslimite,
      this.tituloEtapa,
      this.descricaoEtapa});

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'id': id,
      'nomedotamanho': nomedotamanho,
      'quantpedacos': quantpedacos,
      'saboreslimite': saboreslimite,
      if (tituloEtapa != null) 'tituloEtapa': tituloEtapa,
      if (descricaoEtapa != null) 'descricaoEtapa': descricaoEtapa,
    };
  }

  factory ModeloTamanhosPizza.fromMap(Map<String, dynamic> map) {
    return ModeloTamanhosPizza(
      id: map['id']?.toString() ?? '',
      nomedotamanho: map['nomedotamanho']?.toString() ?? '',
      quantpedacos: map['quantpedacos']?.toString() ?? '',
      saboreslimite: map['saboreslimite']?.toString() ?? '1',
      tituloEtapa: map['tituloEtapa'] as String?,
      descricaoEtapa: switch (map['descricaoEtapa']) {
        String texto when texto.trim().isNotEmpty => texto.trim(),
        _ => null,
      },
    );
  }

  String toJson() => json.encode(toMap());

  factory ModeloTamanhosPizza.fromJson(String source) =>
      ModeloTamanhosPizza.fromMap(json.decode(source) as Map<String, dynamic>);
}
