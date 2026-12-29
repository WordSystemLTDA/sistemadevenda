import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Só aparece quando o servidor não encontrou um pagador para o Pix.
class DadosPagadorPix extends StatefulWidget {
  const DadosPagadorPix({super.key, required this.gerar, required this.mensagem});
  final ValueChanged<Map<String, String>> gerar;
  final String mensagem;

  @override
  State<DadosPagadorPix> createState() => _DadosPagadorPixState();
}

class _DadosPagadorPixState extends State<DadosPagadorPix> {
  final _form = GlobalKey<FormState>();
  String _email = '', _documento = '';

  void _enviar() {
    if (_form.currentState?.validate() != true) return;
    widget.gerar({'email': _email, 'documento': _documento});
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.mensagem, style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 12),
          TextFormField(
            decoration: const InputDecoration(labelText: 'E-mail do pagador'),
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            onChanged: (v) => _email = v.trim(),
            validator: (_) => RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(_email) ? null : 'Confira o e-mail.',
          ),
          const SizedBox(height: 12),
          TextFormField(
            decoration: const InputDecoration(labelText: 'CPF ou CNPJ'),
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(14)],
            onChanged: (v) => _documento = v,
            validator: (_) => const {11, 14}.contains(_documento.length) ? null : 'Confira o documento.',
            onFieldSubmitted: (_) => _enviar(),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(onPressed: _enviar, icon: const Icon(Icons.pix), label: const Text('Gerar Pix')),
        ],
      ),
    );
  }
}
