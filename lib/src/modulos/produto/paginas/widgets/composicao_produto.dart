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
import 'package:app/src/modulos/produto/paginas/widgets/foto_componente.dart';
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
  final _conferidos = <int>{};
  List<int> _sequenciaGuiada = const [];
  int? _componente;
  int? _etapa;
  String _baseHostImagens = 'https://bigchef.com.br';

  ProvedorProduto get provedor => widget.provedor;
  List<Modelowordprodutos> get itens => widget.catalogo.produtos ?? [];
  List<Modelowordprodutos> get escolhas => provedor.composicao?.produtos ?? [];
  String get tipo => widget.catalogo.fluxoKit ? 'kit' : 'combo';

  @override
  void initState() {
    super.initState();
    if (widget.baseHostImagens == null &&
        itens.any((item) => FotoComponente.temFoto(item.foto))) {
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

  bool _exigeEscolha(int componente) => _etapas(componente).any((etapa) =>
      ComposicaoVenda.erroEtapa(etapa, _escolha(etapa.id, componente)) != null);

  void _mostrar(int? componente, int? etapa) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _componente = componente;
      _etapa = etapa;
      if (componente == null) _sequenciaGuiada = const [];
    });
    if (_rolagem.hasClients) _rolagem.jumpTo(0);
  }

  void _personalizar(int indice, {bool ultimaEtapa = false}) {
    final etapas = _etapas(indice);
    final etapa = ultimaEtapa ? etapas.lastOrNull : etapas.firstOrNull;
    if (etapa == null) return;
    _conferidos.remove(indice);
    _mostrar(indice, etapa.id);
  }

  int? _vizinhoNaSequencia(int componente, int deslocamento) {
    final posicao = _sequenciaGuiada.indexOf(componente);
    if (posicao < 0) return null;
    final vizinho = posicao + deslocamento;
    return vizinho >= 0 && vizinho < _sequenciaGuiada.length
        ? _sequenciaGuiada[vizinho]
        : null;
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
      } else if (_componente case final componente?) {
        _conferidos.add(componente);
        if (_vizinhoNaSequencia(componente, 1) case final proximo?) {
          _personalizar(proximo);
        } else {
          _mostrar(null, null);
        }
      } else {
        widget.aoConcluir();
      }
      return;
    }
    final indices = itens.asMap().keys;
    final pendentes = indices.where(_exigeEscolha).toSet();
    if (pendentes.isNotEmpty) {
      _sequenciaGuiada = widget.catalogo.fluxoCombo
          ? [
              for (final indice in indices)
                if (pendentes.contains(indice) ||
                    (!_conferidos.contains(indice) &&
                        _etapas(indice).isNotEmpty))
                  indice,
            ]
          : pendentes.toList();
      _personalizar(_sequenciaGuiada.first);
    } else if (etapas.isNotEmpty) {
      _mostrar(null, etapas.first.id);
    } else {
      widget.aoConcluir();
    }
  }

  void _voltar() {
    final etapas = _etapas(_componente);
    final indice = etapas.indexWhere((grupo) => grupo.id == _etapa);
    if (indice > 0) {
      _mostrar(_componente, etapas[indice - 1].id);
      return;
    }
    if (widget.catalogo.fluxoCombo && _componente != null) {
      if (_vizinhoNaSequencia(_componente!, -1) case final anterior?) {
        _personalizar(anterior, ultimaEtapa: true);
        return;
      }
    }
    _mostrar(null, null);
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
        !itens.asMap().keys.any(_exigeEscolha) &&
        (etapa == null ? etapas.isEmpty : indice == etapas.length - 1);
    final concluirCombo =
        concluir && etapa == null && widget.catalogo.fluxoCombo;
    final rotulo = concluir
        ? concluirCombo
            ? 'Concluir'
            : widget.editando
                ? 'Salvar no carrinho'
                : 'Adicionar ao carrinho'
        : componente != null &&
                indice == etapas.length - 1 &&
                _sequenciaGuiada.isEmpty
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
                if (componente != null) ...[
                  _CabecalhoEtapaComposicao(
                    produto: itens[componente],
                    baseHostImagens: widget.baseHostImagens ?? _baseHostImagens,
                    progressoItem: 'Item ${componente + 1} de ${itens.length}',
                    progressoEtapa: 'Etapa ${indice + 1} de ${etapas.length}',
                    etapa: etapa,
                  ),
                  ItensFixosComposicao(
                    escolhas: escolhas[componente],
                    tipo: tipo,
                  ),
                ] else ...[
                  Text(etapa.tituloNaVenda, style: tema.textTheme.titleLarge),
                  Text('Etapa ${indice + 1} de ${etapas.length}',
                      style: tema.textTheme.bodySmall),
                ],
                if (etapa.descricaoEtapa case final descricao?)
                  Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: DescricaoEtapa(texto: descricao)),
                const SizedBox(height: 8),
                ..._renderizarOpcoes(etapa, componente),
              ] else ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                  child: Text('Produtos no $tipo',
                      style: tema.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700)),
                ),
                for (final (indice, item) in itens.indexed)
                  CardKit(
                    key: ValueKey(item.chaveComponente),
                    item: item,
                    escolhas: escolhas[indice],
                    baseHostImagens: widget.baseHostImagens ?? _baseHostImagens,
                    tipo: tipo,
                    pendente: _exigeEscolha(indice),
                    conferido: widget.catalogo.fluxoCombo &&
                        _conferidos.contains(indice),
                    valor: ComposicaoVenda.valorComponente(
                        escolhas[indice], provedor.modeloValorBorda),
                    aoPersonalizar: item.erroPersonalizacaoCombo == null &&
                            _etapas(indice).isNotEmpty
                        ? () => _personalizar(indice)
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

class _CabecalhoEtapaComposicao extends StatelessWidget {
  const _CabecalhoEtapaComposicao({
    required this.produto,
    required this.baseHostImagens,
    required this.progressoItem,
    required this.progressoEtapa,
    required this.etapa,
  });

  final Modelowordprodutos produto;
  final String baseHostImagens;
  final String progressoItem;
  final String progressoEtapa;
  final ModeloOpcoesPacotes etapa;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = tema.colorScheme;
    final tipo = switch (etapa.id) {
      1 => 'Cortesia',
      4 || 9 => 'Tamanho',
      5 => 'Acompanhamentos',
      6 => 'Bordas',
      7 => 'Adicionais',
      8 => 'Itens para retirar',
      11 => 'Sabor',
      12 => 'Ingredientes',
      _ => 'Opções',
    };
    final tituloConfigurado = etapa.tituloNaVenda.trim();
    final titulo = tituloConfigurado.isEmpty ? tipo : tituloConfigurado;
    final mostrarTipo = !titulo.toLowerCase().contains(tipo.toLowerCase());
    final exigencia =
        ComposicaoVenda.escolhaObrigatoria(etapa) ? 'Obrigatória' : 'Opcional';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: VisualAtendimento.superficie(context),
            borderRadius: BorderRadius.circular(18),
            border:
                Border.all(color: cores.outlineVariant.withValues(alpha: 0.65)),
          ),
          child: Row(
            spacing: 12,
            children: [
              FotoComponente(
                  foto: produto.foto, baseHostImagens: baseHostImagens),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Text(progressoItem,
                        style: tema.textTheme.labelLarge?.copyWith(
                            color: cores.primary, fontWeight: FontWeight.w600)),
                    Semantics(
                      header: true,
                      child: Text(produto.nome,
                          style: tema.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                            height: 1.18,
                          )),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Semantics(
          header: true,
          child: Text(
            titulo,
            style: tema.textTheme.titleMedium?.copyWith(
              fontSize: 18,
              color: cores.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text.rich(
          TextSpan(children: [
            if (mostrarTipo)
              TextSpan(
                text: '$tipo · ',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            TextSpan(text: '$progressoEtapa · $exigencia'),
          ]),
          style: tema.textTheme.bodyMedium?.copyWith(
            color: cores.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
