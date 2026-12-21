import 'package:flutter_test/flutter_test.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_opcoes_pacotes.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_dados_opcoes_pacotes.dart';

ModeloOpcoesPacotes grupo(int limite, {bool obrigatorio = false}) =>
    ModeloOpcoesPacotes(
        id: 13,
        tipo: 9,
        titulo: 'Opções',
        obrigatorio: obrigatorio,
        limiteSelecao: limite,
        idCategoriaOpcoes: '1',
        dados: []);
ModeloDadosOpcoesPacotes opcao(int id) => ModeloDadosOpcoesPacotes(
    id: '$id',
    nome: 'Opção $id',
    valor: '$id.00',
    quantidade: 7,
    estaSelecionado: false);
void main() {
  test('sabores herdam os limites entre duas e três escolhas', () {
    final grupo = ModeloOpcoesPacotes.fromMap({
      'id': 11, 'tipo': 2, 'titulo': 'Sabores', 'obrigatorio': true,
      'minimoSelecao': 2, 'limiteSelecao': 3,
      'dados': [
        for (var i = 1; i <= 4; i++) {'id': '$i', 'nome': 'Sabor $i', 'valor': '1.00'},
      ],
    });
    final reaberto = ModeloOpcoesPacotes.fromMap(grupo.toMap());
    final dados = reaberto.dados!;
    expect(reaberto.validarSelecao(dados.take(1).toList()), isNotNull);
    expect(reaberto.validarSelecao(dados.take(2).toList()), isNull);
    expect(reaberto.validarSelecao(dados.take(3).toList()), isNull);
    expect(reaberto.validarSelecao(dados), isNotNull);
    expect(reaberto.validarSelecao([dados.first, dados.first]), isNotNull);

    final legado = ModeloOpcoesPacotes.fromMap({'id': 11, 'tipo': 1, 'titulo': 'Sabores', 'obrigatorio': true, 'dados': []});
    expect(legado.minimoSabores, 1);
    expect(legado.maximoSabores, 1);
    expect(legado.validarSelecao(dados.take(1).toList()), isNull);
  });
  test('o texto e os botões acompanham mudanças no limite do Morango', () {
    for (final maximo in [1, 3]) {
      final grupo = ModeloOpcoesPacotes.fromMap({
        'id': 7, 'tipo': 3, 'titulo': 'Adicionais', 'obrigatorio': false,
        'dados': [
          {'id': '4', 'nome': 'Morango', 'quantMinima': 0, 'quantMaxima': maximo, 'quantidade': 1},
        ],
      });
      final item = ModeloOpcoesPacotes.fromJson(grupo.toJson()).dados!.single;
      expect(item.regraAdicional, 'Opcional · Até $maximo');
      expect(grupo.validarSelecao([]), isNull);
      for (var n = 1; n <= 4; n++) {
        item.quantidade = n;
        expect(item.podeAumentar(n), n < maximo);
        expect(grupo.validarSelecao([item]) == null, n <= maximo);
      }
    }
  });

  test('a categoria de cortesia pode passar de duas para cinco escolhas', () {
    for (final maximo in [2, 5]) {
      final grupo = ModeloOpcoesPacotes.fromMap({
        'id': 1, 'tipo': 6, 'titulo': 'Cortesias', 'obrigatorio': false,
        'dados': [
          for (var n = 1; n <= 6; n++) {'id': '$n', 'nome': 'Cortesia $n', 'quantimaximaselecao': '$maximo'},
        ],
      });
      final selecionadas = grupo.dados!.take(0).toList();
      for (final item in grupo.dados!) {
        grupo.alternarCortesia(selecionadas, item);
      }
      expect(selecionadas.length, maximo);
      expect(grupo.validarSelecao(selecionadas), isNull);
      expect(grupo.validarSelecao(grupo.dados!), isNotNull);
      expect(grupo.alternarCortesia(selecionadas, grupo.dados!.first), isNull);
      expect(grupo.alternarCortesia(selecionadas, grupo.dados!.last), isNull);
    }
  });

  test('adicionais opcionais têm limites independentes e preservam o vínculo', () {
    final catalogo = ModeloOpcoesPacotes.fromMap({
      'id': 7, 'tipo': 3, 'titulo': 'Adicionais', 'obrigatorio': false,
      'dados': [
        {'id': '8', 'nome': 'Alface', 'quantMinima': 0, 'quantMaxima': 1, 'quantidade': 1},
        {'id': '4', 'nome': 'Bacon', 'quant_minima': '0', 'quant_maxima': '1', 'quantidade': 1},
      ]
    });
    final g = ModeloOpcoesPacotes.fromJson(catalogo.toJson());
    final itens = g.dados!;
    expect(g.validarSelecao([]), isNull);
    expect(g.validarSelecao(itens), isNull);
    expect(itens.first.podeAumentar(1), isFalse);
    expect(g.validarSelecao([itens.first, itens.first]), isNotNull);
    itens.first.quantidade = 2;
    expect(g.validarSelecao(itens), contains('Alface'));
  });

  test('mínimo positivo exige o adicional mesmo omitido, por unidade do produto', () {
    final item = ModeloDadosOpcoesPacotes(id: '4', nome: 'Bacon', quantMinima: 2, quantMaxima: 3);
    final g = ModeloOpcoesPacotes(id: 7, tipo: 3, titulo: 'Adicionais', obrigatorio: false, dados: [item]);
    expect(g.exigeAdicional, isTrue);
    expect(g.validarSelecao([]), contains('Bacon'));
    expect(item.quantidadeInicial, 2);
    for (final n in [1, 2, 3, 4]) {
      item.quantidade = n;
      expect(g.validarSelecao([item]) == null, n == 2 || n == 3);
    }
  });

  test('cortesias opcionais permitem duas, recusam a terceira e permitem troca', () {
    final itens = [for (var i = 1; i <= 3; i++) ModeloDadosOpcoesPacotes(id: '$i', nome: 'Cortesia $i', quantimaximaselecao: '2')];
    final g = ModeloOpcoesPacotes(id: 1, tipo: 6, titulo: 'Selecione uma Cortesia', obrigatorio: false, dados: itens);
    expect(g.tituloNaVenda, 'Selecione até 2 cortesias');
    expect(g.validarSelecao([opcao(99)]), isNotNull);
    final escolhas = <ModeloDadosOpcoesPacotes>[];
    expect(g.validarSelecao(escolhas), isNull);
    expect(g.alternarCortesia(escolhas, itens[0]), isNull);
    expect(g.alternarCortesia(escolhas, itens[1]), isNull);
    expect(g.alternarCortesia(escolhas, itens[2]), isNotNull);
    expect(g.validarSelecao(itens), isNotNull);
    g.alternarCortesia(escolhas, itens[0]);
    expect(g.alternarCortesia(escolhas, itens[2]), isNull);
    expect(escolhas.map((e) => e.id), ['2', '3']);
  });

  test('categoria obrigatória até quatro aceita uma, duas, três ou quatro opções', () {
    final g = grupo(4, obrigatorio: true);
    expect(g.validarSelecao([]), isNotNull);
    for (var i = 1; i <= 4; i++) {
      expect(g.alternarOpcao(opcao(i)), isNull);
      expect(g.validarSelecao(g.dados!), isNull);
    }
    expect(g.alternarOpcao(opcao(5)), isNotNull);
    expect(g.dados, hasLength(4));
  });
  test(
      'escolha única substitui a anterior e obrigatório conserva a escolha atual',
      () {
    final g = grupo(1, obrigatorio: true);
    expect(g.validarOpcoes(), isNotNull);
    g.alternarOpcao(opcao(1));
    g.alternarOpcao(opcao(2));
    expect(g.dados!.map((d) => d.id), ['2']);
    g.alternarOpcao(opcao(2));
    expect(g.dados!.single.quantidade, 1);
    expect(g.dados!.single.estaSelecionado, isTrue);
    expect(g.validarOpcoes(), isNull);
  });
  for (final limite in [2, 3, 4]) {
    test('limite $limite permite remover e substituir sem exceder a categoria',
        () {
      final g = grupo(limite);
      for (var i = 1; i <= limite; i++) {
        expect(g.alternarOpcao(opcao(i)), isNull);
      }
      expect(g.alternarOpcao(opcao(6)), isNotNull);
      expect(g.dados!, hasLength(limite));
      g.alternarOpcao(opcao(1));
      expect(g.alternarOpcao(opcao(6)), isNull);
      expect(g.dados!.map((d) => d.id), contains('6'));
    });
  }
  test('Livre não limita e reabrir preserva regras e escolhas', () {
    final g = grupo(0, obrigatorio: true);
    for (var i = 1; i <= 9; i++) {
      g.alternarOpcao(opcao(i));
    }
    final copia = ModeloOpcoesPacotes.fromJson(g.toJson());
    expect(copia.limiteOpcoes, 0);
    expect(copia.idCategoriaOpcoes, '1');
    expect(copia.dados, hasLength(9));
    expect(copia.validarOpcoes(), isNull);
    expect(copia.toMap(), g.toMap());
  });
  test(
      'grupo opcional pode ficar vazio e dados legados não recebem novas regras',
      () {
    final g = grupo(1);
    g.alternarOpcao(opcao(1));
    g.alternarOpcao(opcao(1));
    expect(g.dados, isEmpty);
    expect(g.validarOpcoes(), isNull);
    final legado = ModeloOpcoesPacotes.fromMap(
        {'id': 5, 'titulo': 'Acompanhamentos', 'dados': []});
    expect(legado.toMap().containsKey('limiteSelecao'), isFalse);
    expect(legado.ehCategoriaOpcoes, isFalse);
  });
}
