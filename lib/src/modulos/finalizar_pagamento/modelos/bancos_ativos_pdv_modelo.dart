// ignore_for_file: public_member_api_docs, sort_constructors_first
import 'dart:convert';
import 'banco_pix_modelo.dart';

class BancosAtivosPdvModelo {
  final List<Map<String, dynamic>>? formasRecebimento;
  final String idBancoPix;
  final String idBancoOpcao2;
  final String idBancoOpcao3;
  final String idBancoOpcao4;
  final String idBancoOpcao5;

  final String ativoBancoPix;
  final String ativoBancoOpcao2;
  final String ativoBancoOpcao3;
  final String ativoBancoOpcao4;
  final String ativoBancoOpcao5;
  final String nomeBancoPix;
  final String nomeBancoOpcao2;
  final String nomeBancoOpcao3;
  final String nomeBancoOpcao4;
  final String nomeBancoOpcao5;
  final String pixdinamicopix;
  final String pixdinamicoopcao2;
  final String pixdinamicoopcao3;
  final String pixdinamicoopcao4;
  final String pixdinamicoopcao5;

  BancosAtivosPdvModelo({
    this.formasRecebimento,
    required this.idBancoPix,
    required this.idBancoOpcao2,
    required this.idBancoOpcao3,
    required this.idBancoOpcao4,
    required this.idBancoOpcao5,
    required this.ativoBancoPix,
    required this.ativoBancoOpcao2,
    required this.ativoBancoOpcao3,
    required this.ativoBancoOpcao4,
    required this.ativoBancoOpcao5,
    required this.nomeBancoPix,
    required this.nomeBancoOpcao2,
    required this.nomeBancoOpcao3,
    required this.nomeBancoOpcao4,
    required this.nomeBancoOpcao5,
    required this.pixdinamicopix,
    required this.pixdinamicoopcao2,
    required this.pixdinamicoopcao3,
    required this.pixdinamicoopcao4,
    required this.pixdinamicoopcao5,
  });

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      if (formasRecebimento != null) 'formasRecebimento': formasRecebimento,
      'idBancoPix': idBancoPix,
      'idBancoOpcao2': idBancoOpcao2,
      'idBancoOpcao3': idBancoOpcao3,
      'idBancoOpcao4': idBancoOpcao4,
      'idBancoOpcao5': idBancoOpcao5,
      'ativoBancoPix': ativoBancoPix,
      'ativoBancoOpcao2': ativoBancoOpcao2,
      'ativoBancoOpcao3': ativoBancoOpcao3,
      'ativoBancoOpcao4': ativoBancoOpcao4,
      'ativoBancoOpcao5': ativoBancoOpcao5,
      'nomeBancoPix': nomeBancoPix,
      'nomeBancoOpcao2': nomeBancoOpcao2,
      'nomeBancoOpcao3': nomeBancoOpcao3,
      'nomeBancoOpcao4': nomeBancoOpcao4,
      'nomeBancoOpcao5': nomeBancoOpcao5,
      'pixdinamicopix': pixdinamicopix,
      'pixdinamicoopcao2': pixdinamicoopcao2,
      'pixdinamicoopcao3': pixdinamicoopcao3,
      'pixdinamicoopcao4': pixdinamicoopcao4,
      'pixdinamicoopcao5': pixdinamicoopcao5,
    };
  }

  factory BancosAtivosPdvModelo.fromMap(Map<String, dynamic> map) {
    return BancosAtivosPdvModelo(
      formasRecebimento: map['formasRecebimento'] is List
          ? (map['formasRecebimento'] as List)
              .whereType<Map>()
              .map((item) => Map<String, dynamic>.from(item))
              .toList()
          : null,
      idBancoPix: map['idBancoPix']?.toString() ?? '',
      idBancoOpcao2: map['idBancoOpcao2']?.toString() ?? '',
      idBancoOpcao3: map['idBancoOpcao3']?.toString() ?? '',
      idBancoOpcao4: map['idBancoOpcao4']?.toString() ?? '',
      idBancoOpcao5: map['idBancoOpcao5']?.toString() ?? '',
      ativoBancoPix: map['ativoBancoPix']?.toString() ?? '',
      ativoBancoOpcao2: map['ativoBancoOpcao2']?.toString() ?? '',
      ativoBancoOpcao3: map['ativoBancoOpcao3']?.toString() ?? '',
      ativoBancoOpcao4: map['ativoBancoOpcao4']?.toString() ?? '',
      ativoBancoOpcao5: map['ativoBancoOpcao5']?.toString() ?? '',
      nomeBancoPix: map['nomeBancoPix']?.toString() ?? '',
      nomeBancoOpcao2: map['nomeBancoOpcao2']?.toString() ?? '',
      nomeBancoOpcao3: map['nomeBancoOpcao3']?.toString() ?? '',
      nomeBancoOpcao4: map['nomeBancoOpcao4']?.toString() ?? '',
      nomeBancoOpcao5: map['nomeBancoOpcao5']?.toString() ?? '',
      pixdinamicopix: map['pixdinamicopix']?.toString() ?? '',
      pixdinamicoopcao2: map['pixdinamicoopcao2']?.toString() ?? '',
      pixdinamicoopcao3: map['pixdinamicoopcao3']?.toString() ?? '',
      pixdinamicoopcao4: map['pixdinamicoopcao4']?.toString() ?? '',
      pixdinamicoopcao5: map['pixdinamicoopcao5']?.toString() ?? '',
    );
  }

  // Na recorrência, o lançamento mantém o código posicional. Para cobrar
  // no Mercado Pago, preservamos também o ID real da forma selecionada.
  List<BancoPixModelo> paraFinalizar(
      {bool offline = false, bool recorrente = false}) {
    final opcoes = opcoesAdicionais(
        usarSequencia: recorrente, incluirC6: !offline && !recorrente, incluirMercadoPago: !offline);
    final porCodigo = {
      for (final forma in formasRecebimento ?? const <Map<String, dynamic>>[])
        forma[recorrente ? 'registro' : 'id'].toString(): forma,
    };
    return [
      for (final e in opcoes.entries)
        BancoPixModelo.fromMap({
          ...?porCodigo[(e.key - (recorrente ? 4 : 1000000)).toString()],
          if (recorrente) 'idCadastro': porCodigo[(e.key - 4).toString()]?['id'],
          'id': e.key.toString(),
          'nome': e.value,
        }),
    ];
  }

  Map<int, String> opcoesAdicionais(
      {bool usarSequencia = false, bool incluirC6 = false, bool incluirMercadoPago = false}) {
    final cadastradas = formasRecebimento;
    bool mpIndisponivel(Map<String, dynamic> forma) => !incluirMercadoPago && const {'5', '6'}.contains('${forma['tipoBancoPix']}');
    if (cadastradas == null || usarSequencia) {
      final reservados = {
        for (final forma in cadastradas ?? const <Map<String, dynamic>>[])
          if (mpIndisponivel(forma) || const {'7', '8'}.contains('${forma['tipoBancoPix']}'))
            int.tryParse('${forma['registro']}'),
      };
      return {
        for (final (codigo, ativo, nome) in [
          (5, ativoBancoPix, nomeBancoPix),
          (6, ativoBancoOpcao2, nomeBancoOpcao2),
          (7, ativoBancoOpcao3, nomeBancoOpcao3),
          (8, ativoBancoOpcao4, nomeBancoOpcao4),
          (9, ativoBancoOpcao5, nomeBancoOpcao5),
        ])
          if (ativo == 'Sim' &&
              nome.trim().isNotEmpty &&
              !reservados.contains(codigo - 4))
            codigo: nome,
      };
    }
    final opcoes = <int, String>{};
    for (final forma in cadastradas) {
      if (mpIndisponivel(forma) || (!incluirC6 && const {'7', '8'}.contains('${forma['tipoBancoPix']}'))) {
        continue;
      }
      final id = int.tryParse(forma['id'].toString()) ?? 0;
      final nome = forma['nome']?.toString().trim() ?? '';
      if (id > 0 && nome.isNotEmpty && forma['ativo'] == 'Sim') {
        opcoes[1000000 + id] = nome;
      }
    }
    return opcoes;
  }

  String toJson() => json.encode(toMap());

  factory BancosAtivosPdvModelo.fromJson(String source) =>
      BancosAtivosPdvModelo.fromMap(
          json.decode(source) as Map<String, dynamic>);
}
