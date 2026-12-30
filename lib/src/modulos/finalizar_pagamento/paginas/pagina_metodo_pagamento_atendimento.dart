import 'dart:math' as math;
import 'widgets/cobranca_c6.dart';
import 'package:app/src/modulos/delivery/servicos/pix_delivery.dart';
import 'widgets/dialogo_enviar_chave_pix.dart';

import 'package:app/src/essencial/widgets/visual_atendimento.dart';
import 'package:app/src/modulos/cardapio/paginas/pagina_cardapio.dart';
import 'package:app/src/modulos/finalizar_pagamento/modelos/banco_pix_modelo.dart';
import 'package:app/src/modulos/finalizar_pagamento/modelos/fluxo_finalizacao_atendimento.dart';
import 'package:app/src/modulos/finalizar_pagamento/servicos/servico_finalizar_pagamento.dart';
import 'package:app/src/modulos/finalizar_pagamento/uteis/calculo_finalizacao_atendimento.dart';
import 'package:brasil_fields/brasil_fields.dart';
import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';

class PaginaMetodoPagamentoAtendimento extends StatefulWidget {
  final FluxoFinalizacaoAtendimento fluxo;
  final BancoPixModelo forma;

  const PaginaMetodoPagamentoAtendimento({
    super.key,
    required this.fluxo,
    required this.forma,
  });

  @override
  State<PaginaMetodoPagamentoAtendimento> createState() =>
      _PaginaMetodoPagamentoAtendimentoState();
}

enum _EtapaPagamento {
  metodo(1, 'Valor'),
  revisao(2, 'Revisão'),
  processando(3, 'Registro'),
  finalizada(3, 'Resultado', ResultadoFluxoAtendimento.finalizou),
  parcial(3, 'Resultado', ResultadoFluxoAtendimento.registrado),
  falha(3, 'Resultado', ResultadoFluxoAtendimento.recarregar);

  const _EtapaPagamento(this.passo, this.nome, [this.retorno]);
  final int passo;
  final String nome;
  final ResultadoFluxoAtendimento? retorno;
}

class _PaginaMetodoPagamentoAtendimentoState
    extends State<PaginaMetodoPagamentoAtendimento> {
  final _servico = Modular.get<ServicoFinalizarPagamento>();
  final _c6 = RecebimentoC6();
  late final TextEditingController _valorRecebido;
  late DateTime _vencimento;
  _EtapaPagamento _etapa = _EtapaPagamento.metodo;
  String _mensagemResultado = '';

  bool get _somenteCupom =>
      _idForma == 0 &&
      widget.fluxo.cupom != null &&
      _valorPagamentoCentavos == 0;
  String get _dataVencimento => '${_vencimento.day.toString().padLeft(2, '0')}/'
      '${_vencimento.month.toString().padLeft(2, '0')}/${_vencimento.year}';

  int get _idForma => int.tryParse(widget.forma.id) ?? 1;
  int get _taxaCliente => widget.forma.taxaCliente(_valorRegistradoCentavos);
  int get _valorPagamentoCentavos => widget.fluxo.valorPagamentoCentavos;
  int get _valorRecebidoCentavos => _idForma == 1
      ? centavosMonetarios(_valorRecebido.text)
      : _valorPagamentoCentavos;
  int get _trocoCentavos =>
      math.max(0, _valorRecebidoCentavos - _valorPagamentoCentavos);
  bool get _permiteDinheiroParcial =>
      _idForma == 1 &&
      widget.fluxo.modo == ModoRecebimentoAtendimento.porProduto;
  int get _valorRegistradoCentavos =>
      math.min(_valorRecebidoCentavos, _valorPagamentoCentavos);
  int get _faltaCentavos =>
      math.max(0, _valorPagamentoCentavos - _valorRecebidoCentavos);

  @override
  void initState() {
    super.initState();
    _valorRecebido = TextEditingController(
      text: valorDosCentavos(_valorPagamentoCentavos)
          .toStringAsFixed(2)
          .replaceAll('.', ','),
    );
    _vencimento = DateTime.now().add(const Duration(days: 1));
  }

  @override
  void dispose() {
    _valorRecebido.dispose();
    super.dispose();
  }

  Future<void> _escolherVencimento() async {
    final agora = DateTime.now();
    final primeira = DateTime(agora.year, agora.month, agora.day + 1);
    final data = await showDatePicker(
      context: context,
      initialDate: _vencimento,
      firstDate: primeira,
      lastDate: DateTime(agora.year + 5),
      helpText: 'Vencimento da conta',
    );
    if (data != null && mounted) setState(() => _vencimento = data);
  }

  void _mensagem(String texto) {
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(texto),
        backgroundColor: Theme.of(context).colorScheme.error,
        behavior: SnackBarBehavior.floating,
      ));
  }

  void _revisar() {
    if (_etapa != _EtapaPagamento.metodo) return;
    if (!_somenteCupom && _valorPagamentoCentavos <= 0) {
      _mensagem('Não há saldo para receber. Atualize a conta.');
      return;
    }
    if (_idForma == 1 && _valorRecebidoCentavos <= 0) {
      _mensagem('Informe um valor recebido maior que zero.');
      return;
    }
    if (_idForma == 1 &&
        _valorRecebidoCentavos < _valorPagamentoCentavos &&
        !_permiteDinheiroParcial) {
      _mensagem('O valor recebido em dinheiro é insuficiente.');
      return;
    }

    FocusScope.of(context).unfocus();
    ScaffoldMessenger.of(context).removeCurrentSnackBar();
    setState(() => _etapa = _EtapaPagamento.revisao);
  }

  void _voltarOuConcluir() {
    if (ModalRoute.of(context)?.isCurrent != true) return;
    if (_etapa == _EtapaPagamento.revisao) {
      setState(() => _etapa = _EtapaPagamento.metodo);
      return;
    }
    // Depois do envio, voltar também precisa comunicar o resultado à conta.
    final retorno = _etapa.retorno;
    if (retorno != null) {
      Navigator.pop(context, retorno);
    }
  }

  bool get _revisaoAtiva =>
      _etapa == _EtapaPagamento.revisao &&
      ModalRoute.of(context)?.isCurrent == true;

  void _editar() {
    if (!_revisaoAtiva) return;
    if (_idForma == 1 || _idForma == 2) {
      _voltarOuConcluir();
    } else {
      Navigator.pop(context);
    }
  }

  Future<void> _confirmar() async {
    if (!_revisaoAtiva) return;
    setState(() => _etapa = _EtapaPagamento.processando);
    Map<String, String>? comprovantes;
    try {
      if (widget.forma.exigeCobranca) {
        comprovantes = await _c6.receber(context,
            dio: _servico.dio,
            sessao: _servico.usuarioProvedor,
            forma: widget.forma,
            titulo: widget.fluxo.titulo,
            origem: widget.fluxo.tipo.nomeSimplificado,
            pedido: widget.fluxo.idAtendimento,
            cliente: widget.fluxo.idCliente,
            rascunho: widget.fluxo.produtosSelecionados.firstOrNull ?? widget.fluxo,
            ajustesDelivery: widget.fluxo.tipo != TipoCardapio.delivery ? null : {
              'taxa': _taxaCliente, 'desconto':widget.fluxo.valorDescontoCentavos,
              'acrescimo':widget.fluxo.valorAcrescimoCentavos,
              if (widget.fluxo.cupom != null) 'cupom':widget.fluxo.cupom,
              if (widget.fluxo.modo == ModoRecebimentoAtendimento.porPessoa) 'pessoas':widget.fluxo.quantidadePessoas,
              'base':widget.fluxo.baseInicialCentavos,
              if (widget.fluxo.modo == ModoRecebimentoAtendimento.porProduto)
                'itens':widget.fluxo.produtosSelecionados.map((p)=>itensPix(p.toMap())).toList(),
            },
            centavos: _valorRegistradoCentavos + _taxaCliente,
            offline: widget.fluxo.offline);
        if (!mounted) return;
        if (_c6.adiouPix) {
          Navigator.pop(context, ResultadoFluxoAtendimento.aguardandoPix);
          return;
        }
        if (comprovantes == null) {
          Navigator.pop(context);
          return;
        }
      }
      final perguntarEnvioChavePix = widget.fluxo.confirmarEnvioChavePixNaEntrega &&
          !widget.fluxo.offline &&
          widget.forma.permiteEnviarChavePix &&
          _valorRegistradoCentavos == widget.fluxo.saldoCentavos;
      final enviarChavePix =
          perguntarEnvioChavePix && await confirmarEnvioChavePix(context);
      if (!mounted) return;
      final resultado = await _servico.pagarContaAtendimento(
        taxaClienteCentavos: _taxaCliente,
        cobrancasC6: comprovantes,
        enviarChavePixDelivery: enviarChavePix,
        id: widget.fluxo.idAtendimento,
        salvarOffline: widget.fluxo.offline,
        nomeForma: widget.forma.nome,
        pagoConferidoCentavos: widget.fluxo.valorPagoCentavos,
        idComanda: widget.fluxo.idComanda,
        idMesa: widget.fluxo.idMesa,
        cliente: widget.fluxo.idCliente,
        tipo: widget.fluxo.tipo,
        valorLancamento: valorDosCentavos(_valorRecebidoCentavos),
        valorOriginal: valorDosCentavos(widget.fluxo.valorTotalCentavos),
        valorAPagar: valorDosCentavos(_valorPagamentoCentavos),
        troco: valorDosCentavos(_trocoCentavos),
        pagamentoSelecionado: _idForma,
        baseDivisaoInicialCentavos: widget.fluxo.baseInicialCentavos,
        quantidadePessoas:
            widget.fluxo.modo == ModoRecebimentoAtendimento.porPessoa
                ? widget.fluxo.quantidadePessoas
                : 1,
        vencimento: _idForma == 2 ? _vencimento : DateTime.now(),
        produtosParaFinalizar:
            widget.fluxo.modo == ModoRecebimentoAtendimento.porProduto
                ? widget.fluxo.produtosSelecionados
                : const [],
        modoProdutoParcial:
            widget.fluxo.modo == ModoRecebimentoAtendimento.porProduto,
        valorTaxaServico: widget.fluxo.valorTaxaServico,
        valorEntrega: widget.fluxo.valorEntrega,
        tipoEntrega: widget.fluxo.tipoEntrega,
        cupom: widget.fluxo.cupom,
        valorDesconto: valorDosCentavos(widget.fluxo.valorDescontoCentavos)
            .toStringAsFixed(2),
        valorAcrescimo: valorDosCentavos(widget.fluxo.valorAcrescimoCentavos)
            .toStringAsFixed(2),
      );
      if (!mounted) return;
      if (perguntarEnvioChavePix && resultado.sucesso && resultado.finalizou) {
        Navigator.pop(context, ResultadoFluxoAtendimento.finalizou);
        return;
      }
      setState(() {
        _mensagemResultado = comprovantes != null && !resultado.sucesso
            ? RecebimentoC6.avisoBaixa
            : resultado.mensagem;
        _etapa = !resultado.sucesso
            ? _EtapaPagamento.falha
            : resultado.finalizou
                ? _EtapaPagamento.finalizada
                : _EtapaPagamento.parcial;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _mensagemResultado = comprovantes != null
            ? RecebimentoC6.avisoBaixa
            : 'Não foi possível confirmar o recebimento. Confira o saldo antes de tentar novamente.';
        _etapa = _EtapaPagamento.falha;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final metodo = _etapa == _EtapaPagamento.metodo;
    final revisao = _etapa == _EtapaPagamento.revisao;
    final processando = _etapa == _EtapaPagamento.processando;
    final cor = switch (_etapa) {
      _EtapaPagamento.finalizada ||
      _EtapaPagamento.parcial =>
        VisualAtendimento.verde(context),
      _EtapaPagamento.falha => cs.error,
      _ => cs.primary,
    };

    return PopScope<ResultadoFluxoAtendimento>(
      canPop: metodo,
      onPopInvokedWithResult: (saiu, _) {
        if (!saiu) _voltarOuConcluir();
      },
      child: Scaffold(
        backgroundColor: VisualAtendimento.fundo(context),
        appBar: AppBar(
          backgroundColor: cs.inversePrimary,
          automaticallyImplyLeading: metodo,
          leading: revisao ? BackButton(onPressed: _voltarOuConcluir) : null,
          title: Row(children: [
            const Icon(Icons.point_of_sale_rounded),
            const SizedBox(width: 10),
            Expanded(
              child: Text(metodo ? 'Método de Pagamento' : 'Pagamento',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w700)),
            ),
          ]),
          bottom: PreferredSize(
            preferredSize: Size.fromHeight(
                MediaQuery.textScalerOf(context).scale(20) + 16),
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Row(children: [
                  Expanded(
                      child: Text(
                    _etapa.nome,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  )),
                  Text('${_etapa.passo} de 3'),
                ]),
              ),
              LinearProgressIndicator(
                value: processando ? null : _etapa.passo / 3,
                minHeight: 3,
                color: cor,
                backgroundColor: cs.primary.withValues(alpha: 0.12),
              ),
            ]),
          ),
        ),
        body: TweenAnimationBuilder<double>(
          key: ValueKey(_etapa),
          tween: Tween(begin: metodo ? 1.0 : 0.0, end: 1.0),
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          // Um segundo toque em Finalizar não deve confirmar durante a transição.
          builder: (_, valor, child) => IgnorePointer(
            ignoring: valor < 1,
            child: Opacity(
              opacity: valor,
              child: Transform.translate(
                  offset: Offset(0, 12 * (1 - valor)), child: child),
            ),
          ),
          child: Column(children: [
            Expanded(
              child: SafeArea(
                bottom: false,
                child: Align(
                  alignment: metodo ? Alignment.topCenter : Alignment.center,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 540),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
                      child: _conteudo(cs, cor),
                    ),
                  ),
                ),
              ),
            ),
            _rodape(cs),
          ]),
        ),
      ),
    );
  }

  List<Widget> _identificacao() => [
        _LinhaPagamento(
            icone: Icons.receipt_long_outlined,
            rotulo: 'Atendimento',
            valor: widget.fluxo.titulo),
        _LinhaPagamento(
            icone: Icons.payments_outlined,
            rotulo: 'Forma',
            valor: widget.forma.nome),
        if (widget.fluxo.cupom case final cupom?)
          _LinhaPagamento(
              icone: Icons.local_offer_outlined, rotulo: 'Cupom', valor: cupom),
        if (widget.fluxo.modo == ModoRecebimentoAtendimento.porPessoa)
          _LinhaPagamento(
              icone: Icons.groups_outlined,
              rotulo: 'Divisão',
              valor: '${widget.fluxo.quantidadePessoas} pessoas'),
      ];

  Widget _metodo(ColorScheme cs) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [
            cs.primaryContainer,
            cs.primaryContainer.withValues(alpha: 0.45),
          ]),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('A PAGAR',
              style: TextStyle(
                  color: cs.primary,
                  letterSpacing: 2,
                  fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          _ValorPagamento(centavos: _valorPagamentoCentavos + _taxaCliente, cor: cs.primary),
          if (_taxaCliente > 0) Text('Taxa de conveniência incluída · ${valorDosCentavos(_taxaCliente).obterReal()}'),
          const SizedBox(height: 12),
          ..._identificacao(),
        ]),
      ),
      const SizedBox(height: 20),
      if (_idForma == 1) ...[
        TextField(
          key: const ValueKey('valor_recebido_atendimento'),
          controller: _valorRecebido,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Valor recebido',
            prefixText: 'R\$ ',
            suffixIcon: IconButton(
              onPressed: () {
                _valorRecebido.clear();
                setState(() {});
              },
              icon: const Icon(Icons.close_rounded),
            ),
            border: const OutlineInputBorder(),
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        _DestaqueDinheiro(
          icone: Icons.savings_outlined,
          rotulo: 'Troco',
          valor: _trocoCentavos,
          cor: VisualAtendimento.verde(context),
        ),
        if (_permiteDinheiroParcial && _faltaCentavos > 0) ...[
          const SizedBox(height: 12),
          _DestaqueDinheiro(
            key: const ValueKey('falta_pagamento_produtos'),
            icone: Icons.pending_actions_outlined,
            rotulo: 'Falta para os produtos selecionados',
            valor: _faltaCentavos,
            cor: cs.primary,
          ),
        ],
      ],
      if (_idForma == 2)
        ListTile(
          tileColor: VisualAtendimento.superficie(context),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: cs.outlineVariant)),
          leading: const Icon(Icons.event_outlined),
          title: const Text('Vencimento da conta'),
          subtitle: Text(_dataVencimento),
          trailing: const Icon(Icons.edit_calendar_outlined),
          onTap: _escolherVencimento,
        ),
    ]);
  }

  Widget _conteudo(ColorScheme cs, Color cor) {
    final fluxo = widget.fluxo;
    final resumo = switch (_etapa) {
      _EtapaPagamento.metodo => null,
      _EtapaPagamento.revisao => (
          Icons.receipt_long_rounded,
          'Confirmar recebimento',
          _somenteCupom
              ? 'O cupom cobre o saldo. Confira os dados antes de finalizar.'
              : fluxo.offline
                  ? 'O pagamento será salvo neste aparelho e sincronizado quando a conexão voltar.'
                  : 'Confira o valor e a forma de pagamento.',
        ),
      _EtapaPagamento.processando => (
          Icons.hourglass_top_rounded,
          'Registrando pagamento',
          fluxo.offline
              ? 'Aguarde enquanto salvamos o recebimento neste aparelho.'
              : 'Aguarde a confirmação do servidor.',
        ),
      _EtapaPagamento.finalizada => (
          Icons.check_rounded,
          'Conta finalizada',
          fluxo.offline
              ? _mensagemResultado
              : switch (fluxo.tipo) {
                  TipoCardapio.comanda => 'A comanda foi liberada.',
                  TipoCardapio.mesa => 'A mesa foi liberada.',
                  TipoCardapio.delivery => 'Pagamento do delivery concluído.',
                  TipoCardapio.balcao => 'Venda de balcão concluída.',
                },
        ),
      _EtapaPagamento.parcial => (
          Icons.check_rounded,
          'Pagamento registrado',
          fluxo.offline
              ? _mensagemResultado
              : 'A conta continua aberta. Confira o saldo para receber o restante.',
        ),
      _EtapaPagamento.falha => (
          Icons.sync_problem_rounded,
          'Confira a conta novamente',
          _mensagemResultado,
        ),
    };
    if (resumo == null) return _metodo(cs);
    final (icone, titulo, mensagem) = resumo;

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Center(
        child: CircleAvatar(
          radius: 42,
          backgroundColor: cor.withValues(alpha: 0.10),
          child: CircleAvatar(
            backgroundColor: cor,
            radius: 31,
            child: Icon(icone, size: 36, color: _sobreCor(cor)),
          ),
        ),
      ),
      const SizedBox(height: 18),
      Semantics(
        header: true,
        liveRegion: true,
        child: Text(titulo,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w800)),
      ),
      const SizedBox(height: 6),
      Text(mensagem,
          textAlign: TextAlign.center,
          style:
              TextStyle(color: cs.onSurfaceVariant, fontSize: 15, height: 1.4)),
      const SizedBox(height: 24),
      Container(
        padding: const EdgeInsets.fromLTRB(18, 20, 18, 14),
        decoration: BoxDecoration(
          color: VisualAtendimento.superficie(context),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: cs.outlineVariant),
        ),
        child: Column(children: [
          Text('Valor do pagamento',
              style: TextStyle(color: cs.onSurfaceVariant)),
          const SizedBox(height: 4),
          _ValorPagamento(centavos: _valorRegistradoCentavos + _taxaCliente, cor: cor),
          if (_taxaCliente > 0) Text('Taxa de conveniência incluída · ${valorDosCentavos(_taxaCliente).obterReal()}'),
          const Divider(height: 30),
          ..._identificacao(),
          if (_idForma == 2)
            _LinhaPagamento(
                icone: Icons.event_outlined,
                rotulo: 'Vencimento',
                valor: _dataVencimento),
          if (_trocoCentavos > 0) ...[
            _LinhaPagamento(
                icone: Icons.money_rounded,
                rotulo: 'Em dinheiro',
                valor: valorDosCentavos(_valorRecebidoCentavos).obterReal()),
            _LinhaPagamento(
                icone: Icons.savings_outlined,
                rotulo: 'Troco:',
                valor: valorDosCentavos(_trocoCentavos).obterReal()),
          ],
          if (_permiteDinheiroParcial &&
              _faltaCentavos > 0 &&
              _etapa == _EtapaPagamento.revisao) ...[
            const Divider(height: 24),
            Text(
                'Restará ${valorDosCentavos(_faltaCentavos).obterReal()} para pagar os produtos selecionados.',
                style:
                    TextStyle(color: cs.primary, fontWeight: FontWeight.w600)),
          ],
        ]),
      ),
      if (_etapa == _EtapaPagamento.revisao) ...[
        const SizedBox(height: 10),
        TextButton.icon(
          onPressed: _editar,
          icon: const Icon(Icons.edit_outlined, size: 18),
          label: Text(_somenteCupom
              ? 'Editar cupom'
              : _idForma > 2
                  ? 'Trocar forma de pagamento'
                  : 'Editar pagamento'),
        ),
      ],
    ]);
  }

  Widget _rodape(ColorScheme cs) {
    final dados = switch (_etapa) {
      _EtapaPagamento.metodo => (
          'Finalizar',
          Icons.arrow_forward_rounded,
          _revisar
        ),
      _EtapaPagamento.revisao => ('Confirmar', Icons.check_rounded, _confirmar),
      _EtapaPagamento.falha => (
          'Atualizar conta',
          Icons.refresh_rounded,
          _voltarOuConcluir
        ),
      _EtapaPagamento.parcial => (
          'Conferir saldo',
          Icons.receipt_long_outlined,
          _voltarOuConcluir
        ),
      _EtapaPagamento.finalizada => (
          'Concluir',
          Icons.arrow_forward_rounded,
          _voltarOuConcluir
        ),
      _EtapaPagamento.processando => null,
    };
    if (dados == null) return const SizedBox.shrink();
    final (texto, icone, acao) = dados;
    final cor = _etapa == _EtapaPagamento.finalizada
        ? VisualAtendimento.verde(context)
        : cs.primary;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: VisualAtendimento.superficie(context),
        border: Border(top: BorderSide(color: cs.outlineVariant)),
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Align(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 540),
            child: FilledButton.icon(
              key: _etapa == _EtapaPagamento.metodo
                  ? const ValueKey('finalizar_pagamento_atendimento')
                  : ValueKey(_etapa),
              onPressed: acao,
              icon: Icon(icone),
              label: Text(texto,
                  style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.w800)),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(58),
                backgroundColor: cor,
                foregroundColor: _sobreCor(cor),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Color _sobreCor(Color cor) =>
    ThemeData.estimateBrightnessForColor(cor) == Brightness.dark
        ? Colors.white
        : Colors.black;

class _ValorPagamento extends StatelessWidget {
  const _ValorPagamento({required this.centavos, required this.cor});
  final int centavos;
  final Color cor;

  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(valorDosCentavos(centavos).obterReal(),
            style: TextStyle(
                color: cor, fontSize: 34, fontWeight: FontWeight.w900)),
      );
}

class _LinhaPagamento extends StatelessWidget {
  const _LinhaPagamento(
      {required this.icone, required this.rotulo, required this.valor});

  final IconData icone;
  final String rotulo;
  final String valor;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icone, size: 20, color: cs.onSurfaceVariant),
              const SizedBox(width: 8),
              Flexible(
                  child: Text(rotulo,
                      style: TextStyle(color: cs.onSurfaceVariant))),
            ]),
            Text(valor,
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          ],
        ),
      ),
    );
  }
}

class _DestaqueDinheiro extends StatelessWidget {
  const _DestaqueDinheiro(
      {super.key,
      required this.icone,
      required this.rotulo,
      required this.valor,
      required this.cor});

  final IconData icone;
  final String rotulo;
  final int valor;
  final Color cor;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: valor > 0 ? cor.withValues(alpha: 0.1) : cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: valor > 0 ? cor : cs.outlineVariant),
      ),
      child: _LinhaPagamento(
          icone: icone,
          rotulo: rotulo,
          valor: valorDosCentavos(valor).obterReal()),
    );
  }
}
