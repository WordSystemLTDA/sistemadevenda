import 'dart:convert';

import 'package:app/src/essencial/api/socket/server.dart';
import 'package:app/src/essencial/provedores/usuario/usuario_modelo.dart';
import 'package:app/src/essencial/provedores/usuario/usuario_provedor.dart';
import 'package:app/src/essencial/servicos/modelos/modelo_config_bigchef.dart';
import 'package:app/src/essencial/utils/dados_impressao_preparo.dart';
import 'package:app/src/essencial/utils/impressao.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_dados_opcoes_pacotes.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_destino_impressao.dart';
import 'package:app/src/modulos/cardapio/modelos/montagem_ingrediente_cardapio.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_opcoes_pacotes.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_produto.dart';
import 'package:app/src/modulos/cardapio/modelos/observacao_produto.dart';
import 'package:app/src/modulos/cardapio/paginas/pagina_cardapio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:flutter_test/flutter_test.dart';

Modelowordprodutos produto({
  String id = '100',
  String nome = 'Porcao inteira',
  String codigo = '003',
  String imprimirCodigo = 'Sim',
  String? computador,
}) =>
    Modelowordprodutos(
      id: id,
      nome: nome,
      codigo: codigo,
      imprimirCodigoProdutoPreparo: imprimirCodigo,
      estoque: '0',
      tamanho: '',
      foto: '',
      ativo: 'Sim',
      descricao: '',
      valorVenda: '50',
      categoria: '34',
      nomeCategoria: 'Porcoes',
      habilTipo: '',
      ingredientes: [],
      quantidade: 1,
      destinoDeImpressao: computador == null
          ? null
          : ModeloDestinoImpressao(
              nome: computador,
              nomeDaImpressora: 'Impressora',
              tamanhoDoPapel: '48',
              nomedopc: computador,
            ),
    );

ModeloOpcoesPacotes saboresPizza() => ModeloOpcoesPacotes(
      id: 10,
      titulo: 'Sabores Pizza (2)',
      obrigatorio: false,
      dados: [
        ModeloDadosOpcoesPacotes(
          id: '101',
          nome: 'Calabresa',
          codigo: '7',
          imprimirCodigoProdutoPreparo: 'Sim',
          quantimaximaselecao: '1/2',
          valor: '25',
        ),
        ModeloDadosOpcoesPacotes(
          id: '102',
          nome: 'Chocolate',
          codigo: '28',
          quantimaximaselecao: '1/2',
          valor: '30',
        ),
      ],
    );

ModeloOpcoesPacotes bordas(List<String> nomes) => ModeloOpcoesPacotes(
      id: 6,
      titulo: 'Selecione as Bordas',
      obrigatorio: false,
      dados: nomes.indexed
          .map((borda) => ModeloDadosOpcoesPacotes(
                id: borda.$1.toString(),
                nome: borda.$2,
                valor: '0',
              ))
          .toList(),
    );

ModeloOpcoesPacotes adicionais(List<String> nomes) => ModeloOpcoesPacotes(
      id: 7,
      titulo: 'Selecione os Adicionais',
      obrigatorio: false,
      dados: nomes.indexed
          .map((adicional) => ModeloDadosOpcoesPacotes(
                id: adicional.$1.toString(),
                nome: adicional.$2,
                valor: '0',
                quantidade: 1,
              ))
          .toList(),
    );

class ServidorTeste extends Fake implements Server {
  final mensagens = <Map<String, dynamic>>[];

  @override
  Future<void> enviarImpressoes(List<String> mensagens) async {
    for (final mensagem in mensagens) {
      write(mensagem);
    }
  }

  @override
  bool write(String message) {
    mensagens.add(jsonDecode(message) as Map<String, dynamic>);
    return true;
  }
}

class ModuloImpressaoTeste extends Module {
  ModuloImpressaoTeste(this.servidor, {this.usuario});

  final Server servidor;
  final UsuarioProvedor? usuario;

  @override
  void binds(Injector i) {
    i.addInstance<Server>(servidor);
    i.addInstance<UsuarioProvedor>(usuario ??
        (UsuarioProvedor()
          ..setUsuario(
              UsuarioModelo(id: '1', empresa: '31', nome: 'Vendedor'))));
  }
}

void main() {
  test('carrinho exibe a retirada sem alterar escolhas e preço', () {
    final marcado = ModeloDadosOpcoesPacotes(id: '1', nome: 'Banana', valor: '2');
    final desmarcado = ModeloDadosOpcoesPacotes(id: '2', nome: 'Bombom');
    final grupo = ModeloOpcoesPacotes(
      id: 5, titulo: 'Acompanhamentos', obrigatorio: false, dados: [marcado],
    )..registrarAcompanhamentosRetirados([marcado, desmarcado]);
    final config = ModeloConfigBigchef.fromMap({'tipo_impressao_acompanhamento': 'retirar'});
    final exibicao = grupo.paraExibicao(retirar: config.imprimirAcompanhamentosRetirados);
    expect(exibicao.dados!.single.nome, 'Retirar - Bombom');
    expect(grupo.dados!.single.nome, 'Banana');
    expect(grupo.dados!.single.valor, '2');
  });

  test('imprime codigo somente para categoria habilitada', () {
    expect(DadosImpressaoPreparo.produto(produto())['nome'],
        '003 - Porcao inteira');
    expect(
        DadosImpressaoPreparo.produto(produto(imprimirCodigo: 'Não'))['nome'],
        'Porcao inteira');
    expect(DadosImpressaoPreparo.produto(produto(codigo: '  '))['nome'],
        'Porcao inteira');
  });

  test('JSON antigo sem configuracao mantem impressao sem codigo', () {
    final dados = produto().toMap()..remove('imprimirCodigoProdutoPreparo');
    final antigo = Modelowordprodutos.fromMap(dados);
    expect(antigo.imprimirCodigoProdutoPreparo, 'Não');
    expect(DadosImpressaoPreparo.produto(antigo)['nome'], antigo.nome);

    final sabor =
        ModeloDadosOpcoesPacotes.fromMap({'id': '1', 'nome': 'Queijo'});
    expect(sabor.imprimirCodigoProdutoPreparo, 'Não');
  });

  test('le configuracao de codigo pelo nome da coluna do banco', () {
    final dadosProduto = produto().toMap()
      ..remove('imprimirCodigoProdutoPreparo')
      ..['imprimir_codigo_produto_preparo'] = 'Sim';
    final produtoRecuperado = Modelowordprodutos.fromMap(dadosProduto);
    expect(produtoRecuperado.imprimirCodigoProdutoPreparo, 'Sim');

    final sabor = ModeloDadosOpcoesPacotes.fromMap({
      'id': '1',
      'nome': 'Queijo',
      'codigo': '7',
      'imprimir_codigo_produto_preparo': 'Sim',
    });
    expect(sabor.imprimirCodigoProdutoPreparo, 'Sim');
  });

  test('preserva configuracao e codigo dos sabores ao serializar o carrinho',
      () {
    final pizza = produto(nome: 'Pizza')
      ..opcoesPacotesListaFinal = [saboresPizza()];
    final recuperado = Modelowordprodutos.fromJson(pizza.toJson());
    expect(recuperado.imprimirCodigoProdutoPreparo, 'Sim');
    final sabores = recuperado.opcoesPacotesListaFinal!.single.dados!;
    expect(sabores.first.codigo, '7');
    expect(sabores.first.imprimirCodigoProdutoPreparo, 'Sim');
    expect(sabores.last.imprimirCodigoProdutoPreparo, 'Não');
  });

  for (final usarListaFinal in [true, false]) {
    test(
        'pizza respeita cada categoria dos sabores, lista final=$usarListaFinal',
        () {
      final pizza = produto(nome: 'Pizza');
      if (usarListaFinal) {
        pizza.opcoesPacotesListaFinal = [saboresPizza()];
      } else {
        pizza.opcoesPacotes = [saboresPizza()];
      }
      final dados = DadosImpressaoPreparo.produto(pizza);
      expect(dados['nome'], 'Pizza');
      final opcoes =
          dados[usarListaFinal ? 'opcoesPacotesListaFinal' : 'opcoesPacotes']
              as List;
      final sabores = opcoes.single['dados'] as List;
      expect(sabores.first['nome'], '7 - (1/2) Calabresa');
      expect(sabores.last['nome'], '(1/2) Chocolate');
      expect(sabores.first['quantimaximaselecao'], isNull);
      expect(sabores.first['valor'], '25');
    });
  }

  test('permissao global imprime codigo de todos os sabores da pizza', () {
    final pizza = produto(nome: 'Pizza', imprimirCodigo: 'Não')
      ..habilTipo = 'Pizza'
      ..opcoesPacotesListaFinal = [saboresPizza()];

    final dados = DadosImpressaoPreparo.produto(
      pizza,
      imprimirCodigoSaboresPizza: true,
    );
    final opcoes = dados['opcoesPacotesListaFinal'] as List;
    final sabores = opcoes.single['dados'] as List;

    expect(sabores.map((sabor) => sabor['nome']), [
      '7 - (1/2) Calabresa',
      '28 - (1/2) Chocolate',
    ]);
    expect(
      DadosImpressaoPreparo.produto(
        produto(imprimirCodigo: 'Não'),
        imprimirCodigoSaboresPizza: true,
      )['nome'],
      'Porcao inteira',
    );
  });

  test('configuracao global de codigo aceita camelCase e snake_case', () {
    expect(
      ModeloConfigBigchef.fromMap({
        'imprimircodigoprodutopreparo': 'Sim',
      }).imprimeCodigoSaboresPizza,
      isTrue,
    );
    expect(
      ModeloConfigBigchef.fromMap({
        'imprimir_codigo_produto_preparo': 'Sim',
      }).imprimeCodigoSaboresPizza,
      isTrue,
    );
  });

  test('bordas da pizza imprimem titulo curto e proporcao de cada sabor', () {
    final pizza = produto(nome: 'Pizza')
      ..opcoesPacotesListaFinal = [
        bordas(['Cheddar', 'Doce de Leite']),
      ];
    final dados = DadosImpressaoPreparo.produto(pizza);
    final opcoes = dados['opcoesPacotesListaFinal'] as List;
    expect(opcoes.single['titulo'], 'Bordas (2)');
    final dadosBordas = opcoes.single['dados'] as List;
    expect(
      dadosBordas.map((borda) => borda['nome']),
      ['(1/2) Cheddar', '(1/2) Doce de Leite'],
    );
  });

  test('reimpressao nao transforma duas bordas rateadas em meia borda', () {
    final pizza = produto(nome: 'Pizza')
      ..opcoesPacotesListaFinal = [
        ModeloOpcoesPacotes(
          id: 6,
          titulo: 'Selecione as Bordas',
          obrigatorio: false,
          dados: [
            ModeloDadosOpcoesPacotes(
              id: '1',
              nome: 'Cheddar',
              valor: '6.00',
              valorOriginal: '12.00',
              somenteMetadeBorda: true,
            ),
            ModeloDadosOpcoesPacotes(
              id: '2',
              nome: 'Catupiry',
              valor: '6.00',
              valorOriginal: '12.00',
              somenteMetadeBorda: true,
            ),
          ],
        ),
      ];

    final dados = DadosImpressaoPreparo.produto(
      pizza,
      modeloValorBorda: 'media',
    );
    final opcao = (dados['opcoesPacotesListaFinal'] as List).single as Map;
    final bordas = opcao['dados'] as List;

    expect(opcao['titulo'], 'Bordas (2)');
    expect(
      bordas.map((borda) => borda['nome']),
      ['(1/2) Cheddar', '(1/2) Catupiry'],
    );
    expect(
      bordas.any((borda) => borda['somenteMetadeBorda'] == true),
      isFalse,
    );
  });

  test('bordas marcadas imprimem somente o que foi pedido', () {
    final bordasCatalogo = List.generate(
      14,
      (index) => ModeloDadosOpcoesPacotes(
        id: '${index + 1}',
        nome: index == 5 ? 'Catupiry' : 'Borda ${index + 1}',
        valor: '0',
        estaSelecionado: index == 5,
      ),
    );
    final pizza = produto(nome: 'Pizza')
      ..opcoesPacotesListaFinal = [
        ModeloOpcoesPacotes(
          id: 6,
          titulo: 'Selecione as Bordas',
          obrigatorio: false,
          dados: bordasCatalogo,
        ),
      ];

    final dados = DadosImpressaoPreparo.produto(pizza);
    final opcoes = dados['opcoesPacotesListaFinal'] as List;
    final grupoBordas = opcoes.single as Map;
    final dadosBordas = grupoBordas['dados'] as List;

    expect(grupoBordas['titulo'], 'Bordas (1)');
    expect(dadosBordas, hasLength(1));
    expect(dadosBordas.single['nome'], '(1) Catupiry');
    expect(jsonEncode(dados), isNot(contains('Borda 14')));
    expect(jsonEncode(dados), isNot(contains('(1/14)')));
  });

  test('adicionais imprimem titulo curto', () {
    final pizza = produto(nome: 'Pizza')
      ..opcoesPacotesListaFinal = [
        adicionais(['Milho', 'Ervilha']),
      ];
    final dados = DadosImpressaoPreparo.produto(pizza);
    final opcoes = dados['opcoesPacotesListaFinal'] as List;
    expect(opcoes.single['titulo'], 'Adicionais');
  });

  test('observacao da pizza nao vira montagem de cardapio no preparo', () {
    final pizza = produto(nome: 'Pizza')
      ..observacao = ''
      ..opcoesPacotesListaFinal = [
        saboresPizza(),
        bordas(['Cheddar', 'Catupiry']),
        adicionais(['Milho', 'Ervilha']),
        montarGrupoObservacaoProduto('Bruno Masson e ruim'),
      ];

    final dados = DadosImpressaoPreparo.produto(pizza);
    final opcoes = dados['opcoesPacotesListaFinal'] as List;
    final json = jsonEncode(dados);

    expect(dados['observacao'], 'Bruno Masson e ruim');
    expect(opcoes.map((opcao) => (opcao as Map)['id']), [10, 6, 7]);
    expect(json, contains('Sabores Pizza (2)'));
    expect(json, contains('Bordas (2)'));
    expect(json, contains('Adicionais'));
    expect(json, isNot(contains('Observação')));
    expect(json, isNot(contains('Ingredientes do Cardápio')));
    expect(json, isNot(contains('MONTAGEM POR UNIDADE')));
  });

  test('categoria cardapio continua separada da observacao no preparo', () {
    final almoco = produto(nome: 'Almoco Livre')
      ..observacao = 'Talher descartavel'
      ..opcoesPacotesListaFinal = [
        ModeloOpcoesPacotes(
          id: 12,
          titulo: 'Ingredientes do Cardápio',
          tipo: 8,
          obrigatorio: false,
          dados: [
            ModeloDadosOpcoesPacotes(
              id: '1',
              nome: 'Arroz',
              idCategoriaCardapio: '9',
              montagemCardapio: const MontagemIngredienteCardapio(
                nomeOriginal: 'Arroz',
                acao: AcaoIngredienteCardapio.normal,
              ),
            ),
            ModeloDadosOpcoesPacotes(
              id: '2',
              nome: 'Feijao',
              valor: '5.00',
              idCategoriaCardapio: '9',
              montagemCardapio: const MontagemIngredienteCardapio(
                nomeOriginal: 'Feijao',
                acao: AcaoIngredienteCardapio.pouco,
                separado: true,
                valorEmbalagemSeparada: '5.00',
              ),
            ),
          ],
        ),
        ModeloOpcoesPacotes(
          id: 7,
          titulo: 'Selecione os Adicionais',
          tipo: 3,
          obrigatorio: false,
          dados: [
            ModeloDadosOpcoesPacotes(
              id: '3',
              nome: 'Ovo',
              valor: '1.00',
              quantidade: 1,
            ),
          ],
        ),
        montarGrupoObservacaoProduto('Talher descartavel'),
      ];

    final dados = DadosImpressaoPreparo.produto(almoco);
    final opcoes = dados['opcoesPacotesListaFinal'] as List;
    final montagem = opcoes.first as Map;

    expect(dados['observacao'], 'Talher descartavel');
    expect(opcoes, hasLength(2));
    expect(montagem['id'], 12);
    expect(montagem['tipo'], 8);
    expect(montagem['titulo'], 'Cardápio');
    expect((opcoes.last as Map)['titulo'], 'Adicionais');
    final ingredientes = montagem['dados'] as List;
    expect(ingredientes, hasLength(1));
    expect(ingredientes.single['nome'], 'Pouco - Feijao - Embalar Separado');
    expect(ingredientes.single['montagemCardapio']['acao'], 'pouco');
    expect(ingredientes.single['montagemCardapio']['separado'], isTrue);
    expect(
      ingredientes.single['montagemCardapio']['valorEmbalagemSeparada'],
      '5.00',
    );
    expect(
      opcoes.where((opcao) => (opcao as Map)['titulo'] == 'Embalar Separado'),
      isEmpty,
    );
    expect(jsonEncode(dados), isNot(contains('Arroz')));
  });

  test('preparo escreve sem pouco e mais nos ingredientes do cardapio', () {
    final almoco = produto(nome: 'Almoco Livre')
      ..opcoesPacotesListaFinal = [
        ModeloOpcoesPacotes(
          id: 12,
          titulo: 'Ingredientes do Cardápio',
          tipo: 8,
          obrigatorio: false,
          dados: [
            for (final (id, nome, acao) in [
              ('1', 'Arroz', AcaoIngredienteCardapio.sem),
              ('2', 'Feijao', AcaoIngredienteCardapio.pouco),
              ('3', 'Carne', AcaoIngredienteCardapio.mais),
            ])
              ModeloDadosOpcoesPacotes(
                id: id,
                nome: nome,
                idCategoriaCardapio: '9',
                montagemCardapio: MontagemIngredienteCardapio(
                  nomeOriginal: nome,
                  acao: acao,
                ),
              ),
          ],
        ),
      ];

    final antes = jsonEncode(almoco.toMap());
    final dados = DadosImpressaoPreparo.produto(almoco);
    final grupo = (dados['opcoesPacotesListaFinal'] as List).single as Map;
    final nomes =
        (grupo['dados'] as List).map((item) => (item as Map)['nome']).toList();

    expect(nomes, ['Sem   - Arroz', 'Pouco - Feijao', 'Mais  - Carne']);
    expect(jsonEncode(almoco.toMap()), antes);
    final reaberto = Modelowordprodutos.fromMap(jsonDecode(jsonEncode(dados)));
    expect(
      reaberto.opcoesPacotesListaFinal!.single.dados!
          .map((item) => item.montagemCardapio!.nomeOriginal),
      ['Arroz', 'Feijao', 'Carne'],
    );
  });

  test('texto de impressao conserva troca e separado sem mudar descricao salva',
      () {
    const montagem = MontagemIngredienteCardapio(
      nomeOriginal: 'Bife',
      acao: AcaoIngredienteCardapio.trocar,
      destinoNome: 'Ovo Frito',
      quantidadeTroca: 2,
      separado: true,
    );
    expect(montagem.descricaoImpressao,
        'Trocar - Bife por 2x Ovo Frito - Embalar Separado');
    expect(montagem.descricao, 'TROCAR Bife POR 2x Ovo Frito (SEPARADO)');
    expect(
        montagem.copyWith(acao: AcaoIngredienteCardapio.sem).descricaoImpressao,
        'Sem   - Bife');
    expect(
      montagem
          .copyWith(acao: AcaoIngredienteCardapio.normal)
          .descricaoImpressao,
      'Bife - Embalar Separado',
    );
  });

  test('preparo omite grupo de cardapio quando tudo esta normal', () {
    final almoco = produto(nome: 'Almoco Livre')
      ..opcoesPacotesListaFinal = [
        ModeloOpcoesPacotes(
          id: 12,
          titulo: 'Ingredientes do Cardápio',
          tipo: 8,
          obrigatorio: false,
          dados: [
            ModeloDadosOpcoesPacotes(
              id: '1',
              nome: 'Arroz',
              idCategoriaCardapio: '9',
              montagemCardapio: const MontagemIngredienteCardapio(
                nomeOriginal: 'Arroz',
              ),
            ),
          ],
        ),
      ];

    final dados = DadosImpressaoPreparo.produto(almoco);

    expect(dados['opcoesPacotesListaFinal'], isEmpty);
    expect(jsonEncode(dados), isNot(contains('Ingredientes do Cardápio')));
  });

  test('preparo preserva alteracao legada do cardapio apos recarregar API', () {
    final almoco = produto(nome: 'Almoco Livre')
      ..opcoesPacotesListaFinal = [
        ModeloOpcoesPacotes(
          id: 12,
          titulo: 'Ingredientes do Cardápio',
          obrigatorio: false,
          dados: [
            ModeloDadosOpcoesPacotes(id: '1', nome: 'Arroz', valor: '0'),
            ModeloDadosOpcoesPacotes(
              id: '2',
              nome: 'SEM Feijão',
              valor: '0',
            ),
          ],
        ),
      ];

    final dados = DadosImpressaoPreparo.produto(almoco);
    final opcoes = dados['opcoesPacotesListaFinal'] as List;
    final ingredientes = (opcoes.single as Map)['dados'] as List;

    expect(ingredientes, hasLength(1));
    expect(ingredientes.single['nome'], 'Sem   - Feijão');
    expect(ingredientes.single['montagemCardapio']['nomeOriginal'], 'Feijão');
    expect(ingredientes.single['montagemCardapio']['acao'], 'sem');
    expect(jsonEncode(dados), isNot(contains('Arroz')));
  });

  test('comprovante usa lista final e nao envia catalogo marcado', () {
    final catalogo = adicionais(['Milho', 'Bacon']);
    catalogo.dados!.last.estaSelecionado = true;
    final pizza = produto(nome: 'Pizza')
      ..opcoesPacotes = [catalogo]
      ..opcoesPacotesListaFinal = [
        adicionais(['Milho']),
      ];
    final dados = DadosImpressaoPreparo.produto(pizza);
    final json = jsonEncode(dados);

    expect(dados['opcoesPacotes'], isNull);
    expect(json, contains('Milho'));
    expect(json, isNot(contains('Bacon')));
  });

  test('borda unica imprime como inteira e nao duplica proporcao', () {
    final pizza = produto(nome: 'Pizza')
      ..opcoesPacotesListaFinal = [
        bordas(['Cheddar']),
      ];
    final primeira = DadosImpressaoPreparo.produto(pizza);
    final segunda =
        DadosImpressaoPreparo.produto(Modelowordprodutos.fromMap(primeira));
    final borda =
        ((segunda['opcoesPacotesListaFinal'] as List).single['dados'] as List)
            .single;
    expect(borda['nome'], '(1) Cheddar');
  });

  test('borda em meia pizza imprime indicacao clara para preparo', () {
    final pizza = produto(nome: 'Pizza')
      ..opcoesPacotesListaFinal = [
        ModeloOpcoesPacotes(
          id: 6,
          titulo: 'Selecione as Bordas',
          obrigatorio: false,
          dados: [
            ModeloDadosOpcoesPacotes(
              id: '1',
              nome: 'Chocolate',
              valor: '2.50',
              valorOriginal: '5.00',
              somenteMetadeBorda: true,
            ),
          ],
        ),
      ];
    final dados = DadosImpressaoPreparo.produto(pizza);
    final opcao = (dados['opcoesPacotesListaFinal'] as List).single;
    final borda = (opcao['dados'] as List).single;

    expect(opcao['titulo'], 'Bordas - MEIA PIZZA (1)');
    expect(borda['nome'], 'MEIA BORDA - (1/2) Chocolate');
    expect(borda['somenteMetadeBorda'], isTrue);
  });

  test('duas bordas em meia pizza imprimem meio e cada sabor como um quarto',
      () {
    final pizza = produto(nome: 'Pizza')
      ..opcoesPacotesListaFinal = [
        ModeloOpcoesPacotes(
          id: 6,
          titulo: 'Selecione as Bordas',
          obrigatorio: false,
          dados: [
            ModeloDadosOpcoesPacotes(
              id: '1',
              nome: 'Chocolate',
              somenteMetadeBorda: true,
            ),
            ModeloDadosOpcoesPacotes(
              id: '2',
              nome: 'Catupiry',
              somenteMetadeBorda: true,
            ),
          ],
        ),
      ];
    final dados = DadosImpressaoPreparo.produto(pizza);
    final opcao = (dados['opcoesPacotesListaFinal'] as List).single;
    final bordas = opcao['dados'] as List;

    expect(opcao['titulo'], 'Bordas - MEIA PIZZA (2)');
    expect(bordas.map((borda) => borda['nome']),
        ['MEIA BORDA - (1/4) Chocolate', 'MEIA BORDA - (1/4) Catupiry']);
  });

  test('meia borda marcada imprime somente a escolhida no catalogo completo',
      () {
    final bordasCatalogo = List.generate(
      7,
      (index) => ModeloDadosOpcoesPacotes(
        id: '${index + 1}',
        nome: index == 0 ? 'Cheddar' : 'Borda ${index + 1}',
        valor: index == 0 ? '6.00' : '12.00',
        valorOriginal: index == 0 ? '12.00' : null,
        estaSelecionado: index == 0,
        somenteMetadeBorda: index == 0,
      ),
    );
    final pizza = produto(nome: 'Pizza')
      ..opcoesPacotesListaFinal = [
        ModeloOpcoesPacotes(
          id: 6,
          titulo: 'Selecione as Bordas',
          obrigatorio: false,
          dados: bordasCatalogo,
        ),
      ];

    final dados = DadosImpressaoPreparo.produto(pizza);
    final opcao = (dados['opcoesPacotesListaFinal'] as List).single as Map;
    final bordas = opcao['dados'] as List;
    final json = jsonEncode(dados);

    expect(opcao['titulo'], 'Bordas - MEIA PIZZA (1)');
    expect(bordas, hasLength(1));
    expect(bordas.single['nome'], 'MEIA BORDA - (1/2) Cheddar');
    expect(bordas.single['somenteMetadeBorda'], isTrue);
    expect(bordas.single['valor'], '6.00');
    expect(json, isNot(contains('Borda 7')));
    expect(json, isNot(contains('(1/7)')));
  });

  test('combos formatam produtos internos sem alterar complementos', () {
    final combo = produto(nome: 'Combo', imprimirCodigo: 'Não')
      ..opcoesPacotesListaFinal = [
        ModeloOpcoesPacotes(
          id: 2,
          titulo: 'Combos',
          obrigatorio: false,
          dados: [],
          produtos: [produto()],
        ),
        ModeloOpcoesPacotes(
          id: 9,
          titulo: 'Tamanho Pizza',
          obrigatorio: false,
          dados: [ModeloDadosOpcoesPacotes(id: '7', nome: 'G')],
        ),
      ];
    final dados = DadosImpressaoPreparo.produto(combo);
    final opcoes = dados['opcoesPacotesListaFinal'] as List;
    expect(opcoes.first['produtos'].single['nome'], '003 - Porcao inteira');
    expect(opcoes.last['dados'].single['nome'], 'G');
  });

  test('formatacao nao altera produto original nem duplica codigo', () {
    final pizza = produto(nome: 'Pizza')
      ..opcoesPacotesListaFinal = [saboresPizza()];
    final original = pizza.toJson();
    final primeira = DadosImpressaoPreparo.produto(pizza);
    final segunda =
        DadosImpressaoPreparo.produto(Modelowordprodutos.fromMap(primeira));
    expect(segunda, primeira);
    expect(pizza.toJson(), original);
    expect(
      DadosImpressaoPreparo.produto(
          produto(nome: '003 - Porcao inteira'))['nome'],
      '003 - Porcao inteira',
    );
  });

  group('envio ao computador de impressao', () {
    late ServidorTeste servidor;

    setUp(() {
      servidor = ServidorTeste();
      Modular.init(ModuloImpressaoTeste(servidor));
    });

    tearDown(Modular.destroy);

    test('preparo preserva o aviso somente no destino que autorizou o som', () {
      final cozinha = produto(id: '1', computador: 'Cozinha');
      final bar = produto(id: '2', computador: 'Bar');
      cozinha.destinoDeImpressao = ModeloDestinoImpressao.fromMap({
        ...cozinha.destinoDeImpressao!.toMap(),
        'avisoSonoro': 'Sim',
      });
      final mensagens = Impressao.prepararComprovanteDePedido(
        produtos: [cozinha, bar],
        tipoTela: TipoCardapio.comanda,
        comanda: '1',
      ).map((mensagem) => jsonDecode(mensagem) as Map).toList();
      expect(mensagens, hasLength(2));
      for (final mensagem in mensagens) {
        final destino = ModeloDestinoImpressao.fromMap(
          mensagem['produtos'].single['destinoDeImpressao'],
        );
        expect(destino.avisoSonoro, mensagem['nomedopc'] == 'Cozinha' ? 'Sim' : 'Não');
      }
    });

    for (final (titulo, id, fluxoCombo, tipo) in [
      ('Produtos no combo', 2, true, 'Pacote'),
      ('Produtos no combo', 2, false, 'Combo'),
      ('Combos', 3, false, ''),
    ]) {
      test('envia componentes de $titulo ($id, $fluxoCombo, $tipo)', () {
        final dog = produto(
            id: '6',
            nome: 'Dog Alcatra',
            imprimirCodigo: 'Não',
            computador: 'Cozinha')
          ..opcoesPacotesListaFinal = [
            ModeloOpcoesPacotes(
              id: 5,
              titulo: 'Acompanhamentos',
              obrigatorio: false,
              dados: [ModeloDadosOpcoesPacotes(id: '1', nome: 'Salsicha')],
            ),
          ];
        final batata = produto(
            id: '7',
            nome: 'Batata Frita',
            imprimirCodigo: 'Não',
            computador: 'Cozinha');
        final suco = produto(
            id: '8', nome: 'Suco', imprimirCodigo: 'Não', computador: 'Bar')
          ..quantidade = 2;
        final semImpressora = produto(id: '9', nome: 'Sachê')
          ..destinoDeImpressao = ModeloDestinoImpressao(
            nome: 'Balcão',
            nomeDaImpressora: 'Sem Impressora',
            tamanhoDoPapel: '',
            nomedopc: 'Balcão',
          );
        final combo = produto(id: '79', nome: 'Combo Econômico')
          ..habilTipo = tipo
          ..quantidade = 3
          ..opcoesPacotesListaFinal = [
            ModeloOpcoesPacotes(
              id: id,
              titulo: titulo,
              obrigatorio: false,
              dados: null,
              fluxoCombo: fluxoCombo,
              produtos: [dog, batata, suco, semImpressora],
            ),
          ];
        final dadosVenda = combo.toJson();

        final mensagens = Impressao.prepararComprovanteDePedido(
          produtos: [Modelowordprodutos.fromMap(combo.toMap())],
          tipoTela: TipoCardapio.comanda,
          comanda: '1',
        ).map((mensagem) => jsonDecode(mensagem) as Map).toList();

        expect(mensagens.map((m) => m['nomedopc']), ['Cozinha', 'Bar']);
        expect(mensagens.map((m) => m['idRequisicao']).toSet(), hasLength(2));
        final itens = mensagens.map((m) => m['produtos'].single as Map);
        expect(itens.map((item) => item['quantidade']), [3, 3]);
        final grupos =
            itens.map((item) => item['opcoesPacotesListaFinal'].single as Map);
        expect(grupos.map((g) => g['titulo']), ['Combos', 'Combos']);
        final cozinha = grupos.first['produtos'] as List;
        expect(cozinha.map((p) => p['nome']), ['Dog Alcatra', 'Batata Frita']);
        expect(
            cozinha.first['opcoesPacotesListaFinal'].single['dados']
                .single['nome'],
            'Salsicha');
        final bebida = grupos.last['produtos'].single;
        expect(bebida['nome'], 'Suco');
        expect(bebida['quantidade'], 2);
        expect(combo.toJson(), dadosVenda);
      });
    }

    test('opções próprias do combo seguem para o destino do produto pai', () {
      final combo = produto(nome: 'Combo', computador: 'Caixa')
        ..opcoesPacotesListaFinal = [
          ModeloOpcoesPacotes(
            id: 2,
            titulo: 'Produtos no combo',
            obrigatorio: false,
            dados: null,
            fluxoCombo: true,
            produtos: [produto(id: '6', computador: 'Cozinha')],
          ),
          ModeloOpcoesPacotes(
            id: 7,
            titulo: 'Adicionais',
            obrigatorio: false,
            dados: [ModeloDadosOpcoesPacotes(id: '2', nome: 'Molho extra')],
          ),
        ];

      final mensagens = DadosImpressaoPreparo.porComputador([combo]);
      expect(mensagens.keys, unorderedEquals(['Caixa', 'Cozinha']));
      final caixa =
          mensagens['Caixa']!.single['opcoesPacotesListaFinal'].single;
      expect(caixa['dados'].single['nome'], 'Molho extra');
      final cozinha =
          mensagens['Cozinha']!.single['opcoesPacotesListaFinal'].single;
      expect(cozinha['titulo'], 'Combos');
      expect(cozinha['produtos'].single['id'], '6');
    });

    test('envia escolhas e retiradas para o computador aplicar o modo da empresa', () {
      Modular.get<UsuarioProvedor>().setConfigBigChef(
        ModeloConfigBigchef.fromMap({'tipo_impressao_acompanhamento': 'retirar'}),
      );
      final marcado = ModeloDadosOpcoesPacotes(id: '1', nome: 'Banana', valor: '2');
      final desmarcado = ModeloDadosOpcoesPacotes(id: '2', nome: 'Bombom Ferrero');
      final grupo = ModeloOpcoesPacotes(
        id: 5, titulo: 'Acompanhamentos', obrigatorio: false, dados: [marcado],
      )..registrarAcompanhamentosRetirados([marcado, desmarcado]);
      final item = produto(computador: 'Cozinha')..opcoesPacotesListaFinal = [grupo];
      final requisicao = jsonDecode(Impressao.prepararComprovanteDePedido(produtos: [item]).single);
      final enviado = requisicao['produtos'][0]['opcoesPacotesListaFinal'][0];
      expect(enviado['dados'].single['nome'], 'Banana');
      expect(enviado['retirarAcompanhamentos'], [{'id': '2', 'nome': 'Bombom Ferrero'}]);
    });

    for (final computador in <String?>[null, 'CAIXA']) {
      test(
          'entregador envia numero, cliente e preferencias com destino $computador',
          () {
        Modular.get<UsuarioProvedor>().setConfigBigChef(
          ModeloConfigBigchef.fromMap({
            'aumentarfontenumeropedidoentregador': 'Sim',
            'aumentarfontetotaisentregador': 'Não',
            'aumentarfontepagamentoentregador': 'Sim',
            'ativarnumerooperacionalpedido': 'Sim',
            'imprimirnumerooperacionalentregador': 'Sim',
            'numerodopedidodestaquecomprovante': 'Sim',
          }),
        );
        Impressao.comprovanteDoEntregador(
          produtos: [produto(computador: computador)],
          numeroPedido: '499',
          nomeCliente: 'Bruno Masson 3 De 8 8',
          total: '50.00',
        );
        final mensagem = servidor.mensagens.single;
        expect(mensagem['tipoImpressao'], '3');
        expect(mensagem['idEmpresa'], '31');
        expect(mensagem['aumentarfontenumeropedidoentregador'], 'Sim');
        expect(mensagem['aumentarfontetotaisentregador'], 'Não');
        expect(mensagem['aumentarfontepagamentoentregador'], 'Sim');
        expect(mensagem['ativarnumerooperacionalpedido'], 'Sim');
        expect(mensagem['imprimirnumerooperacionalentregador'], 'Sim');
        expect(mensagem['numerodopedidodestaquecomprovante'], 'Sim');
        expect(mensagem['numeroPedido'], '499');
        expect(mensagem['nomeCliente'], 'Bruno Masson 3 De 8 8');
      });
    }

    test('preserva destinos validos e nao enfileira produto sem impressora',
        () async {
      final pizza = produto(nome: 'Pizza de Queijos', computador: 'Cozinha')
        ..observacao = 'Sem cebola'
        ..opcoesPacotesListaFinal = [saboresPizza()];
      final itens = [
        pizza,
        produto(id: 'bebida', computador: 'Bar'),
        produto(id: 'sem-destino')
      ];
      final mensagens = Impressao.prepararComprovanteDePedido(produtos: itens);
      pizza.opcoesPacotesListaFinal!.clear();
      itens.clear();
      await servidor.enviarImpressoes(mensagens);
      expect(servidor.mensagens, hasLength(2));
      final enviados =
          servidor.mensagens.expand((e) => e['produtos'] as List).toList();
      expect(enviados.map((e) => e['id']), ['100', 'bebida']);
      expect(enviados.first['observacao'], 'Sem cebola');
      expect(
          enviados.first['opcoesPacotesListaFinal'][0]['dados'], hasLength(2));
      expect(servidor.mensagens.map((mensagem) => mensagem['local']).toSet(),
          {'Sem Mesa'});
      expect(servidor.mensagens.map((e) => e['idRequisicao']).toSet(),
          hasLength(2));
    });

    test('local vazio vira Sem Mesa e local informado e preservado', () async {
      final mensagensSemMesa = Impressao.prepararComprovanteDePedido(
        produtos: [produto(computador: '')],
        local: '',
      );
      expect(jsonDecode(mensagensSemMesa.single)['local'], 'Sem Mesa');

      final mensagensComMesa = Impressao.prepararComprovanteDePedido(
        produtos: [produto(computador: '')],
        local: 'Mesa 4',
      );
      expect(jsonDecode(mensagensComMesa.single)['local'], 'Mesa 4');
    });

    for (final caso in [
      (TipoCardapio.mesa, 'Mesa: 1', '', 'Mesa: 1'),
      (TipoCardapio.mesa, 'REIMPRESSÃO - Mesa: 1', 'Sem Mesa', 'Mesa: 1'),
      (TipoCardapio.comanda, 'Comanda: 7', 'Mesa: 2', 'Mesa: 2'),
      (TipoCardapio.comanda, 'Comanda: 7', 'Varanda', 'Mesa: Varanda'),
      (TipoCardapio.comanda, 'Comanda: 7', '0', 'Sem Mesa'),
      (TipoCardapio.comanda, 'Comanda: 7', 'Comanda: 7', 'Sem Mesa'),
    ]) {
      test('preparo de ${caso.$2} com local "${caso.$3}" envia ${caso.$4}', () {
        final mensagem = Impressao.prepararComprovanteDePedido(
          produtos: [produto(computador: 'Cozinha')],
          tipoTela: caso.$1,
          comanda: caso.$2,
          local: caso.$3,
        ).single;
        expect(jsonDecode(mensagem)['local'], caso.$4);
        expect(jsonDecode(mensagem)['comanda'], caso.$2);
      });
    }

    for (final agruparPorDestino in [true, false]) {
      test('pedido misto aplica regra no envio, agrupado=$agruparPorDestino',
          () async {
        final itens = [
          produto(computador: agruparPorDestino ? 'Cozinha' : ''),
          produto(
            id: '200',
            nome: 'Coca Cola 2L',
            codigo: '1010',
            imprimirCodigo: 'Não',
            computador: agruparPorDestino ? 'Bar' : '',
          ),
        ];
        final controlador = TextEditingController(text: '1');
        addTearDown(controlador.dispose);
        itens.first.quantidadeController = controlador;

        await Impressao.comprovanteDePedido(produtos: itens);
        expect(servidor.mensagens, hasLength(agruparPorDestino ? 2 : 1));
        final enviados = servidor.mensagens
            .expand((mensagem) => mensagem['produtos'] as List)
            .toList();
        expect(enviados.map((item) => item['nome']),
            ['003 - Porcao inteira', 'Coca Cola 2L']);
        expect(enviados.first['codigo'], '003');
        expect(enviados.first['quantidadeController'], isNull);
        expect(itens.first.quantidadeController, same(controlador));
        expect(itens.first.nome, 'Porcao inteira');
        expect(servidor.mensagens.first['tipoImpressao'], '1');
        expect(servidor.mensagens.first['idEmpresa'], '31');

        itens.first.quantidadeController = null;
        servidor.mensagens.clear();
        Impressao.comprovanteDeConsumo(produtos: itens);
        final consumo = servidor.mensagens
            .expand((mensagem) => mensagem['produtos'] as List);
        expect(consumo.map((item) => item['nome']),
            ['Porcao inteira', 'Coca Cola 2L']);
        expect(servidor.mensagens.first['tipoImpressao'], '2');

        servidor.mensagens.clear();
        Impressao.comprovanteDeConsumo(
          produtos: itens,
          tipoTela: TipoCardapio.balcao,
          agruparPorDestino: false,
        );
        expect(servidor.mensagens, hasLength(1));
        expect(servidor.mensagens.single['tipo'], TipoCardapio.balcao.nome);
        expect(servidor.mensagens.single['protocoloImpressao'], 2);
        expect(servidor.mensagens.single.containsKey('nomedopc'), isFalse);
      });
    }

    test('cancelamento preserva destino do produto', () {
      final mensagens = Impressao.prepararCancelamentoDeItem(
        produto: produto(nome: 'Pizza de Queijos', computador: 'Cozinha')
          ..observacao = 'Sem cebola',
        comanda: 'Comanda: 1',
      );
      final dados = jsonDecode(mensagens.single) as Map<String, dynamic>;
      final item = (dados['produtos'] as List).single as Map<String, dynamic>;

      expect(dados['cancelamento'], isTrue);
      expect(dados['tipoComprovante'], 'cancelamento_item');
      expect(dados['tituloImpressao'], 'CANCELAMENTO DE ITEM');
      expect(dados['nomedopc'], 'Cozinha');
      expect(item['nome'], contains('CANCELAMENTO - Pizza de Queijos'));
      expect(item['observacao'], contains('Sem cebola'));
    });

    test('cancelamento sem destino usa impressora do caixa', () {
      final mensagens = Impressao.prepararCancelamentoDeItem(
        produto: produto(nome: 'Agua sem gas'),
        destinoCaixa: ModeloDestinoImpressao(
          nome: 'Caixa',
          nomeDaImpressora: 'Impressora do Caixa',
          tamanhoDoPapel: '80',
          nomedopc: 'Caixa-PC',
        ),
      );
      final dados = jsonDecode(mensagens.single) as Map<String, dynamic>;

      expect(dados['nomedopc'], 'Caixa-PC');
      expect((dados['produtos'] as List).single['nome'],
          contains('CANCELAMENTO - Agua sem gas'));
    });
  });
}
