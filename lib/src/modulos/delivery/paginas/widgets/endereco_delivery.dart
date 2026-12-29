import 'package:app/src/modulos/delivery/paginas/widgets/campo_bairro_entrega.dart';
import 'package:app/src/modulos/delivery/modelos/configuracao_endereco_cliente.dart';
import 'package:app/src/modulos/delivery/servicos/servico_delivery.dart';
import 'package:flutter/material.dart';

class EnderecoDelivery extends StatefulWidget {
  final ServicoDelivery servico;
  final String cliente;
  final Map<String, dynamic>? endereco;
  final bool permitirDefinirPadrao;
  final ValueChanged<Map<String, dynamic>>? aoSalvar;
  const EnderecoDelivery({
    super.key,
    required this.servico,
    required this.cliente,
    this.endereco,
    this.permitirDefinirPadrao = true,
    this.aoSalvar,
  });
  @override
  State<EnderecoDelivery> createState() => _EnderecoDeliveryState();
}

class _EnderecoDeliveryState extends State<EnderecoDelivery> {
  Map<String, String>? _bairrosEntrega;
  String? _idBairro;
  final _form = GlobalKey<FormState>();
  final _campos = {
    for (final k in [
      'cep',
      'endereco',
      'numero',
      'bairro',
      'complemento',
      'cidade',
      'uf'
    ])
      k: TextEditingController()
  };
  bool _salvando = false,
      _padrao = false,
      _sitio = false,
      _carregandoPadrao = true;
  bool _temOutroEnderecoPadrao = false;
  bool _bloquearCidade = false;
  String? _erro;

  @override
  void initState() {
    super.initState();
    _preencherEnderecoExistente();
    _carregarPadraoEndereco();
  }

  @override
  void dispose() {
    for (final c in _campos.values) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _editando =>
      (widget.endereco?['id']?.toString().trim().isNotEmpty ?? false);

  void _preencherEnderecoExistente() {
    final endereco = widget.endereco;
    if (endereco == null) return;
    _preencherSeVazio('cep', _valor(endereco, ['cep']));
    _preencherSeVazio('endereco', _valor(endereco, ['endereco']));
    _preencherSeVazio('numero', _valor(endereco, ['numero']));
    _preencherSeVazio('bairro', _valor(endereco, ['bairro']));
    _preencherSeVazio('complemento', _valor(endereco, ['complemento']));
    _preencherSeVazio('cidade', _valor(endereco, ['cidade']));
    _preencherSeVazio('uf', _valor(endereco, ['estado', 'uf']));
    _padrao = _ehPadrao(endereco['padrao']);
    _sitio = _valor(endereco, ['tipolocalentrega']) == 'Sitio';
  }

  Future<void> _carregarPadraoEndereco() async {
    ConfiguracaoEnderecoCliente? configuracao;
    List<Map<String, dynamic>>? outrosEnderecosPadrao;
    try {
      final resposta =
          await widget.servico.consultar('config_clientes/listar_cliente.php');
      configuracao = ConfiguracaoEnderecoCliente.fromResposta(resposta);
    } catch (_) {
      // Se a configuracao padrao nao vier, o usuario segue preenchendo manualmente.
    }

    try {
      if (widget.permitirDefinirPadrao) {
        outrosEnderecosPadrao = await _buscarOutrosEnderecosPadrao();
      }
    } catch (_) {
      // Se a consulta falhar, mantem a escolha manual do usuario.
    } finally {
      if (mounted) {
        setState(() {
          if (configuracao != null) {
            _bairrosEntrega = configuracao.bairrosEntrega;
            _idBairro = widget.endereco?['idbairro']?.toString();
            _preencherSeVazio('cep', configuracao.cep);
            _preencherSeVazio('cidade', configuracao.cidade);
            _preencherSeVazio('uf', configuracao.uf);
            _bloquearCidade = configuracao.bloquearCidade;
          }
          if (outrosEnderecosPadrao != null) {
            _temOutroEnderecoPadrao = outrosEnderecosPadrao.isNotEmpty;
          }
          if (widget.permitirDefinirPadrao &&
              !_editando &&
              outrosEnderecosPadrao?.isEmpty == true) {
            _padrao = true;
          }
          _carregandoPadrao = false;
        });
      }
    }
  }

  Future<List<Map<String, dynamic>>> _buscarOutrosEnderecosPadrao() async {
    final resposta = await widget.servico
        .consultar('enderecos_clientes/listar_por_cliente.php', {
      'cliente': widget.cliente,
      'pesquisa': '',
    });
    final enderecos = resposta is List ? resposta : const [];
    final idAtual = widget.endereco?['id']?.toString().trim() ?? '';
    return [
      for (final endereco in enderecos)
        if (endereco is Map &&
            (endereco['id']?.toString().trim() ?? '') != idAtual &&
            _ehPadrao(endereco['padrao']))
          Map<String, dynamic>.from(endereco)
    ];
  }

  Future<bool> _confirmarTrocaEnderecoPadrao() async {
    final confirmar = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Alterar endereço padrão?'),
        content: const Text(
            'Este cliente já possui um endereço padrão. Deseja mudar o endereço padrão para este endereço atual?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Não'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Sim, alterar'),
          ),
        ],
      ),
    );
    return confirmar == true;
  }

  bool _ehPadrao(Object? valor) {
    return _valorAtivo(valor);
  }

  bool _valorAtivo(Object? valor) {
    final texto = valor?.toString().trim().toLowerCase() ?? '';
    return texto == 'sim' || texto == 's' || texto == '1' || texto == 'true';
  }

  String _valor(Map<String, dynamic> dados, List<String> chaves) {
    for (final chave in chaves) {
      final valor = dados[chave]?.toString().trim() ?? '';
      if (valor.isNotEmpty) return valor;
    }
    return '';
  }

  void _preencherSeVazio(String campo, String valor) {
    final controller = _campos[campo];
    if (controller == null ||
        valor.isEmpty ||
        controller.text.trim().isNotEmpty) {
      return;
    }
    controller.text = campo == 'uf' ? valor.toUpperCase() : valor;
  }

  Future<void> _salvar() async {
    if (_salvando || _carregandoPadrao || !_form.currentState!.validate()) {
      return;
    }
    var salvarComoPadrao = widget.permitirDefinirPadrao && _padrao;
    var substituirPadrao = false;
    if (salvarComoPadrao && _temOutroEnderecoPadrao) {
      substituirPadrao = await _confirmarTrocaEnderecoPadrao();
      if (!mounted) return;
      salvarComoPadrao = substituirPadrao;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _salvando = true;
      _padrao = salvarComoPadrao;
      _erro = null;
    });
    try {
      // A API39 troca o padrão na mesma transação que salva o endereço.
      // Uma falha não deve desmarcar o endereço anterior em outra requisição.
      final campos = <String, dynamic>{
        for (final e in _campos.entries) e.key: e.value.text.trim(),
        if (_bairrosEntrega != null) 'idBairro': _idBairro,
        'uf': _campos['uf']!.text.trim().toUpperCase(),
        'id': widget.endereco?['id']?.toString() ?? '',
        'idCliente': widget.cliente,
        'padrao': salvarComoPadrao ? 'Sim' : 'Não',
        'tipoLocalEntrega': _sitio ? 'Sitio' : 'Normal',
        'substituirPadrao': substituirPadrao,
        'podeInserirNovaCidade': true,
      };
      final resposta =
          await widget.servico.salvar('clientes/inserir_endereco.php', campos);
      if (!mounted) return;
      final dados = resposta['dados'];
      widget.aoSalvar?.call({
        ...campos,
        'id': (dados is Map ? dados['idEndereco'] : null)?.toString() ??
            widget.endereco?['id']?.toString() ??
            '',
      });
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _salvando = false;
          _erro = e is StateError
              ? e.message.toString()
              : 'Não foi possível salvar o endereço.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !_salvando,
      child: Scaffold(
        appBar: AppBar(
            title: Text(_editando ? 'Editar endereço' : 'Novo endereço'),
            backgroundColor: Theme.of(context).colorScheme.inversePrimary),
        bottomNavigationBar: SafeArea(
            top: false,
            minimum: const EdgeInsets.all(16),
            child: FilledButton.icon(
                onPressed: _salvando || _carregandoPadrao ? null : _salvar,
                icon: _carregandoPadrao || _salvando
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.check),
                label: Text(_carregandoPadrao
                    ? 'Carregando dados...'
                    : _salvando
                        ? 'Salvando...'
                        : _editando
                            ? 'Salvar alterações'
                            : 'Salvar endereço'))),
        body: Center(
            child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 700),
                child: Form(
                    key: _form,
                    child: ListView(
                        padding: const EdgeInsets.all(16),
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        children: [
                          for (final campo in const [
                            ('cep', 'CEP', false),
                            ('endereco', 'Rua / avenida', true),
                            ('numero', 'Número', true),
                            ('complemento', 'Complemento', false),
                            ('bairro', 'Bairro', false),
                            ('cidade', 'Cidade', false),
                            ('uf', 'UF', false)
                          ])
                            Padding(
                                padding: const EdgeInsets.only(bottom: 16),
                                child: campo.$1 == 'bairro' &&
                                        _bairrosEntrega != null
                                    ? CampoBairroEntrega(
                                        bairros: _bairrosEntrega!,
                                        id: _idBairro,
                                        habilitado: !_salvando,
                                        aoSelecionar: (id) {
                                          _idBairro = id;
                                          _campos['bairro']!.text =
                                              _bairrosEntrega![id] ?? '';
                                        },
                                      )
                                    : TextFormField(
                                        key: ValueKey('endereco-${campo.$1}'),
                                        controller: _campos[campo.$1],
                                        enabled:
                                            !_salvando && !_carregandoPadrao,
                                        readOnly: _bloquearCidade &&
                                            (campo.$1 == 'cidade' ||
                                                campo.$1 == 'uf'),
                                        textCapitalization: campo.$1 == 'uf'
                                            ? TextCapitalization.characters
                                            : TextCapitalization.words,
                                        textInputAction: TextInputAction.next,
                                        maxLength: campo.$1 == 'uf' ? 2 : null,
                                        onTapOutside: (_) => FocusManager
                                            .instance.primaryFocus
                                            ?.unfocus(),
                                        validator: (v) => campo.$3 &&
                                                (v?.trim().isEmpty ?? true)
                                            ? 'Campo obrigatório'
                                            : null,
                                        decoration: InputDecoration(
                                            labelText: campo.$2,
                                            border: const OutlineInputBorder()),
                                      )),
                          if (widget.permitirDefinirPadrao)
                            SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: const Text('Endereço padrão'),
                                value: _padrao,
                                onChanged: _salvando || _carregandoPadrao
                                    ? null
                                    : (v) => setState(() => _padrao = v)),
                          SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              secondary: const Icon(Icons.agriculture_outlined),
                              title: const Text('Endereço em sítio'),
                              subtitle: const Text(
                                  'Aplica a taxa especial configurada para área rural.'),
                              value: _sitio,
                              onChanged: _salvando || _carregandoPadrao
                                  ? null
                                  : (v) => setState(() => _sitio = v)),
                          if (_erro != null)
                            Text(_erro!,
                                style: TextStyle(
                                    color:
                                        Theme.of(context).colorScheme.error)),
                        ])))),
      ));
}
