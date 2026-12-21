// ignore_for_file: public_member_api_docs, sort_constructors_first
import 'dart:convert';

import 'package:app/src/modulos/cardapio/modelos/modelo_dados_opcoes_pacotes.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_produto.dart';

int _inteiro(Object? valor, [int padrao = 0]) {
  if (valor is num) return valor.toInt();
  return int.tryParse((valor ?? '').toString()) ?? padrao;
}

bool _booleano(Object? valor, [bool padrao = false]) {
  if (valor is bool) return valor;
  final texto = (valor ?? '').toString().toLowerCase();
  if (texto == 'true' || texto == '1' || texto == 'sim') return true;
  if (texto == 'false' || texto == '0' || texto == 'nao' || texto == 'não') {
    return false;
  }
  return padrao;
}

List<ModeloDadosOpcoesPacotes>? _dados(Object? valor) {
  if (valor is! List) return null;
  final dados = <ModeloDadosOpcoesPacotes>[];
  for (final item in valor) {
    if (item is! Map) continue;
    try {
      dados.add(
          ModeloDadosOpcoesPacotes.fromMap(Map<String, dynamic>.from(item)));
    } catch (_) {
      continue;
    }
  }
  return dados;
}

List<ModeloOpcoesPacotes>? _opcoes(Object? valor) {
  if (valor is! List) return null;
  final opcoes = <ModeloOpcoesPacotes>[];
  for (final item in valor) {
    if (item is! Map) continue;
    try {
      opcoes.add(ModeloOpcoesPacotes.fromMap(Map<String, dynamic>.from(item)));
    } catch (_) {
      continue;
    }
  }
  return opcoes;
}

List<Modelowordprodutos>? _produtos(Object? valor) {
  if (valor is! List) return null;
  final produtos = <Modelowordprodutos>[];
  for (final item in valor) {
    if (item is! Map) continue;
    try {
      produtos.add(Modelowordprodutos.fromMap(Map<String, dynamic>.from(item)));
    } catch (_) {
      continue;
    }
  }
  return produtos;
}

class ModeloOpcoesPacotes {
  static const idsEtapasVenda = {1, 4, 5, 6, 7, 8, 9, 11, 12, 13};
  final int id;
  final String titulo;
  final String? tituloEtapa;
  final String? descricaoEtapa;
  final int? ordemEtapa;
  final bool obrigatorio;
  final int? tipo;
  final int? limiteSelecao;
  final int? minimoSelecao;
  final String? idCategoriaOpcoes;
  final bool fluxoCombo;
  final bool fluxoKit;
  final bool fixoNoCombo;
  final List<ModeloDadosOpcoesPacotes>? dadosFixosCombo;
  List<ModeloDadosOpcoesPacotes>? dados;
  List<ModeloDadosOpcoesPacotes>? retirarAcompanhamentos;
  List<ModeloOpcoesPacotes>? opcoesPacote;
  List<Modelowordprodutos>? produtos;

  ModeloOpcoesPacotes({
    required this.id,
    required this.titulo,
    this.tituloEtapa,
    this.descricaoEtapa,
    this.ordemEtapa,
    required this.obrigatorio,
    this.tipo,
    this.limiteSelecao,
    this.minimoSelecao,
    this.idCategoriaOpcoes,
    this.fluxoCombo = false,
    this.fluxoKit = false,
    this.fixoNoCombo = false,
    this.dadosFixosCombo,
    this.opcoesPacote,
    required this.dados,
    this.retirarAcompanhamentos,
    this.produtos,
  });

  bool get ehCategoriaOpcoes => id == 13;
  bool get ehSabores => id == 11 && tipo != 7;
  int get minimoSabores => minimoSelecao ?? 1;
  int get maximoSabores => limiteSelecao ?? 1;
  String get regraSabores => minimoSabores == maximoSabores
      ? 'Escolha $minimoSabores ${minimoSabores == 1 ? 'sabor' : 'sabores'}'
      : 'Escolha de $minimoSabores a $maximoSabores sabores';
  bool get fluxoComposicao => id == 2 && (fluxoCombo || fluxoKit);
  String get tituloNaVenda => tituloExibido();

  String tituloExibido({Map<int, String>? titulosEtapas, String? padrao}) {
    if (tipo == 7) return padrao ?? titulo;
    final personalizado =
        (titulosEtapas == null ? tituloEtapa : titulosEtapas[id])?.trim();
    if (personalizado != null && personalizado.isNotEmpty) return personalizado;
    if (padrao == null && id == 1 && limiteCortesias > 1) {
      return 'Selecione até $limiteCortesias cortesias';
    }
    return padrao ?? titulo;
  }

  String? descricaoExibida({Map<int, String>? descricoesEtapas}) {
    if (tipo == 7) return null;
    final descricao =
        (descricoesEtapas == null ? descricaoEtapa : descricoesEtapas[id])
            ?.trim();
    return descricao != null && descricao.isNotEmpty ? descricao : null;
  }

  int get limiteOpcoes => limiteSelecao ?? 1;

  void registrarAcompanhamentosRetirados(
    Iterable<ModeloDadosOpcoesPacotes> disponiveis,
  ) {
    retirarAcompanhamentos = _acompanhamentosRetirados(disponiveis);
  }

  List<ModeloDadosOpcoesPacotes> _acompanhamentosRetirados(
    Iterable<ModeloDadosOpcoesPacotes> disponiveis,
  ) {
    final selecionados = (dados ?? [])
        .where((dado) => dado.estaSelecionado != false)
        .map((dado) => dado.id)
        .toSet();
    return [
      for (final item in disponiveis)
        if (!selecionados.contains(item.id))
          ModeloDadosOpcoesPacotes(id: item.id, nome: item.nome),
    ];
  }

  ModeloOpcoesPacotes paraExibicao({
    required bool retirar,
    Iterable<ModeloDadosOpcoesPacotes>? acompanhamentosDisponiveis,
  }) {
    if (id != 5) return this;
    final itens = dados ?? const <ModeloDadosOpcoesPacotes>[];
    if (!retirar && itens.every((dado) => dado.estaSelecionado != false)) {
      return this;
    }
    final retirados = retirar
        ? retirarAcompanhamentos ??
            _acompanhamentosRetirados(acompanhamentosDisponiveis ?? itens)
        : retirarAcompanhamentos;
    return ModeloOpcoesPacotes(
      id: id,
      titulo: titulo,
      tituloEtapa: tituloEtapa,
      descricaoEtapa: descricaoEtapa,
      ordemEtapa: ordemEtapa,
      obrigatorio: obrigatorio,
      tipo: tipo,
      retirarAcompanhamentos: retirados,
      dados: retirar
          ? [
              for (final item in retirados ?? const [])
                ModeloDadosOpcoesPacotes(
                  id: item.id,
                  nome: 'Retirar - ${item.nome}',
                  estaSelecionado: true,
                ),
            ]
          : itens.where((dado) => dado.estaSelecionado != false).toList(),
    );
  }

  int get limiteCortesias => dados?.firstOrNull?.limiteCortesia ?? 1;

  bool get exigeAdicional => id == 7 && (dados?.any((item) => item.quantMinima > 0) ?? false);

  // A lista final pode omitir um adicional obrigatório. Confira o catálogo completo.
  String? validarSelecao(List<ModeloDadosOpcoesPacotes> escolhas) {
    if (ehCategoriaOpcoes) return _validarQuantidadeOpcoes(escolhas.length);
    if (ehSabores) {
      if (escolhas.length < minimoSabores) return 'Selecione pelo menos $minimoSabores sabor(es).';
      if (escolhas.length > maximoSabores) return 'Selecione até $maximoSabores sabor(es).';
      if (escolhas.map((item) => item.id).toSet().length != escolhas.length) return 'Confira os sabores repetidos.';
      return null;
    }
    if (id != 1 && id != 7) return null;
    final porId = {for (final item in escolhas) item.id: item};
    if (porId.length != escolhas.length) return 'Confira as escolhas repetidas.';
    if (id == 1) {
      if (escolhas.length > limiteCortesias) return 'Selecione até $limiteCortesias cortesia(s).';
      if (escolhas.isEmpty) return null;
      if (escolhas.any((item) => (item.quantidade ?? 1) != 1)) return 'Confira as cortesias disponíveis.';
      // Percorre o catálogo uma vez, mesmo com muitas cortesias selecionadas.
      for (final item in dados ?? const []) {
        porId.remove(item.id);
        if (porId.isEmpty) return null;
      }
      return 'Confira as cortesias disponíveis.';
    }
    for (final item in dados ?? <ModeloDadosOpcoesPacotes>[]) {
      final escolha = porId.remove(item.id);
      final qtd = escolha == null ? 0 : escolha.quantidade ?? 1;
      if (qtd < item.quantMinima) return 'Selecione pelo menos ${item.quantMinima} de ${item.nome}.';
      if (item.quantMaxima > 0 && qtd > item.quantMaxima) return 'Selecione no máximo ${item.quantMaxima} de ${item.nome}.';
      if (escolha != null && qtd < 1) return 'Confira a quantidade de ${item.nome}.';
    }
    if (porId.isNotEmpty) return 'Confira os adicionais disponíveis.';
    return null;
  }

  String? alternarCortesia(List<ModeloDadosOpcoesPacotes> escolhas, ModeloDadosOpcoesPacotes item) {
    if (escolhas.any((dado) => dado.id == item.id)) {
      escolhas.removeWhere((dado) => dado.id == item.id);
      return null;
    }
    if (limiteCortesias == 1) escolhas.clear();
    if (escolhas.length >= limiteCortesias) return 'Selecione até $limiteCortesias cortesia(s).';
    escolhas.add(ModeloDadosOpcoesPacotes.fromMap({...item.toMap(), 'estaSelecionado': true}));
    return null;
  }

  String? validarOpcoes() {
    if (!ehCategoriaOpcoes) return null;
    return _validarQuantidadeOpcoes(dados?.length ?? 0);
  }

  String? _validarQuantidadeOpcoes(int quantidade) {
    if (obrigatorio && quantidade == 0) {
      return 'Selecione ao menos uma opção.';
    }
    if (limiteOpcoes > 0 && quantidade > limiteOpcoes) {
      return 'Selecione até $limiteOpcoes opções.';
    }
    return null;
  }

  // Opera somente na lista final. O catálogo e seus padrões não são alterados.
  String? alternarOpcao(ModeloDadosOpcoesPacotes item) {
    final selecionadas = dados ??= [];
    final existe = selecionadas.any((dado) => dado.id == item.id);
    if (existe) {
      if (limiteOpcoes != 1 || !obrigatorio) {
        selecionadas.removeWhere((dado) => dado.id == item.id);
      }
    } else {
      if (limiteOpcoes == 1) {
        selecionadas.clear();
      } else if (limiteOpcoes > 0 && selecionadas.length >= limiteOpcoes) {
        return 'Selecione até $limiteOpcoes opções.';
      }
      selecionadas.add(ModeloDadosOpcoesPacotes.fromMap(
          {...item.toMap(), 'quantidade': 1, 'estaSelecionado': true}));
    }
    return null;
  }

  Map<String, dynamic> toMap({bool paraImpressao = false}) {
    return <String, dynamic>{
      'id': id,
      'titulo': titulo,
      if (tituloEtapa != null) 'tituloEtapa': tituloEtapa,
      if (descricaoEtapa != null) 'descricaoEtapa': descricaoEtapa,
      if (ordemEtapa != null) 'ordemEtapa': ordemEtapa,
      'obrigatorio': obrigatorio,
      'tipo': tipo,
      if (limiteSelecao != null) 'limiteSelecao': limiteSelecao,
      if (minimoSelecao != null) 'minimoSelecao': minimoSelecao,
      if (idCategoriaOpcoes != null) 'idCategoriaOpcoes': idCategoriaOpcoes,
      if (fluxoCombo) 'fluxoCombo': true,
      if (fluxoKit) 'fluxoKit': true,
      if (fixoNoCombo) 'fixoNoCombo': true,
      if (dadosFixosCombo != null)
        'dadosFixosCombo':
            dadosFixosCombo!.map((dado) => dado.toMap()).toList(),
      'opcoesPacote': opcoesPacote
          ?.map((x) => x.toMap(paraImpressao: paraImpressao)).toList(),
      'dados': dados?.map((x) => x.toMap()).toList(),
      if (retirarAcompanhamentos != null)
        'retirarAcompanhamentos': [
          for (final item in retirarAcompanhamentos!)
            {'id': item.id, 'nome': item.nome},
        ],
      'produtos': produtos
          ?.map((x) => x.toMap(paraImpressao: paraImpressao)).toList(),
    };
  }

  factory ModeloOpcoesPacotes.fromMap(Map<String, dynamic> map) {
    final id = _inteiro(map['id']);
    final dados = _dados(map['dados']);
    final ordem = _inteiro(map['ordemEtapa'], -1);
    final tituloEtapa = map['tituloEtapa'] is String
        ? (map['tituloEtapa'] as String).trim()
        : '';
    return ModeloOpcoesPacotes(
      id: id,
      ordemEtapa: idsEtapasVenda.contains(id) && ordem >= 0 && ordem < 10
          ? ordem
          : null,
      tituloEtapa: tituloEtapa.isEmpty ? null : tituloEtapa,
      descricaoEtapa: switch (map['descricaoEtapa']) {
        String texto when texto.trim().isNotEmpty => texto.trim(),
        _ => null,
      },
      minimoSelecao: map['minimoSelecao'] == null ? null : _inteiro(map['minimoSelecao']),
      limiteSelecao:
          map['limiteSelecao'] == null ? null : _inteiro(map['limiteSelecao']),
      idCategoriaOpcoes: map['idCategoriaOpcoes']?.toString(),
      fluxoCombo: _booleano(map['fluxoCombo']),
      fluxoKit: _booleano(map['fluxoKit']),
      fixoNoCombo: _booleano(map['fixoNoCombo']),
      dadosFixosCombo: _dados(map['dadosFixosCombo']),
      titulo: map['titulo']?.toString() ?? '',
      obrigatorio: _booleano(map['obrigatorio']),
      tipo: map['tipo'] == null ? null : _inteiro(map['tipo']),
      dados: const {1, 4, 5, 6, 7, 8, 11, 13}.contains(id)
          ? _ordenarVinculos(dados)
          : dados,
      opcoesPacote: _opcoes(map['opcoesPacote']),
      retirarAcompanhamentos: _dados(map['retirarAcompanhamentos']),
      produtos: _produtos(map['produtos']),
    );
  }

  static List<ModeloDadosOpcoesPacotes>? _ordenarVinculos(
      List<ModeloDadosOpcoesPacotes>? dados) {
    if (dados == null) return null;
    final itens = dados.indexed.toList()
      ..sort((a, b) {
        final ordemA = a.$2.ordem > 0 ? a.$2.ordem : 0x7fffffff;
        final ordemB = b.$2.ordem > 0 ? b.$2.ordem : 0x7fffffff;
        final comparacao = ordemA.compareTo(ordemB);
        return comparacao != 0 ? comparacao : a.$1.compareTo(b.$1);
      });
    return itens.map((item) => item.$2).toList();
  }

  String toJson() => json.encode(toMap());

  factory ModeloOpcoesPacotes.fromJson(String source) =>
      ModeloOpcoesPacotes.fromMap(json.decode(source) as Map<String, dynamic>);
}
