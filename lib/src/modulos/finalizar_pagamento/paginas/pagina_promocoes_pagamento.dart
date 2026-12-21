import 'package:brasil_fields/brasil_fields.dart';
import 'package:flutter/material.dart';
import 'package:app/src/modulos/finalizar_pagamento/modelos/promocao_pagamento.dart';
import 'package:app/src/essencial/widgets/campo_busca.dart';
import 'package:app/src/essencial/utils/normalizar_busca.dart';

class PaginaPromocoesPagamento extends StatefulWidget {
  const PaginaPromocoesPagamento(
      {super.key, required this.consultar, this.codigoAplicado});
  final Future<List<PromocaoPagamento>> Function() consultar;
  final String? codigoAplicado;

  @override
  State<PaginaPromocoesPagamento> createState() =>
      _PaginaPromocoesPagamentoState();
}

class _PaginaPromocoesPagamentoState extends State<PaginaPromocoesPagamento> {
  String _normalizar(String texto) =>
      normalizarBusca(texto).replaceAll(' ', '');

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
        title: const Text('Cupons e promoções',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
      ),
      body: SafeArea(
        child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: _conteudo(),
            )),
      ),
    );
  }

  Widget _campoBusca() => CampoBusca(
        controller: _busca,
        hintText: 'Nome ou código',
        onChanged: (_) => setState(() {}),
      );

  final _busca = TextEditingController();
  late Future<List<PromocaoPagamento>> _consulta = widget.consultar();

  @override
  void dispose() {
    _busca.dispose();
    super.dispose();
  }

  void _atualizar() => setState(() => _consulta = widget.consultar());

  bool _corresponde(PromocaoPagamento oferta) {
    final termo = _normalizar(_busca.text);
    return _normalizar(oferta.codigo).contains(termo) ||
        oferta.campanhas.any((c) => _normalizar(c.nome).contains(termo));
  }

  Widget _conteudo() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(children: [
        Row(children: [
          Expanded(child: _campoBusca()),
          const SizedBox(width: 6),
          IconButton(
            tooltip: 'Atualizar promoções',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _atualizar,
          ),
        ]),
        const SizedBox(height: 12),
        Expanded(
          child: FutureBuilder<List<PromocaoPagamento>>(
            future: _consulta,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                final erro = snapshot.error;
                return _mensagem(
                    Icons.cloud_off_outlined,
                    erro is StateError
                        ? erro.message
                        : 'Não foi possível consultar as promoções. Verifique a conexão.',
                    acao: 'Tentar novamente',
                    aoTocar: _atualizar);
              }
              final todas = snapshot.requireData;
              if (todas.isEmpty) {
                return _mensagem(Icons.local_offer_outlined,
                    'Nenhuma promoção ativa para este atendimento.');
              }
              final ofertas = todas.where(_corresponde).toList();
              if (ofertas.isEmpty) {
                return _mensagem(
                    Icons.search_off_rounded, 'Nenhuma promoção encontrada.',
                    acao: 'Limpar busca',
                    aoTocar: () => setState(_busca.clear));
              }
              return ListView.separated(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.only(bottom: 16),
                itemCount: ofertas.length,
                separatorBuilder: (_, __) => const SizedBox(height: 12),
                itemBuilder: (context, i) =>
                    _CartaoPromocao(ofertas[i], widget.codigoAplicado),
              );
            },
          ),
        ),
      ]),
    );
  }

  Widget _mensagem(IconData icone, String texto,
      {String? acao, VoidCallback? aoTocar}) {
    return Center(
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icone, size: 36, color: Theme.of(context).colorScheme.primary),
          const SizedBox(height: 12),
          Text(texto, textAlign: TextAlign.center),
          if (acao != null) TextButton(onPressed: aoTocar, child: Text(acao)),
        ]),
      ),
    );
  }
}

class _CartaoPromocao extends StatelessWidget {
  const _CartaoPromocao(this.oferta, this.codigoAplicado);

  final PromocaoPagamento oferta;
  final String? codigoAplicado;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = tema.colorScheme;
    final aplicada = oferta.codigo == codigoAplicado;
    return Material(
      color: cores.surface,
      shape: RoundedRectangleBorder(
        side:
            BorderSide(color: aplicada ? cores.primary : cores.outlineVariant),
        borderRadius: BorderRadius.circular(8),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.all(14),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final campanha in oferta.campanhas) ...[
              if (campanha != oferta.campanhas.first) const Divider(height: 24),
              _DetalhesCampanha(
                  campanha, oferta.automatica ? 'Automática' : oferta.codigo),
            ],
          ]),
        ),
        if (oferta.podeAplicar)
          Container(
            color: cores.primary.withValues(alpha: 0.06),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(children: [
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text('Desconto nesta conta',
                        style: tema.textTheme.bodySmall),
                    Text((oferta.descontoCentavos / 100).obterReal(),
                        style: tema.textTheme.titleMedium?.copyWith(
                            color: cores.primary, fontWeight: FontWeight.bold)),
                  ])),
              const SizedBox(width: 8),
              if (aplicada)
                Text('Aplicado',
                    style: tema.textTheme.labelLarge
                        ?.copyWith(color: cores.primary))
              else
                FilledButton(
                  style: FilledButton.styleFrom(
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(4)),
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                  ),
                  onPressed: () => Navigator.of(context).pop(oferta.codigo),
                  child: Text(codigoAplicado == null ? 'Aplicar' : 'Trocar'),
                ),
            ]),
          )
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            child: _Informacao(Icons.info_outline, oferta.aviso),
          ),
      ]),
    );
  }
}

class _DetalhesCampanha extends StatelessWidget {
  const _DetalhesCampanha(this.campanha, this.rotulo);
  final CampanhaPagamento campanha;
  final String rotulo;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = tema.colorScheme;
    final c = campanha;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 10,
        runSpacing: 6,
        children: [
          Text(c.nome,
              style: tema.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700)),
          Container(
            decoration: BoxDecoration(
              color: cores.primary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(4),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.confirmation_number_outlined,
                  size: 16, color: cores.primary),
              const SizedBox(width: 6),
              Flexible(
                  child: Text(rotulo,
                      style: tema.textTheme.labelLarge
                          ?.copyWith(color: cores.primary))),
            ]),
          ),
        ],
      ),
      const SizedBox(height: 6),
      Text(c.beneficio,
          style: tema.textTheme.titleSmall
              ?.copyWith(color: cores.primary, fontWeight: FontWeight.w700)),
      if (c.condicoes.isNotEmpty) ...[
        const SizedBox(height: 4),
        Wrap(spacing: 12, runSpacing: 4, children: [
          for (final condicao in c.condicoes)
            Text(condicao, style: tema.textTheme.bodySmall),
        ]),
      ],
      const SizedBox(height: 12),
      Wrap(spacing: 24, runSpacing: 8, children: [
        _Informacao(Icons.event_outlined, 'Válida até ${c.validade}'),
        _Informacao(Icons.receipt_long_outlined, c.cota),
      ]),
      if (c.limite > 0 && c.restantes != null) ...[
        const SizedBox(height: 10),
        Tooltip(
          message: '${c.limite - c.restantes!} de ${c.limite} usados',
          child: LinearProgressIndicator(
            value: 1 - c.restantes! / c.limite,
            borderRadius: BorderRadius.circular(4),
            semanticsLabel: 'Cota utilizada',
          ),
        ),
      ],
    ]);
  }
}

class _Informacao extends StatelessWidget {
  const _Informacao(this.icone, this.texto);
  final IconData icone;
  final String texto;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icone, size: 16, color: tema.colorScheme.onSurfaceVariant),
      const SizedBox(width: 6),
      Flexible(
          child: Text(texto,
              style: tema.textTheme.bodySmall
                  ?.copyWith(color: tema.colorScheme.onSurfaceVariant))),
    ]);
  }
}
