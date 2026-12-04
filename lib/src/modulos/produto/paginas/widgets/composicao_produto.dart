import 'package:app/src/essencial/utils/url_imagem.dart';
import 'package:app/src/essencial/widgets/descricao_etapa.dart';
import 'package:app/src/essencial/widgets/visual_atendimento.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_dados_opcoes_pacotes.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_opcoes_pacotes.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_produto.dart';
import 'package:app/src/modulos/cardapio/modelos/montagem_ingrediente_cardapio.dart';
import 'package:app/src/modulos/cardapio/uteis/montagem_cardapio.dart';
import 'package:app/src/modulos/produto/paginas/widgets/botao_acao_pedido.dart';
import 'package:app/src/modulos/produto/paginas/widgets/card_ingredientes_cardapio.dart';
import 'package:app/src/modulos/produto/paginas/widgets/card_kit.dart';
import 'package:app/src/modulos/produto/paginas/widgets/card_opcoes_pacotes.dart';
import 'package:app/src/modulos/produto/provedores/provedor_produto.dart';
import 'package:app/src/modulos/produto/uteis/composicao_venda.dart';
import 'package:brasil_fields/brasil_fields.dart';
import 'package:flutter/material.dart';

class ComposicaoProduto extends StatefulWidget {
  const ComposicaoProduto(
      {super.key,
      required this.produto,
      required this.catalogo,
      required this.provedor,
      required this.observacao,
      required this.aoConcluir,
      this.editando = false,
      this.carregando = false,
      this.permiteSair = true,
      this.aoSairComAlteracoes,
      this.aoQuantidade,
      this.mostrarQuantidade = true,
      this.aoObservacao,
      this.baseHostImagens,
      this.totalEdicao});

  final Modelowordprodutos produto;
  final ModeloOpcoesPacotes catalogo;
  final ProvedorProduto provedor;
  final TextEditingController observacao;
  final VoidCallback aoConcluir;
  final bool editando;
  final bool carregando;
  final bool permiteSair;
  final VoidCallback? aoSairComAlteracoes;
  final ValueChanged<int>? aoQuantidade;
  final ValueChanged<String>? aoObservacao;
  final String? baseHostImagens;
  final bool mostrarQuantidade;
  final double? totalEdicao;

  @override
  State<ComposicaoProduto> createState() => _ComposicaoProdutoState();
}

class _ComposicaoProdutoState extends State<ComposicaoProduto> {
  final _rolagem = ScrollController();
  int? _componente;
  int? _etapa;
  bool _guiado = false;
  String _baseHostImagens = 'https://bigchef.com.br';

  ProvedorProduto get provedor => widget.provedor;
  List<Modelowordprodutos> get itens => widget.catalogo.produtos ?? [];
  List<Modelowordprodutos> get escolhas => provedor.composicao?.produtos ?? [];
  String get tipo => widget.catalogo.fluxoKit ? 'kit' : 'combo';

  @override
  void initState() {
    super.initState();
    if (widget.baseHostImagens == null &&
        itens.any((item) =>
            item.foto.isNotEmpty && !item.foto.endsWith('sem-foto.png'))) {
      _carregarHostImagens();
    }
  }

  Future<void> _carregarHostImagens() async {
    try {
      final host = await UrlImagem.obterBaseHostImagens();
      if (mounted) setState(() => _baseHostImagens = host);
    } catch (_) {
      // O host público continua disponível se não houver configuração local.
    }
  }

  @override
  void dispose() {
    _rolagem.dispose();
    super.dispose();
  }

  List<ModeloOpcoesPacotes> _etapas([int? componente]) => componente == null
      ? (widget.produto.opcoesPacotes ?? [])
          .where((grupo) => grupo.id != 2)
          .toList()
      : ComposicaoVenda.etapas(itens[componente], escolhas[componente]);

  ModeloOpcoesPacotes? _escolha(int id, [int? componente]) =>
      (componente == null
              ? provedor.opcoesPacotesListaFinal
              : escolhas[componente].opcoesPacotes ?? [])
          .where((grupo) => grupo.id == id)
          .firstOrNull;

  int _pendente({int? ignorar}) =>
      itens
          .asMap()
          .keys
          .where((indice) =>
              indice != ignorar &&
              _etapas(indice).any((etapa) =>
                  ComposicaoVenda.erroEtapa(
                      etapa, _escolha(etapa.id, indice)) !=
                  null))
          .firstOrNull ??
      -1;

  void _mostrar(int? componente, int? etapa, {bool? guiado}) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _componente = componente;
      _etapa = etapa;
      _guiado = guiado ?? _guiado;
    });
    if (_rolagem.hasClients) _rolagem.jumpTo(0);
  }

  void _personalizar(int indice, {required bool guiado}) {
    final primeira = _etapas(indice).firstOrNull;
    if (primeira != null) _mostrar(indice, primeira.id, guiado: guiado);
  }

  void _avancar() {
    final etapas = _etapas(_componente);
    final indice = etapas.indexWhere((grupo) => grupo.id == _etapa);
    if (indice >= 0) {
      final etapa = etapas[indice];
      final erro =
          ComposicaoVenda.erroEtapa(etapa, _escolha(etapa.id, _componente));
      if (erro != null) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(erro)));
        return;
      }
      if (indice < etapas.length - 1) {
        _mostrar(_componente, etapas[indice + 1].id);
      } else if (_componente == null) {
        widget.aoConcluir();
      } else if (_guiado && _pendente(ignorar: _componente) >= 0) {
        _personalizar(_pendente(ignorar: _componente), guiado: true);
      } else {
        _mostrar(null, null);
      }
      return;
    }
    final pendente = _pendente();
    if (pendente >= 0) {
      _personalizar(pendente, guiado: true);
    } else if (etapas.isNotEmpty) {
      _mostrar(null, etapas.first.id, guiado: true);
    } else {
      widget.aoConcluir();
    }
  }

  void _voltar() {
    final etapas = _etapas(_componente);
    final indice = etapas.indexWhere((grupo) => grupo.id == _etapa);
    if (indice > 0) {
      _mostrar(_componente, etapas[indice - 1].id);
    } else {
      _mostrar(null, null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = tema.colorScheme;
    final componente = _componente;
    final etapas = _etapas(componente);
    final indice = etapas.indexWhere((grupo) => grupo.id == _etapa);
    final etapa = indice < 0 ? null : etapas[indice];
    final erro = itens.any((item) => item.erroPersonalizacaoCombo != null);
    final concluir = componente == null &&
        _pendente() < 0 &&
        (etapa == null ? etapas.isEmpty : indice == etapas.length - 1);
    final rotulo = concluir
        ? widget.editando
            ? 'Salvar no carrinho'
            : 'Adicionar ao carrinho'
        : componente != null && indice == etapas.length - 1 && !_guiado
            ? 'Salvar escolhas'
            : 'Avançar';
    return PopScope(
      canPop: _etapa == null && !widget.carregando && widget.permiteSair,
      onPopInvokedWithResult: (saiu, _) {
        if (saiu || widget.carregando) return;
        if (_etapa != null) {
          _voltar();
        } else {
          widget.aoSairComAlteracoes?.call();
        }
      },
      child: Scaffold(
        backgroundColor: VisualAtendimento.fundo(context),
        appBar: AppBar(
          backgroundColor: cores.inversePrimary,
          leading: etapa == null ? null : BackButton(onPressed: _voltar),
          title: Text(widget.produto.nome,
              maxLines: 2, overflow: TextOverflow.ellipsis),
        ),
        body: SafeArea(
          bottom: false,
          child: ListView(
            controller: _rolagem,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.all(12),
            children: [
              if (etapa != null) ...[
                if (componente != null)
                  Text(
                      'Item ${componente + 1} de ${itens.length} · ${itens[componente].nome}',
                      style: tema.textTheme.bodyMedium),
                const SizedBox(height: 6),
                Text(etapa.tituloNaVenda, style: tema.textTheme.titleLarge),
                Text('Etapa ${indice + 1} de ${etapas.length}',
                    style: tema.textTheme.bodySmall),
                if (componente != null)
                  ..._resumoFixos(escolhas[componente], tema),
                if (etapa.descricaoEtapa case final descricao?)
                  Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: DescricaoEtapa(texto: descricao)),
                const SizedBox(height: 8),
                ..._renderizarOpcoes(etapa, componente),
              ] else ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                  child: Text('Produtos no $tipo',
                      style: tema.textTheme.titleMedium),
                ),
                for (final (indice, item) in itens.indexed)
                  CardKit(
                    key: ValueKey(item.chaveComponente),
                    item: item,
                    escolhas: escolhas[indice],
                    baseHostImagens: widget.baseHostImagens ?? _baseHostImagens,
                    tipo: tipo,
                    pendente: _etapas(indice).any((etapa) =>
                        ComposicaoVenda.erroEtapa(
                            etapa, _escolha(etapa.id, indice)) !=
                        null),
                    valor: ComposicaoVenda.valorComponente(
                        escolhas[indice], provedor.modeloValorBorda),
                    aoPersonalizar: item.erroPersonalizacaoCombo == null &&
                            _etapas(indice).isNotEmpty
                        ? () => _personalizar(indice, guiado: false)
                        : null,
                  ),
                const SizedBox(height: 12),
                if (widget.mostrarQuantidade)
                  Row(children: [
                    const Expanded(child: Text('Quantidade')),
                    IconButton(
                        tooltip: 'Diminuir quantidade',
                        onPressed: provedor.quantidade <= 1
                            ? null
                            : () {
                                if (widget.aoQuantidade case final alterar?) {
                                  alterar(provedor.quantidade - 1);
                                } else {
                                  provedor.aoDiminuirQuantidade();
                                }
                              },
                        icon: const Icon(Icons.remove_circle_outline)),
                    Text('${provedor.quantidade}'),
                    IconButton(
                        tooltip: 'Aumentar quantidade',
                        onPressed: () {
                          if (widget.aoQuantidade case final alterar?) {
                            alterar(provedor.quantidade + 1);
                          } else {
                            provedor.aoAumentarQuantidade();
                          }
                        },
                        icon: const Icon(Icons.add_circle_outline)),
                  ]),
                TextField(
                  controller: widget.observacao,
                  onChanged: widget.aoObservacao,
                  minLines: 2,
                  maxLines: 4,
                  decoration: const InputDecoration(
                      labelText: 'Observação do produto',
                      border: OutlineInputBorder()),
                ),
              ],
            ],
          ),
        ),
        bottomNavigationBar: SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(12, 8, 12, 12),
          child: BotaoAcaoPedido(
            rotulo: rotulo,
            total: (widget.totalEdicao ??
                    provedor.valorVenda * provedor.quantidade)
                .obterReal(),
            iconeRotulo: concluir ? Icons.check : Icons.arrow_forward,
            habilitado: !erro,
            carregando: widget.carregando,
            onPressed: _avancar,
          ),
        ),
      ),
    );
  }

  Iterable<Widget> _resumoFixos(Modelowordprodutos item, ThemeData tema) sync* {
    final fixos = (item.opcoesPacotes ?? [])
        .where((grupo) => grupo.fixoNoCombo)
        .expand((grupo) => grupo.dados ?? [])
        .map((dado) => dado.nome)
        .join(', ');
    if (fixos.isNotEmpty) {
      yield Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text('Definido no $tipo · $fixos',
            style: tema.textTheme.bodySmall
                ?.copyWith(color: tema.colorScheme.primary)),
      );
    }
  }

  Iterable<Widget> _renderizarOpcoes(
      ModeloOpcoesPacotes etapa, int? componente) sync* {
    final kit = componente != null;
    final item = kit ? escolhas[componente] : null;
    final chave = item?.chaveComponente ?? '0';
    if (etapa.tipo == 8) {
      final dados = _escolha(etapa.id, componente)?.dados ?? [];
      for (final dado in dados) {
        yield _ingrediente(dado, dados, componente);
      }
      return;
    }
    final tamanho = item == null ? null : ComposicaoVenda.tamanhoPizza(item);
    final borda = kit && etapa.id == 6 && tamanho != null;
    if (borda) {
      final maximo = tamanho.quantimaximaselecao ?? '0';
      yield Text('Até $maximo sabores de borda',
          style: Theme.of(context).textTheme.bodySmall);
      yield SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Somente meia borda'),
        value: provedor.bordaSomenteMetadeSelecionada(true, chave),
        onChanged: (valor) =>
            provedor.definirBordaSomenteMetade(valor, true, chave),
      );
    }
    for (final dado in etapa.dados ?? <ModeloDadosOpcoesPacotes>[]) {
      if (borda && dado.idtamanhospizza != tamanho.id) continue;
      yield CardOpcoesPacotes(
        key: ValueKey((chave, etapa.id, dado.id)),
        kit: kit,
        opcoesPacote: etapa,
        item: dado,
        idProduto: chave,
        provedor: provedor,
        compacto: true,
      );
    }
  }

  Widget _ingrediente(ModeloDadosOpcoesPacotes dado,
      List<ModeloDadosOpcoesPacotes> dados, int? componente) {
    final atual = dado.montagemCardapio ??
        MontagemIngredienteCardapio(nomeOriginal: dado.nome);
    void aplicar(MontagemIngredienteCardapio montagem) {
      dados[dados.indexWhere((item) => item.id == dado.id)] =
          MontagemCardapio.aplicar(dado, montagem);
      provedor.calcularValorVenda(false, '0');
    }

    return CardIngredientesCardapio(
      item: dado,
      aoAlterar: (acao) {
        final retirar = acao == AcaoIngredienteCardapio.sem;
        aplicar(atual.copyWith(
          acao: acao,
          limparDestino: acao != AcaoIngredienteCardapio.trocar,
          separado: !retirar && atual.separado,
          valorEmbalagemSeparada:
              retirar ? '0.00' : atual.valorEmbalagemSeparada,
        ));
      },
      aoRestaurar: () => aplicar(
          MontagemIngredienteCardapio(nomeOriginal: atual.nomeOriginal)),
      aoSeparar: (valor) => aplicar(atual.copyWith(
          separado: valor,
          valorEmbalagemSeparada: valor
              ? provedor
                      .provedorCardapio.configBigchef?.valorembalagemseparada ??
                  '0'
              : '0')),
      aoTrocar: () async {
        final catalogo =
            componente == null ? widget.produto : itens[componente];
        final adicionais = catalogo.opcoesPacotes
            ?.where((grupo) => grupo.id == 7)
            .firstOrNull
            ?.dados;
        final disponiveis = [
          for (final item in dados.where((item) => item.id != dado.id))
            (item: item, tipo: 'ingrediente'),
          for (final item in adicionais ?? <ModeloDadosOpcoesPacotes>[])
            (item: item, tipo: 'adicional'),
        ];
        final destino = await showModalBottomSheet<
                ({ModeloDadosOpcoesPacotes item, String tipo})>(
            context: context,
            builder: (context) => SafeArea(
                  child: ListView(shrinkWrap: true, children: [
                    const ListTile(title: Text('Trocar por')),
                    for (final escolha in disponiveis)
                      ListTile(
                          title: Text(
                              escolha.item.montagemCardapio?.nomeOriginal ??
                                  escolha.item.nome),
                          onTap: () => Navigator.pop(context, escolha)),
                  ]),
                ));
        if (!mounted || destino == null) return;
        final item = destino.item;
        final erro = MontagemCardapio.validarTroca(
            dados, dado.id, item.id, destino.tipo);
        if (erro != null) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(erro)));
          return;
        }
        aplicar(atual.copyWith(
            acao: AcaoIngredienteCardapio.trocar,
            destinoId: item.id,
            destinoNome: item.montagemCardapio?.nomeOriginal ?? item.nome,
            destinoTipo: destino.tipo,
            quantidadeTroca: 1));
      },
    );
  }
}
