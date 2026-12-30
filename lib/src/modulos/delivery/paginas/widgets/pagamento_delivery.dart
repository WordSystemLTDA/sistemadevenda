import 'package:app/src/modulos/finalizar_pagamento/modelos/bancos_ativos_pdv_modelo.dart';
import 'package:app/src/modulos/finalizar_pagamento/modelos/banco_pix_modelo.dart';
import 'package:app/src/modulos/finalizar_pagamento/paginas/widgets/cobranca_c6.dart';
import 'package:app/src/modulos/delivery/servicos/fila_delivery_offline.dart';
import 'package:app/src/modulos/delivery/modelos/modelo_delivery.dart';
import 'package:app/src/modulos/delivery/servicos/servico_delivery.dart';
import 'package:brasil_fields/brasil_fields.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:app/src/modulos/recorrentes/modelos/modelo_recorrente.dart';
import 'package:app/src/modulos/recorrentes/servicos/servicos_recorrentes.dart';
import 'package:app/src/modulos/finalizar_pagamento/modelos/parcelas_modelo_pdv.dart';
import 'package:app/src/essencial/api/socket/server.dart';
import 'package:app/src/modulos/delivery/servicos/impressao_delivery.dart';
import 'package:flutter_modular/flutter_modular.dart';

Future<bool?> receberDelivery(
        BuildContext context, ServicoDelivery servico, String id,
        {bool confirmarRecorrente = false}) =>
    showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _PagamentoDelivery(
            servico: servico,
            id: id,
            confirmarRecorrente: confirmarRecorrente));

class _PagamentoDelivery extends StatefulWidget {
  final ServicoDelivery servico;
  final String id;
  final bool confirmarRecorrente;
  const _PagamentoDelivery(
      {required this.servico,
      required this.id,
      this.confirmarRecorrente = false});
  @override
  State<_PagamentoDelivery> createState() => _PagamentoDeliveryState();
}

class _PagamentoDeliveryState extends State<_PagamentoDelivery> {
  final _valor = TextEditingController();
  final _c6 = RecebimentoC6();
  final _adicionais = <int, BancoPixModelo>{};
  PedidoDelivery? _pedido;
  PagamentoRecorrente? _recorrencia;
  final _chavePagamento = ServicosRecorrentes.novaChave();
  Map<int, String> _formas = {
    1: 'Dinheiro',
    3: 'Cartão de débito',
    4: 'Cartão de crédito'
  };
  int _forma = 1;
  int get _taxaCliente => _adicionais[_forma]?.taxaCliente((valorDelivery(_valor.text) * 100).round()) ?? 0;
  DateTime _vencimentoConta = DateTime.now().add(const Duration(days: 1));
  bool _carregando = true, _salvando = false;
  String? _erro;
  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void dispose() {
    _valor.dispose();
    super.dispose();
  }

  Future<void> _carregar() async {
    setState(() {
      _erro = null;
      _carregando = true;
    });
    try {
      final pedido = await widget.servico.pedido(widget.id);
      if (pedido.pagamentoOnlineObrigatorio) {
        throw StateError('O pagamento deste pedido é confirmado pelo site.');
      }
      final recorrencia = await widget.servico.pagamentoRecorrente(widget.id);
      final offline = FilaDeliveryOffline.local(pedido.id);
      final bancos =
          await widget.servico.consultar('tela_nfe_saida/listar_bancos.php', {
        'id_empresa': widget.servico.usuario.usuario?.empresa,
        if (recorrencia == null && !offline) 'c6': '1',
      });
      if (!mounted) return;
      setState(() {
        _pedido = pedido;
        _recorrencia = recorrencia;
        final formas = BancosAtivosPdvModelo.fromMap(
                Map<String, dynamic>.from(bancos as Map))
            .paraFinalizar(offline: offline, recorrente: recorrencia != null);
        _adicionais
          ..clear()
          ..addEntries(formas.map((f) => MapEntry(int.parse(f.id), f)));
        _valor.text = pedido.restante.toStringAsFixed(2).replaceAll('.', ',');
        _formas = {
          1: 'Dinheiro',
          2: 'Conta',
          3: 'Cartão de débito',
          4: 'Cartão de crédito',
          for (final entrada in _adicionais.entries)
            entrada.key: entrada.value.nome,
        };
        if (recorrencia?.mensal == true) {
          _forma = 2;
        } else if (recorrencia?.definida == true &&
            _formas.containsKey(recorrencia!.forma)) {
          _forma = recorrencia.forma;
        }
      });
    } catch (_) {
      if (mounted) {
        setState(() => _erro = 'Não foi possível consultar o pagamento.');
      }
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  Future<void> _escolherVencimento() async {
    final hoje = DateUtils.dateOnly(DateTime.now());
    final amanha = DateTime(hoje.year, hoje.month, hoje.day + 1);
    final data = await showDatePicker(
      context: context,
      initialDate:
          _vencimentoConta.isBefore(amanha) ? amanha : _vencimentoConta,
      firstDate: amanha,
      lastDate: DateTime(hoje.year + 5, 12, 31),
    );
    if (data != null && mounted) setState(() => _vencimentoConta = data);
  }

  Future<void> _salvar() async {
    if (_salvando || _pedido == null) return;
    final valor = valorDelivery(_valor.text);
    if (valor <= 0 || !valor.isFinite) {
      setState(() => _erro = 'Informe um valor válido.');
      return;
    }
    setState(() {
      _salvando = true;
      _erro = null;
    });
    Map<String, String>? comprovantes;
    try {
      final atual = await widget.servico.pedido(widget.id);
      if (atual.pagamentoOnlineObrigatorio) {
        throw StateError('O pagamento deste pedido é confirmado pelo site.');
      }
      if ((atual.restante - _pedido!.restante).abs() > .009 ||
          atual.encerradoOperacional ||
          atual.pagamentoConcluido) {
        throw StateError(
            'O saldo do pedido mudou. Feche e abra o pagamento novamente.');
      }
      final vencimento =
          _forma == 2 ? _recorrencia?.vencimento ?? _vencimentoConta : null;
      if (vencimento != null &&
          _recorrencia?.vencimento == null &&
          !DateUtils.dateOnly(vencimento)
              .isAfter(DateUtils.dateOnly(DateTime.now()))) {
        throw StateError('Selecione um vencimento posterior a hoje.');
      }
      final adicional = _adicionais[_forma];
      if (adicional != null && adicional.exigeCobranca) {
        if (!mounted) return;
        if (valor > atual.restante + .001) {
          throw StateError('O pagamento integrado não permite troco.');
        }
        comprovantes = await _c6.receber(context,
            dio: widget.servico.dio,
            sessao: widget.servico.usuario,
            forma: adicional,
            titulo: 'Delivery #${atual.numero}',
            origem: 'delivery',
            pedido: atual.id,
            ajustesDelivery: {'taxa':_taxaCliente,'recorrente':widget.confirmarRecorrente},
            centavos: (valor * 100).round() + _taxaCliente,
            offline: FilaDeliveryOffline.local(atual.id));
        if (mounted && _c6.adiouPix) {
          Navigator.pop(context, true);
          return;
        }
        if (!mounted || comprovantes == null) return;
      }
      final resposta = await widget.servico.pagar(atual, _forma, valor,
          taxaClienteCentavos: _taxaCliente,
          cobrancasC6: comprovantes,
          chavePagamento: _chavePagamento,
          nomePagamento: _formas[_forma],
          confirmarRecorrente: widget.confirmarRecorrente,
          dataLancamento: vencimento == null
              ? null
              : DateFormat('yyyy-MM-dd').format(vencimento),
          parcelasLista: _forma == 2 && vencimento != null
              ? [
                  ParcelasModelo(
                      parcela: '1',
                      valor: valor.toStringAsFixed(2),
                      vencimento: DateFormat('yyyy-MM-dd').format(vencimento))
                ]
              : const []);
      final preparo = resposta['preparoRecorrente'];
      if (preparo is Map &&
          preparo['enviar'] == true &&
          '${preparo['chave'] ?? ''}'.isNotEmpty) {
        final server = Modular.get<Server>();
        try {
          final configuracao = await widget.servico.configuracao();
          if (configuracao.imprimirPreparo) {
            await ImpressaoDelivery.imprimir(widget.servico, server, atual,
                preparo: true,
                config: configuracao,
                chaveRecorrente: '${preparo['chave']}');
          }
        } catch (erro) {
          server.avisarFalhaImpressao(erro);
        }
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => _erro = comprovantes != null
            ? RecebimentoC6.avisoBaixa
            : e is StateError
                ? e.message.toString()
                : 'Pagamento sem confirmação. Confira os lançamentos antes de tentar novamente.');
      }
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pedido = _pedido;
    final troco = pedido != null && _forma == 1
        ? valorDelivery(_valor.text) - pedido.restante
        : 0.0;
    return PopScope(
        canPop: !_salvando,
        child: AlertDialog(
          scrollable: true,
          title: const Text('Receber pagamento'),
          content: SizedBox(
              width: 420,
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_carregando) const LinearProgressIndicator(),
                    if (pedido != null) ...[
                      Text('Pedido #${pedido.numero} · ${pedido.nome}'),
                      const SizedBox(height: 12),
                      Text('Total ${pedido.total.obterReal()}'),
                      Text('Recebido ${pedido.pago.obterReal()}'),
                      const SizedBox(height: 8),
                      Text('A receber ${pedido.restante.obterReal()}',
                          style: const TextStyle(
                              fontSize: 20, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 20),
                      if (_recorrencia != null) ...[
                        Text(_recorrencia!.resumo),
                        if (_recorrencia!.vencimento != null && _forma == 2)
                          Text(
                              'Vencimento: ${DateFormat('dd/MM/yyyy').format(_recorrencia!.vencimento!)}'),
                        const SizedBox(height: 12),
                      ],
                      DropdownButtonFormField<int>(
                          initialValue: _forma,
                          isExpanded: true,
                          decoration: const InputDecoration(
                              labelText: 'Forma de pagamento',
                              border: OutlineInputBorder()),
                          items: [
                            for (final f in _formas.entries)
                              DropdownMenuItem(
                                  value: f.key, child: Text(f.value))
                          ],
                          onChanged: _salvando || _recorrencia?.mensal == true
                              ? null
                              : (v) => setState(() => _forma = v!)),
                      const SizedBox(height: 16),
                      TextField(
                          controller: _valor,
                          enabled: !_salvando,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          textInputAction: TextInputAction.done,
                          onChanged: (_) => setState(() {}),
                          onSubmitted: (_) =>
                              FocusManager.instance.primaryFocus?.unfocus(),
                          decoration: InputDecoration(
                              labelText: _forma == 2
                                  ? 'Valor em conta'
                                  : 'Valor recebido',
                              prefixText: 'R\$ ',
                              border: OutlineInputBorder())),
                      if (_taxaCliente > 0) ...[
                        Text('Taxa de conveniência · ${(_taxaCliente / 100).obterReal()}'),
                        Text('Total a cobrar · ${(valorDelivery(_valor.text) + _taxaCliente / 100).obterReal()}', style: Theme.of(context).textTheme.titleMedium),
                      ],
                      if (_forma == 2 && _recorrencia?.vencimento == null)
                        TextButton.icon(
                          onPressed: _salvando ? null : _escolherVencimento,
                          icon: const Icon(Icons.calendar_today_outlined),
                          label: Text(
                              'Vencimento ${DateFormat('dd/MM/yyyy').format(_vencimentoConta)}'),
                        ),
                      if (troco > .009)
                        Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Text('Troco ${troco.obterReal()}')),
                    ],
                    if (_erro != null)
                      Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(_erro!,
                              style: TextStyle(
                                  color: Theme.of(context).colorScheme.error))),
                    if (_erro != null && pedido == null)
                      TextButton.icon(
                          onPressed: _carregar,
                          icon: const Icon(Icons.refresh),
                          label: const Text('Tentar novamente')),
                  ])),
          actions: [
            TextButton(
                onPressed: _salvando ? null : () => Navigator.pop(context),
                child: const Text('Fechar')),
            FilledButton.icon(
                onPressed: _carregando ||
                        _salvando ||
                        pedido == null ||
                        pedido.restante <= .009
                    ? null
                    : _salvar,
                icon: const Icon(Icons.check),
                label: Text(_salvando
                    ? 'Confirmando...'
                    : _forma == 2
                        ? 'Lançar em Conta'
                        : 'Confirmar'))
          ],
        ));
  }
}
