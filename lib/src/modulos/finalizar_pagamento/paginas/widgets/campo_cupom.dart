import 'package:app/src/modulos/cardapio/paginas/pagina_cardapio.dart';
import 'package:app/src/modulos/finalizar_pagamento/paginas/pagina_promocoes_pagamento.dart';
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
  final ValueChanged<bool>? aoValidar;
  final void Function(String? codigo, int valor) aoAlterar;

  const CampoCupom(
      {super.key,
      required this.id,
      required this.cliente,
      required this.tipo,
      required this.baseCentavos,
      required this.aoAlterar,
      this.aoValidar,
      this.impedimento});

  @override
  State<CampoCupom> createState() => _CampoCupomState();
}

class _CampoCupomState extends State<CampoCupom>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  final _texto = TextEditingController();
  bool _validando = false;
  int _valor = 0;
  CupomValidado? _cupomValidado;
  String? _erro;

  @override
  void didUpdateWidget(covariant CampoCupom oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_valor == 0 || !_mudouConta(oldWidget)) return;
    _valor = 0;
    _cupomValidado = null;
    final codigo = _texto.text;
    _erro = 'A conta mudou. Confira e aplique o cupom novamente.';
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _valor == 0 && _texto.text == codigo) widget.aoAlterar(codigo, 0);
    });
  }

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

  Future<void> _buscarPromocoes() async {
    if (_validando) return;
    final dados = widget;
    if (dados.impedimento != null) {
      setState(() => _erro = dados.impedimento);
      return;
    }
    final servico = Modular.get<ServicoFinalizarPagamento>();
    FocusScope.of(context).unfocus();
    final codigo = await Navigator.of(context).push<String>(
      MaterialPageRoute(
          builder: (_) => PaginaPromocoesPagamento(
                codigoAplicado: _valor > 0 ? _texto.text : null,
                consultar: () => servico.listarPromocoes(
                  id: dados.id,
                  cliente: dados.cliente,
                  tipo: dados.tipo,
                  baseCentavos: dados.baseCentavos,
                ),
              )),
    );
    if (!mounted || codigo == null) return;
    if (_mudouConta(dados)) {
      setState(() => _erro = 'A conta mudou. Confira as promoções novamente.');
      return;
    }
    await _aplicar(selecionado: codigo);
  }

  bool _mudouConta(CampoCupom dados) =>
      widget.impedimento != null ||
      widget.tipo != dados.tipo ||
      widget.baseCentavos != dados.baseCentavos ||
      widget.cliente != dados.cliente ||
      widget.id != dados.id;

  void _remover() {
    _texto.clear();
    setState(() {
      _valor = 0;
      _cupomValidado = null;
      _erro = null;
    });
    widget.aoAlterar(null, 0);
  }

  Future<void> _aplicar({bool automatico = false, String? selecionado}) async {
    if (_validando || (_valor > 0 && selecionado == null)) return;
    final codigo =
        automatico ? 'OFERTA' : selecionado ?? _texto.text.trim().toUpperCase();
    if (selecionado != null && _valor == 0) {
      _texto.text = selecionado;
      widget.aoAlterar(selecionado, 0);
    }
    final dados = widget;
    setState(() {
      _erro = null;
      _validando = true;
    });
    widget.aoValidar?.call(true);
    try {
      if (dados.impedimento != null) throw StateError(dados.impedimento!);
      if (!RegExp(r'^[A-Z0-9]{3,10}$').hasMatch(codigo)) {
        throw StateError('Use de 3 a 10 letras ou números.');
      }
      final resultado = await Modular.get<ServicoFinalizarPagamento>().validarCupom(
          id: dados.id,
          cliente: dados.cliente,
          tipo: dados.tipo,
          codigo: codigo,
          baseCentavos: dados.baseCentavos);
      if (!mounted) return;
      if (_mudouConta(dados)) {
        throw StateError('A conta mudou. Confira e aplique o cupom novamente.');
      }
      _texto.text = codigo;
      _valor = resultado.desconto;
      _cupomValidado = resultado;
      widget.aoAlterar(codigo, resultado.desconto);
    } on StateError catch (e) {
      if (!automatico) _erro = e.message;
    } catch (_) {
      if (!automatico) {
        _erro = 'Não foi possível consultar o cupom. Tente novamente.';
      }
    } finally {
      if (mounted) {
        setState(() => _validando = false);
        widget.aoValidar?.call(false);
      }
    }
  }


  Widget _entrada() => TextField(
        controller: _texto,
        readOnly: _validando,
        textCapitalization: TextCapitalization.characters,
        onChanged: (texto) {
          if (_erro != null) setState(() => _erro = null);
          widget.aoAlterar(texto.trim().isEmpty ? null : texto.trim(), 0);
        },
        onSubmitted: (_) => _aplicar(),
        decoration: InputDecoration(
          labelText: 'Cupom de desconto',
          floatingLabelBehavior: FloatingLabelBehavior.always,
          border: const OutlineInputBorder(),
        ),
      );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final tema = Theme.of(context);
    final aplicado = _valor > 0;
    final minimo = _cupomValidado?.valorMinimo ?? 0;
    final maximo = _cupomValidado?.descontoMaximo ?? 0;
    final escala = MediaQuery.textScalerOf(context);
    final estiloAcao = OutlinedButton.styleFrom(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      minimumSize: const Size(84, 52),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      side: BorderSide(color: tema.colorScheme.outline),
    );
    final buscar = OutlinedButton.icon(
      style: estiloAcao,
      onPressed: _validando ? null : _buscarPromocoes,
      icon: const Icon(Icons.search_rounded, size: 16),
      label: const Text('Buscar Cupons'),
    );
    final botao = OutlinedButton(
      style: estiloAcao,
      onPressed: _validando ? null : (aplicado ? _remover : _aplicar),
      child: _validando
          ? const SizedBox.square(
              dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
          : Text(aplicado ? 'Remover' : 'Aplicar'),
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      LayoutBuilder(builder: (context, limites) {
        final campo = SizedBox(
          height: 32 + escala.scale(24),
          child: aplicado ? CupomAplicado(codigo: _texto.text) : _entrada(),
        );
        final acoes = Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          runSpacing: 8,
          children: [buscar, SizedBox(width: escala.scale(84), child: botao)],
        );
        if (limites.maxWidth >= escala.scale(380)) {
          return Row(children: [
            Expanded(child: campo),
            const SizedBox(width: 8),
            acoes,
          ]);
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          campo,
          const SizedBox(height: 8),
          acoes,
        ]);
      }),
      if (aplicado) DescontoAplicado(centavos: _valor),
      if (minimo > 0 || maximo > 0)
        Text(
          [
            if (minimo > 0) 'Compra mínima de ${(minimo / 100).obterReal()}',
            if (maximo > 0) 'Desconto de até ${(maximo / 100).obterReal()}',
          ].join(' · '),
          style: tema.textTheme.bodySmall,
        ),
      if (_erro != null)
        Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(_erro!,
                style: tema.textTheme.bodySmall
                    ?.copyWith(color: tema.colorScheme.error))),
    ]);
  }
}

class CupomAplicado extends StatelessWidget {
  const CupomAplicado({super.key, required this.codigo});
  final String codigo;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final verde = tema.brightness == Brightness.dark
        ? Colors.greenAccent.shade100
        : Colors.green.shade800;
    return LayoutBuilder(builder: (context, limites) {
      final largura =
          limites.maxWidth * 14 / MediaQuery.textScalerOf(context).scale(14);
      final borda = OutlineInputBorder(
          borderSide: BorderSide(color: verde.withValues(alpha: 0.55)));
      return InputDecorator(
        decoration: InputDecoration(
          labelText: 'Cupom de desconto',
          labelStyle: TextStyle(color: verde),
          filled: true,
          fillColor: verde.withValues(alpha: 0.07),
          border: borda,
          enabledBorder: borda,
          contentPadding:
              const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
        ),
        child: Row(children: [
          if (largura >= 260) ...[
            Icon(Icons.confirmation_number_outlined, size: 18, color: verde),
            const SizedBox(width: 8),
          ],
          Expanded(
              child: Text(codigo,
                  style: tema.textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700))),
          const SizedBox(width: 4),
          Icon(Icons.check_circle_rounded,
              color: verde,
              size: 18,
              semanticLabel: largura < 220 ? 'Aplicado' : null),
          if (largura >= 220) ...[
            const SizedBox(width: 4),
            Text('Aplicado',
                style: tema.textTheme.labelMedium?.copyWith(color: verde)),
          ],
        ]),
      );
    });
  }
}

class DescontoAplicado extends StatelessWidget {
  const DescontoAplicado({super.key, required this.centavos});
  final int centavos;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text('Desconto aplicado de ${(centavos / 100).obterReal()}',
          style: tema.textTheme.bodySmall
              ?.copyWith(color: tema.colorScheme.primary)),
    );
  }
}
