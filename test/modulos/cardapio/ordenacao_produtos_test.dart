import 'package:app/src/modulos/cardapio/modelos/ordenacao_produtos.dart';
import 'package:flutter_test/flutter_test.dart';
import 'montagem_pizza_test.dart' show sabor;

void main() {
  test(
      'respeita a sequência original e ordena códigos, acentos e pizza pelo tamanho',
      () {
    final itens = [
      sabor('Tilápia', '1', '37')..codigo = 'A10',
      sabor('Cebola', '1', '50')..codigo = 'A2',
      sabor('Água', '2', '40')..codigo = '10',
      sabor('Banana', '2', '80')..codigo = '2',
    ];
    expect(OrdenacaoProdutos.nome.aplicar(itens).map((p) => p.nome),
        ['Água', 'Banana', 'Cebola', 'Tilápia']);
    expect(OrdenacaoProdutos.codigo.aplicar(itens).map((p) => p.codigo),
        ['2', '10', 'A2', 'A10']);
    expect(
        OrdenacaoProdutos.valor
            .aplicar(itens, tamanhoPizza: 'G')
            .map((p) => p.nome),
        ['Tilápia', 'Água', 'Cebola', 'Banana']);
    expect(OrdenacaoProdutos.sequencia.aplicar(itens).map((p) => p.nome),
        ['Tilápia', 'Cebola', 'Água', 'Banana']);
  });
}
