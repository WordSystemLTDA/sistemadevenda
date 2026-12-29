import 'package:brasil_fields/brasil_fields.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class EnvioPixWhatsapp extends StatefulWidget {
  final Future<Map<String, dynamic>> Function(String destino, [String? celular]) acao;
  final bool Function() ativa;
  final String resumo;
  const EnvioPixWhatsapp(
      {super.key,
      required this.acao,
      required this.ativa,
      required this.resumo});

  @override
  State<EnvioPixWhatsapp> createState() => _EnvioPixWhatsappState();
}

class _EnvioPixWhatsappState extends State<EnvioPixWhatsapp> {
  final _telefone = TextEditingController();
  String _cliente = '', _celular = '', _erro = '';
  String? _avisoEnvio;
  bool _outro = false, _carregando = true, _enviando = false;

  String get _numero =>
      _outro ? _telefone.text.replaceAll(RegExp(r'\D'), '') : _celular;
  bool get _valido =>
      RegExp(r'^[1-9]\d(?:9\d{8}|[2-5]\d{7})$').hasMatch(_numero);

  @override
  void initState() {
    super.initState();
    _consultar();
  }

  @override
  void dispose() {
    _telefone.dispose();
    super.dispose();
  }

  Future<void> _consultar() async {
    try {
      final dados = await widget.acao('consultar');
      if (!mounted) return;
      _cliente = dados['nome']?.toString() ?? '';
      _celular = dados['celular']?.toString() ?? '';
    } catch (_) {
      if (!mounted) return;
      _erro = 'Não foi possível consultar o contato do cliente.';
    }
    setState(() {
      _outro = _celular.isEmpty;
      _carregando = false;
    });
  }

  Future<void> _enviar() async {
    if (_enviando || !_valido || !widget.ativa()) return;
    setState(() {
      _enviando = true;
      _erro = '';
    });
    try {
      final dados =
          await widget.acao(_outro ? 'outro' : 'cliente', _numero);
      if (!mounted) return;
      if (dados['estado_envio'] == 'registro_indisponivel' ||
          dados['estado_envio'] == 'confirmacao_indisponivel') {
        setState(() {
          _enviando = false;
          _avisoEnvio = dados['mensagem']?.toString() ??
              'Confira a conversa antes de reenviar o Pix.';
        });
        return;
      }
      if (dados['enviado'] != true) throw const FormatException();
      Navigator.pop(context, true);
    } catch (erro) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _erro = erro is StateError
            ? erro.message
            : 'Envio não confirmado. Confira o WhatsApp antes de repetir.';
      });
    }
  }

  Widget _destino(bool outro, String nome, String? subtitulo, bool habilitado) {
    final selecionado = outro == _outro;
    final cores = Theme.of(context).colorScheme;
    return ListTile(
      enabled: habilitado && !_enviando,
      selected: selecionado,
      selectedTileColor: cores.primaryContainer.withValues(alpha: .3),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
              color: selecionado ? cores.primary : cores.outlineVariant)),
      leading: Icon(selecionado
          ? Icons.radio_button_checked
          : Icons.radio_button_unchecked),
      title: Text(nome),
      subtitle: subtitulo == null ? null : Text(subtitulo),
      onTap: () => setState(() {
        _outro = outro;
        _erro = '';
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_avisoEnvio != null) {
      return AlertDialog(
        scrollable: true,
        title: const Text('Pix pelo WhatsApp'),
        content: Semantics(liveRegion: true, child: Text(_avisoEnvio!)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Fechar')),
        ],
      );
    }
    final tema = Theme.of(context);
    return PopScope(
        canPop: !_enviando,
        child: AlertDialog(
          scrollable: true,
          title: const Text('Enviar Pix pelo WhatsApp'),
          content: SizedBox(
              width: 380,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(widget.resumo, style: tema.textTheme.titleMedium),
                    const SizedBox(height: 6),
                    const Text(
                        'O contato receberá o valor e o botão “Copiar Pix” no WhatsApp.'),
                    const SizedBox(height: 16),
                    if (_carregando)
                      const LinearProgressIndicator()
                    else ...[
                      _destino(
                          false,
                          _cliente.isEmpty ? 'Cliente' : _cliente,
                          _celular.isEmpty
                              ? 'Sem celular válido no cadastro'
                              : UtilBrasilFields.obterTelefone(_celular),
                          _celular.isNotEmpty),
                      const SizedBox(height: 8),
                      _destino(true, 'Outro destinatário', null, true),
                      if (_outro) ...[
                        const SizedBox(height: 16),
                        TextField(
                          controller: _telefone,
                          enabled: !_enviando,
                          keyboardType: TextInputType.phone,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            TextInputFormatter.withFunction((_, valor) {
                              final n = valor.text;
                              if (n.length > 11 && n.startsWith('55')) {
                                return TextEditingValue(
                                    text: n.substring(2),
                                    selection: TextSelection.collapsed(
                                        offset: n.length - 2));
                              }
                              return valor;
                            }),
                            TelefoneInputFormatter(),
                          ],
                          decoration: InputDecoration(
                              labelText: 'Celular com DDD',
                              hintText: '(00) 00000-0000',
                              errorText: _numero.length >= 11 && !_valido
                                  ? 'Confira o número e o DDD.'
                                  : null,
                              prefixIcon:
                                  const Icon(Icons.phone_android_outlined),
                              border: const OutlineInputBorder()),
                          onChanged: (_) => setState(() => _erro = ''),
                          onSubmitted: (_) => _enviar(),
                        ),
                      ],
                    ],
                    if (_erro.isNotEmpty)
                      Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Text(_erro,
                              style: TextStyle(color: tema.colorScheme.error))),
                  ])),
          actions: [
            TextButton(
                onPressed: _enviando ? null : () => Navigator.pop(context),
                child: const Text('Cancelar')),
            FilledButton.icon(
                onPressed: _enviando || !_valido ? null : _enviar,
                icon: const Icon(Icons.send_outlined),
                label: Text(_enviando ? 'Enviando…' : 'Enviar Pix')),
          ],
        ));
  }
}
