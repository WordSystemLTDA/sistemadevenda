import 'package:app/src/modulos/cardapio/paginas/pagina_cardapio.dart';
import 'package:app/src/modulos/finalizar_pagamento/servicos/servico_finalizar_pagamento.dart';
import 'package:brasil_fields/brasil_fields.dart';
import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';

String percentualDescontoCupom(int desconto, int base) =>
    desconto > 0 && base > 0
        ? '${(desconto * 100 / base).toStringAsFixed(2).replaceAll('.', ',')}%'
        : '—';

class CampoDescontoDoCupom extends StatelessWidget {
  const CampoDescontoDoCupom(
      {super.key, required this.valor, required this.decoracao});

  final String valor;
  final InputDecoration decoracao;

  @override
  Widget build(BuildContext context) => TextFormField(
        key: ValueKey(valor),
        initialValue: valor,
        readOnly: true,
        canRequestFocus: false,
        decoration: decoracao,
        style: const TextStyle(fontWeight: FontWeight.w600),
      );
}

class CampoCupom extends StatefulWidget {
  final String id, cliente;
  final TipoCardapio tipo;
  final int baseCentavos;
  final String? impedimento;
  final void Function(String? codigo, int valor) aoAlterar;

  const CampoCupom(
      {super.key,
      required this.id,
      required this.cliente,
      required this.tipo,
      required this.baseCentavos,
      required this.aoAlterar,
      this.impedimento});

  @override
  State<CampoCupom> createState() => _CampoCupomState();
}

class _CampoCupomState extends State<CampoCupom> {
  final _texto = TextEditingController();
  bool _validando = false;
  int _valor = 0;
  String? _erro;

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          widget.impedimento == null &&
          widget.baseCentavos > 0 &&
          _texto.text.isEmpty) {
        _aplicar(automatico: true);
      }
    });
  }

  Future<void> _aplicar({bool automatico = false}) async {
    if (_validando) return;
    if (_valor > 0) {
      _texto.clear();
      setState(() => _valor = 0);
      widget.aoAlterar(null, 0);
      return;
    }
    final codigo = automatico ? 'OFERTA' : _texto.text.trim().toUpperCase();
    final dados = widget;
    setState(() {
      _erro = null;
      _validando = true;
    });
    try {
      if (dados.impedimento != null) throw StateError(dados.impedimento!);
      if (!RegExp(r'^[A-Z0-9]{3,10}$').hasMatch(codigo)) {
        throw StateError('Use de 3 a 10 letras ou números.');
      }
      final valor = await Modular.get<ServicoFinalizarPagamento>().validarCupom(
          id: dados.id,
          cliente: dados.cliente,
          tipo: dados.tipo,
          codigo: codigo,
          baseCentavos: dados.baseCentavos);
      if (!mounted) return;
      if (widget.impedimento != null ||
          widget.baseCentavos != dados.baseCentavos ||
          widget.cliente != dados.cliente ||
          widget.id != dados.id) {
        throw StateError('A conta mudou. Confira e aplique o cupom novamente.');
      }
      _texto.text = codigo;
      _valor = valor;
      widget.aoAlterar(codigo, valor);
    } on StateError catch (e) {
      if (!automatico) _erro = e.message;
    } catch (_) {
      if (!automatico) {
        _erro = 'Não foi possível consultar o cupom. Tente novamente.';
      }
    } finally {
      if (mounted) setState(() => _validando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(
            child: TextField(
          controller: _texto,
          readOnly: _validando || _valor > 0,
          textCapitalization: TextCapitalization.characters,
          onChanged: (texto) {
            if (_erro != null) setState(() => _erro = null);
            widget.aoAlterar(texto.trim().isEmpty ? null : texto.trim(), 0);
          },
          onSubmitted: (_) {
            if (_valor == 0) _aplicar();
          },
          decoration: const InputDecoration(
              labelText: 'Cupom de desconto',
              prefixIcon: Icon(Icons.local_offer_outlined),
              border: OutlineInputBorder()),
        )),
        const SizedBox(width: 8),
        OutlinedButton(
            onPressed: _validando ? null : _aplicar,
            child: Text(_validando
                ? 'Aguarde'
                : _valor > 0
                    ? 'Remover'
                    : 'Aplicar')),
      ]),
      if (_erro != null) Text(_erro!, style: TextStyle(color: cs.error)),
      if (_valor > 0)
        Text('Desconto do cupom: ${(_valor / 100).obterReal()}',
            style: TextStyle(color: cs.primary)),
    ]);
  }
}
