import 'dart:math' as math;

import 'package:app/src/essencial/utils/normalizar_busca.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_produto.dart';
import 'package:collection/collection.dart' show compareNatural;
import 'package:shared_preferences/shared_preferences.dart';

enum OrdenacaoProdutos {
  sequencia('Sequência (padrão)'),
  nome('Nome'),
  codigo('Código'),
  valor('Valor');

  const OrdenacaoProdutos(this.rotulo);
  final String rotulo;

  static Future<OrdenacaoProdutos> carregar(String empresa) async {
    if (empresa.isEmpty) return sequencia;
    final prefs = await SharedPreferences.getInstance();
    final salva = prefs.getString('ordenacao_cardapio_$empresa');
    return values.where((ordem) => ordem.name == salva).firstOrNull ??
        sequencia;
  }

  Future<bool> salvar(String empresa) async {
    if (empresa.isEmpty) return false;
    final prefs = await SharedPreferences.getInstance();
    return prefs.setString('ordenacao_cardapio_$empresa', name);
  }

  List<Modelowordprodutos> aplicar(List<Modelowordprodutos> itens,
      {String? tamanhoPizza}) {
    // A API e o catálogo offline já preservam as posições dentro das categorias.
    if (this == sequencia || itens.length < 2) return itens;
    final chaves = {
      for (final p in itens)
        p: (
          texto: this == codigo
              ? p.codigo.trim().toLowerCase()
              : normalizarBusca(p.nome),
          preco: this == valor
              ? precosCardapio(p, tamanhoPizza: tamanhoPizza).minimo
              : 0.0,
        ),
    };
    return itens.toList()
      ..sort((a, b) {
        final x = chaves[a]!;
        final y = chaves[b]!;
        if (this == codigo) {
          if (x.texto.isEmpty != y.texto.isEmpty) {
            return x.texto.isEmpty ? 1 : -1;
          }
          final resultado = compareNatural(x.texto, y.texto);
          if (resultado != 0) return resultado;
        } else {
          final preco = x.preco.compareTo(y.preco);
          if (preco != 0) return preco;
          final nome = x.texto.compareTo(y.texto);
          if (nome != 0) return nome;
        }
        return compareNatural(a.id, b.id);
      });
  }
}

({double minimo, double maximo}) precosCardapio(Modelowordprodutos produto,
    {String? tamanhoPizza}) {
  final base = double.tryParse(produto.valorVenda) ?? 0;
  final tamanhos = produto.tamanhosPizza;
  final pizza = tamanhos != null && tamanhos.isNotEmpty;
  if (pizza && tamanhoPizza != null) {
    final selecionado = tamanhos.where((t) => t.id == tamanhoPizza).firstOrNull;
    if (selecionado != null) {
      final valor = double.tryParse(selecionado.valor) ?? base;
      return (minimo: valor, maximo: valor);
    }
  }
  if (!pizza && produto.descontoProduto != null) {
    return (minimo: base, maximo: base);
  }
  final valores = pizza
      ? tamanhos.map((t) => double.tryParse(t.valor)).whereType<double>()
      : produto.opcoesPacotes
          ?.where((o) => o.id == 4)
          .firstOrNull
          ?.dados
          ?.map((t) => double.tryParse(t.valor ?? ''))
          .whereType<double>();
  if (valores == null || valores.isEmpty) return (minimo: base, maximo: base);
  return (minimo: valores.reduce(math.min), maximo: valores.reduce(math.max));
}
