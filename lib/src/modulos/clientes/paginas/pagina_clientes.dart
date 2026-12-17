import 'dart:async';

import 'package:app/src/essencial/widgets/visual_atendimento.dart';
import 'package:app/src/modulos/clientes/modelos/cliente_cadastro.dart';
import 'package:app/src/modulos/clientes/servicos/servico_clientes.dart';
import 'package:app/src/modulos/comandas/paginas/inserir_cliente.dart';
import 'package:app/src/modulos/delivery/paginas/widgets/endereco_delivery.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_modular/flutter_modular.dart';

class PaginaClientes extends StatefulWidget {
  const PaginaClientes({super.key, this.repositorio});

  final RepositorioClientes? repositorio;

  @override
  State<PaginaClientes> createState() => _PaginaClientesState();
}

class _PaginaClientesState extends State<PaginaClientes> {
  final _pesquisaController = TextEditingController();
  final _listaController = ScrollController();
  late final RepositorioClientes _repositorio;
  Timer? _debounce;
  List<ClienteCadastro> _clientes = const [];
  final Map<String, List<EnderecoClienteCadastro>> _enderecos = {};
  final Set<String> _carregandoEnderecos = {};
  final Map<String, String> _errosEnderecos = {};
  final Set<String> _clientesEmExclusao = {};
  bool _mostrarEnderecos = true;
  bool _carregando = true;
  bool _carregandoMais = false;
  bool _temMais = false;
  String? _proximoId;
  String _pesquisaAtual = '';
  String? _erroCarregarMais;
  String? _erro;
  ClienteCadastro? _clienteRecemCadastrado;
  int _versaoConsulta = 0;

  @override
  void initState() {
    super.initState();
    _repositorio = widget.repositorio ?? Modular.get<RepositorioClientes>();
    _listaController.addListener(_verificarProximaPagina);
    unawaited(_carregarClientes());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _pesquisaController.dispose();
    _listaController.dispose();
    super.dispose();
  }

  String _mensagemErro(Object erro, String fallback) {
    return erro is StateError ? erro.message.toString() : fallback;
  }

  Future<void> _carregarClientes() async {
    _debounce?.cancel();
    final versao = ++_versaoConsulta;
    final pesquisa = _pesquisaController.text.trim();
    _pesquisaAtual = pesquisa;
    if (mounted) {
      setState(() {
        _carregando = true;
        _carregandoMais = false;
        _temMais = false;
        _proximoId = null;
        _erroCarregarMais = null;
        _carregandoEnderecos.clear();
        _erro = null;
      });
    }
    try {
      final pagina = await _repositorio.listarClientes(pesquisa);
      if (!mounted || versao != _versaoConsulta) return;
      final clientes = pagina.clientes;
      final recente = _clienteRecemCadastrado;
      final clientesOrdenados = [
        ...clientes.where((cliente) => cliente.id == recente?.id),
        if (recente != null &&
            pesquisa.isEmpty &&
            !clientes.any((cliente) => cliente.id == recente.id))
          recente,
        ...clientes.where((cliente) => cliente.id != recente?.id),
      ];
      final ids = clientesOrdenados.map((cliente) => cliente.id).toSet();
      setState(() {
        _clientes = clientesOrdenados;
        _enderecos.removeWhere((id, _) => !ids.contains(id));
        _errosEnderecos.removeWhere((id, _) => !ids.contains(id));
        _carregandoEnderecos.removeWhere((id) => !ids.contains(id));
        _carregando = false;
        _temMais = pagina.temMais;
        _proximoId = pagina.proximoId;
      });
      for (final cliente in clientesOrdenados) {
        unawaited(_carregarEnderecos(cliente.id, versao: versao));
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || versao != _versaoConsulta) return;
        if (_listaController.hasClients) {
          _listaController.jumpTo(0);
        }
        _verificarProximaPagina();
      });
    } catch (erro) {
      if (!mounted || versao != _versaoConsulta) return;
      setState(() {
        _carregando = false;
        _erro = _mensagemErro(
          erro,
          'Não foi possível carregar os clientes.',
        );
      });
    }
  }

  void _verificarProximaPagina() {
    if (_listaController.hasClients &&
        _listaController.position.extentAfter <= 320 &&
        _erroCarregarMais == null) {
      unawaited(_carregarMaisClientes());
    }
  }

  Future<void> _carregarMaisClientes() async {
    if (!mounted ||
        _carregando ||
        _carregandoMais ||
        !_temMais ||
        _proximoId == null ||
        _pesquisaController.text.trim() != _pesquisaAtual) {
      return;
    }
    final versao = _versaoConsulta;
    final pesquisa = _pesquisaAtual;
    final cursor = _proximoId!;
    setState(() {
      _carregandoMais = true;
      _erroCarregarMais = null;
    });
    try {
      final pagina =
          await _repositorio.listarClientes(pesquisa, antesId: cursor);
      if (!mounted || versao != _versaoConsulta) return;
      final ids = _clientes.map((cliente) => cliente.id).toSet();
      final novos =
          pagina.clientes.where((cliente) => ids.add(cliente.id)).toList();
      setState(() {
        _clientes = [..._clientes, ...novos];
        _carregandoMais = false;
        _temMais = pagina.temMais;
        _proximoId = pagina.proximoId;
      });
      for (final cliente in novos) {
        unawaited(_carregarEnderecos(cliente.id, versao: versao));
      }
      // Completa a tela automaticamente se os cartões não preencherem a área.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && versao == _versaoConsulta) {
          _verificarProximaPagina();
        }
      });
    } catch (erro) {
      if (!mounted || versao != _versaoConsulta) return;
      setState(() {
        _carregandoMais = false;
        _erroCarregarMais = _mensagemErro(
          erro,
          'Não foi possível carregar mais clientes.',
        );
      });
    }
  }

  Future<void> _carregarEnderecos(
    String idCliente, {
    int? versao,
  }) async {
    final versaoEsperada = versao ?? _versaoConsulta;
    if (mounted) {
      setState(() {
        _carregandoEnderecos.add(idCliente);
        _errosEnderecos.remove(idCliente);
      });
    }
    try {
      final enderecos = await _repositorio.listarEnderecos(idCliente);
      if (!mounted || versaoEsperada != _versaoConsulta) return;
      final enderecosOrdenados = [
        ...enderecos.where((endereco) => endereco.padrao),
        ...enderecos.where((endereco) => !endereco.padrao),
      ];
      setState(() => _enderecos[idCliente] = enderecosOrdenados);
    } catch (erro) {
      if (!mounted || versaoEsperada != _versaoConsulta) return;
      setState(() {
        _errosEnderecos[idCliente] = _mensagemErro(
          erro,
          'Não foi possível carregar os endereços.',
        );
      });
    } finally {
      if (mounted && versaoEsperada == _versaoConsulta) {
        setState(() => _carregandoEnderecos.remove(idCliente));
      }
    }
  }

  void _aoPesquisar(String _) {
    _debounce?.cancel();
    // Descarta imediatamente respostas da pesquisa anterior, inclusive páginas.
    ++_versaoConsulta;
    setState(() {
      _carregando = true;
      _carregandoMais = false;
      _temMais = false;
      _erro = null;
      _erroCarregarMais = null;
    });
    _debounce = Timer(const Duration(milliseconds: 400), _carregarClientes);
  }

  void _limparPesquisa() {
    unawaited(_recarregarTodosClientes());
  }

  Future<void> _recarregarTodosClientes() async {
    _debounce?.cancel();
    _pesquisaController.clear();
    await _carregarClientes();
  }

  Future<void> _abrirCadastro() async {
    FocusScope.of(context).unfocus();
    final resultado = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
        settings: const RouteSettings(name: 'CadastrarCliente'),
        builder: (_) => InserirCliente(
          servicoEndereco: _repositorio.servicoEndereco,
          aoCadastrarCliente: (nome, celular, email, observacao) =>
              _repositorio.cadastrarCliente(
            nome,
            celular,
            email,
            observacao,
          ),
        ),
      ),
    );
    if (!mounted || resultado == null) return;
    if (resultado['idcliente']?.toString().trim().isNotEmpty == true) {
      _clienteRecemCadastrado = ClienteCadastro.fromMap({
        ...resultado,
        'id': resultado['idcliente'],
        'nome_puro': resultado['nomecliente'],
      });
    }
    await _recarregarTodosClientes();
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _listaController.hasClients) {
        _listaController.jumpTo(0);
      }
    });
  }

  Future<void> _editarCliente(ClienteCadastro cliente) async {
    final resultado = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
        settings: const RouteSettings(name: 'EditarCliente'),
        builder: (_) => InserirCliente(
          idCliente: cliente.id,
          dadosIniciais: cliente.dadosFormulario,
          aoEditarCliente: (nome, celular, email, observacao) =>
              _repositorio.editarCliente(
            cliente.id,
            nome,
            celular,
            email,
            observacao,
          ),
        ),
      ),
    );
    if (!mounted || resultado == null) return;
    await _recarregarTodosClientes();
  }

  Future<void> _abrirEndereco(
    ClienteCadastro cliente, [
    EnderecoClienteCadastro? endereco,
  ]) async {
    final alterou = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        settings: RouteSettings(
          name: endereco == null ? 'CadastrarEndereco' : 'EditarEndereco',
        ),
        builder: (_) => EnderecoDelivery(
          servico: _repositorio.servicoEndereco,
          cliente: cliente.id,
          endereco: endereco?.dadosOriginais,
        ),
      ),
    );
    if (!mounted || alterou != true) return;
    await _carregarEnderecos(cliente.id);
  }

  Future<void> _avisoExclusao(String titulo, String mensagem) async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(titulo),
        content: Text(mensagem),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Entendi'),
          ),
        ],
      ),
    );
  }

  Future<void> _excluirCliente(ClienteCadastro cliente) async {
    if (_clientesEmExclusao.contains(cliente.id)) return;
    setState(() => _clientesEmExclusao.add(cliente.id));
    try {
      // A consulta informa os vínculos antes de oferecer a confirmação.
      final verificacao =
          await _repositorio.verificarExclusaoCliente(cliente.id);
      if (!mounted) return;
      if (!verificacao.podeExcluir) {
        await _avisoExclusao('Exclusão bloqueada', verificacao.mensagem);
        return;
      }
      final confirmar = await showDialog<bool>(
        context: context,
        builder: (context) {
          final cs = Theme.of(context).colorScheme;
          return AlertDialog(
            title: const Text('Excluir cliente?'),
            content: Text(
              'Deseja excluir "${cliente.nome}"? O cadastro e seus endereços serão excluídos.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                key: const ValueKey('confirmar-exclusao-cliente'),
                style: FilledButton.styleFrom(
                  backgroundColor: cs.error,
                  foregroundColor: cs.onError,
                ),
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Excluir'),
              ),
            ],
          );
        },
      );
      if (!mounted || confirmar != true) return;
      final mensagem = await _repositorio.excluirCliente(cliente.id);
      if (!mounted) return;
      ++_versaoConsulta;
      setState(() {
        _clientes = _clientes.where((item) => item.id != cliente.id).toList();
        if (_clienteRecemCadastrado?.id == cliente.id) {
          _clienteRecemCadastrado = null;
        }
        _enderecos.remove(cliente.id);
        _errosEnderecos.remove(cliente.id);
        _carregandoEnderecos.remove(cliente.id);
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(mensagem)));
      await _carregarClientes();
    } catch (erro) {
      if (!mounted) return;
      await _avisoExclusao(
        'Não foi possível excluir',
        _mensagemErro(erro,
            'Não foi possível verificar os vínculos ou excluir o cliente. Verifique a conexão e tente novamente.'),
      );
    } finally {
      if (mounted) setState(() => _clientesEmExclusao.remove(cliente.id));
    }
  }

  String get _resumo {
    if (_carregando) {
      return _pesquisaAtual.isEmpty && _pesquisaController.text.trim().isEmpty
          ? 'Atualizando…'
          : 'Pesquisando…';
    }
    if (_erro != null) return 'Falha ao atualizar';
    final total = _clientes.length;
    if (total == 1) {
      return _temMais ? '1 cliente carregado' : '1 cliente encontrado';
    }
    return _temMais
        ? '$total clientes carregados'
        : '$total clientes encontrados';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tela = MediaQuery.of(context);
    final largo = tela.size.width - tela.padding.horizontal >= 620;
    final altura = tela.size.height -
        tela.padding.vertical -
        tela.viewInsets.bottom -
        kToolbarHeight;
    final reduzido = !largo && altura < 300;
    final novoCliente = FilledButton.icon(
      key:
          ValueKey(largo ? 'novo-cliente-cabecalho' : 'novo-cliente-flutuante'),
      onPressed: _abrirCadastro,
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 50),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      icon: const Icon(Icons.person_add_alt_1_rounded, size: 21),
      label: const Text('Novo cliente',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
    );
    return Scaffold(
      backgroundColor: VisualAtendimento.fundo(context),
      appBar: AppBar(
        backgroundColor: cs.inversePrimary,
        scrolledUnderElevation: 0,
        titleSpacing: 12,
        centerTitle: false,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: cs.primaryContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(Icons.people_alt_outlined,
                  color: cs.onPrimaryContainer, size: 19),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Clientes',
                      style:
                          TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                  Text(
                    _resumo,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Atualizar clientes',
            onPressed: _carregando ? null : _carregarClientes,
            icon: _carregando
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1000),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _CabecalhoClientes(
                  controller: _pesquisaController,
                  onChanged: _aoPesquisar,
                  onBuscar: _carregarClientes,
                  onLimpar: _limparPesquisa,
                  mostrarEnderecos: _mostrarEnderecos,
                  onAlternar: _alternarEnderecos,
                  acao: largo
                      ? novoCliente
                      : reduzido
                          ? IconButton.filled(
                              tooltip: 'Novo cliente',
                              onPressed: _abrirCadastro,
                              icon: const Icon(Icons.person_add_alt_1_rounded),
                            )
                          : null,
                ),
                Expanded(child: _conteudo()),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: largo || reduzido
          ? null
          : ColoredBox(
              color: VisualAtendimento.superficie(context),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                      12, 10, 12, 10 + tela.viewInsets.bottom),
                  child: novoCliente,
                ),
              ),
            ),
    );
  }

  void _alternarEnderecos() {
    setState(() => _mostrarEnderecos = !_mostrarEnderecos);
    if (!_mostrarEnderecos) {
      // Os cartões menores podem deixar espaço para mais uma página.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _verificarProximaPagina();
      });
    }
  }

  Widget _conteudo() {
    if (_carregando && _clientes.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_clientes.isEmpty) {
      final pesquisa = _pesquisaAtual.isNotEmpty;
      return RefreshIndicator(
        onRefresh: _carregarClientes,
        child: _EstadoClientes(
          icone: _erro != null
              ? Icons.cloud_off_outlined
              : Icons.person_search_outlined,
          titulo: _erro != null
              ? 'Não foi possível carregar'
              : 'Nenhum cliente encontrado',
          descricao: _erro ??
              (pesquisa
                  ? 'Confira o nome, o celular ou o código pesquisado.'
                  : 'Cadastre o primeiro cliente para começar.'),
          textoAcao: _erro != null ? 'Tentar novamente' : 'Limpar pesquisa',
          onAcao: _erro != null
              ? _carregarClientes
              : pesquisa
                  ? _limparPesquisa
                  : null,
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _carregarClientes,
      child: ListView.separated(
        controller: _listaController,
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(12, 2, 12, 14),
        itemCount: _clientes.length +
            (_temMais || _erroCarregarMais != null || _erro != null ? 1 : 0),
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (context, indice) {
          if (indice == _clientes.length) return _rodapeLista();
          final cliente = _clientes[indice];
          return _CartaoCliente(
            cliente: cliente,
            mostrarEnderecos: _mostrarEnderecos,
            enderecos: _enderecos[cliente.id] ?? const [],
            carregandoEnderecos: _carregandoEnderecos.contains(cliente.id),
            erroEnderecos: _errosEnderecos[cliente.id],
            excluindoCliente: _clientesEmExclusao.contains(cliente.id),
            onEditarCliente: () => _editarCliente(cliente),
            onExcluirCliente: () => _excluirCliente(cliente),
            onNovoEndereco: () => _abrirEndereco(cliente),
            onEditarEndereco: (endereco) => _abrirEndereco(cliente, endereco),
            onTentarEnderecos: () => _carregarEnderecos(cliente.id),
          );
        },
      ),
    );
  }

  Widget _rodapeLista() {
    final erro = _erro ?? _erroCarregarMais;
    if (erro != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          children: [
            Text(erro, textAlign: TextAlign.center),
            TextButton.icon(
              key: const ValueKey('tentar-mais-clientes'),
              onPressed:
                  _erro != null ? _carregarClientes : _carregarMaisClientes,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Tentar novamente'),
            ),
          ],
        ),
      );
    }
    if (_carregandoMais) {
      return const Padding(
        key: ValueKey('carregando-mais-clientes'),
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return const SizedBox(height: 32);
  }
}

class _CabecalhoClientes extends StatelessWidget {
  const _CabecalhoClientes({
    required this.controller,
    required this.onChanged,
    required this.onBuscar,
    required this.onLimpar,
    required this.mostrarEnderecos,
    required this.onAlternar,
    this.acao,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onBuscar;
  final VoidCallback onLimpar;
  final bool mostrarEnderecos;
  final VoidCallback onAlternar;
  final Widget? acao;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final borda = OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide.none,
    );
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Row(children: [
        Expanded(
          child: TextField(
            key: const ValueKey('pesquisa-clientes'),
            controller: controller,
            onChanged: onChanged,
            onSubmitted: (_) => onBuscar(),
            textInputAction: TextInputAction.search,
            style: Theme.of(context).textTheme.bodyMedium,
            decoration: InputDecoration(
              hintText: 'Nome, celular ou código',
              hintMaxLines: 1,
              prefixIcon: Icon(Icons.search_rounded, color: cs.primary),
              suffixIcon: controller.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Limpar pesquisa',
                      onPressed: onLimpar,
                      icon: const Icon(Icons.close_rounded, size: 20),
                    ),
              filled: true,
              fillColor: VisualAtendimento.superficie(context),
              contentPadding:
                  const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
              border: borda,
              enabledBorder: borda,
              focusedBorder: borda.copyWith(
                  borderSide: BorderSide(color: cs.primary, width: 1.5)),
            ),
          ),
        ),
        const SizedBox(width: 8),
        IconButton.filledTonal(
          tooltip: mostrarEnderecos ? 'Ocultar endereços' : 'Mostrar endereços',
          onPressed: onAlternar,
          style: IconButton.styleFrom(
            minimumSize: const Size.square(48),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            backgroundColor: cs.primaryContainer,
            foregroundColor: cs.onPrimaryContainer,
          ),
          icon: Icon(mostrarEnderecos
              ? Icons.view_headline_rounded
              : Icons.view_agenda_outlined),
        ),
        if (acao != null) ...[const SizedBox(width: 10), acao!],
      ]),
    );
  }
}

class _CartaoCliente extends StatelessWidget {
  const _CartaoCliente({
    required this.cliente,
    required this.mostrarEnderecos,
    required this.enderecos,
    required this.carregandoEnderecos,
    required this.erroEnderecos,
    required this.excluindoCliente,
    required this.onEditarCliente,
    required this.onExcluirCliente,
    required this.onNovoEndereco,
    required this.onEditarEndereco,
    required this.onTentarEnderecos,
  });

  final ClienteCadastro cliente;
  final bool mostrarEnderecos;
  final List<EnderecoClienteCadastro> enderecos;
  final bool carregandoEnderecos;
  final String? erroEnderecos;
  final bool excluindoCliente;
  final VoidCallback onEditarCliente;
  final VoidCallback onExcluirCliente;
  final VoidCallback onNovoEndereco;
  final ValueChanged<EnderecoClienteCadastro> onEditarEndereco;
  final VoidCallback onTentarEnderecos;

  Future<void> _copiarCelular(BuildContext context) async {
    String mensagem;
    try {
      await Clipboard.setData(ClipboardData(text: cliente.celular));
      mensagem = 'Celular copiado.';
    } on PlatformException {
      mensagem = 'Não foi possível copiar o celular.';
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
          content: Text(mensagem), duration: const Duration(seconds: 2)));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final nome = cliente.nome.trim();
    final partes = nome.split(RegExp(r'\s+'));
    final iniciais = nome.isEmpty
        ? '?'
        : (partes.first.characters.first +
                (partes.length > 1 ? partes.last.characters.first : ''))
            .toUpperCase();
    final corAvatar = switch ((int.tryParse(cliente.id) ?? 0) % 3) {
      1 => VisualAtendimento.azul(context),
      2 => VisualAtendimento.verde(context),
      _ => cs.primary,
    };
    return Card(
      key: ValueKey('cliente-${cliente.id}'),
      margin: EdgeInsets.zero,
      elevation: 0,
      color: VisualAtendimento.superficie(context),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              ExcludeSemantics(
                child: CircleAvatar(
                  radius: 22,
                  backgroundColor: corAvatar.withValues(alpha: 0.11),
                  foregroundColor: corAvatar,
                  child: FittedBox(
                    child: Text(iniciais,
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w700)),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      nome.isEmpty ? 'Cliente sem nome' : nome,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            height: 1.25,
                          ),
                    ),
                    if (cliente.celular.isEmpty)
                      Text('Sem celular cadastrado',
                          style: TextStyle(
                              color: cs.onSurfaceVariant, fontSize: 13))
                    else
                      Tooltip(
                        message: 'Copiar celular',
                        child: InkWell(
                          borderRadius: BorderRadius.circular(6),
                          onTap: () => _copiarCelular(context),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 5),
                            child:
                                Row(mainAxisSize: MainAxisSize.min, children: [
                              Flexible(
                                  child: Text(cliente.celular,
                                      style: TextStyle(
                                          color: cs.onSurfaceVariant,
                                          fontSize: 13))),
                              const SizedBox(width: 7),
                              Icon(Icons.copy_rounded,
                                  size: 14, color: cs.primary),
                            ]),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                key: ValueKey('editar-cliente-${cliente.id}'),
                tooltip: 'Editar nome e celular',
                onPressed: excluindoCliente ? null : onEditarCliente,
                color: cs.primary,
                icon: const Icon(Icons.edit_outlined, size: 21),
              ),
              IconButton(
                key: ValueKey('excluir-cliente-${cliente.id}'),
                tooltip: 'Excluir cliente',
                onPressed: excluindoCliente ? null : onExcluirCliente,
                color: cs.error,
                icon: excluindoCliente
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.delete_outline_rounded, size: 22),
              ),
            ]),
            if (mostrarEnderecos) ...[
              const SizedBox(height: 6),
              Divider(
                  height: 1,
                  thickness: 0.6,
                  color: cs.outlineVariant.withValues(alpha: 0.55)),
              Row(children: [
                Icon(Icons.location_on_outlined,
                    size: 17, color: cs.onSurfaceVariant),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    carregandoEnderecos && enderecos.isEmpty ||
                            erroEnderecos != null
                        ? 'Endereços'
                        : 'Endereços (${enderecos.length})',
                    style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                        color: cs.onSurfaceVariant),
                  ),
                ),
                TextButton.icon(
                  key: ValueKey('novo-endereco-${cliente.id}'),
                  onPressed: excluindoCliente ? null : onNovoEndereco,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    textStyle: Theme.of(context)
                        .textTheme
                        .labelLarge
                        ?.copyWith(fontSize: 13, fontWeight: FontWeight.w600),
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Adicionar'),
                ),
              ]),
              if (carregandoEnderecos && enderecos.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                )
              else if (erroEnderecos != null)
                _ErroEnderecos(
                  mensagem: erroEnderecos!,
                  onTentar: onTentarEnderecos,
                )
              else if (enderecos.isEmpty)
                Text(
                  'Nenhum endereço cadastrado.',
                  style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
                )
              else
                LayoutBuilder(builder: (context, limites) {
                  final duasColunas = limites.maxWidth >= 680;
                  final largura = duasColunas
                      ? (limites.maxWidth - 10) / 2
                      : limites.maxWidth;
                  return Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (final endereco in enderecos)
                        SizedBox(
                          width: largura,
                          child: _CartaoEndereco(
                            clienteId: cliente.id,
                            endereco: endereco,
                            onEditar: excluindoCliente
                                ? null
                                : () => onEditarEndereco(endereco),
                          ),
                        ),
                    ],
                  );
                }),
            ],
          ],
        ),
      ),
    );
  }
}

class _CartaoEndereco extends StatelessWidget {
  const _CartaoEndereco({
    required this.clienteId,
    required this.endereco,
    required this.onEditar,
  });

  final String clienteId;
  final EnderecoClienteCadastro endereco;
  final VoidCallback? onEditar;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final verde = VisualAtendimento.verde(context);
    return Material(
      key: ValueKey('endereco-$clienteId-${endereco.id}'),
      color: VisualAtendimento.fundo(context),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        key: ValueKey('editar-endereco-$clienteId-${endereco.id}'),
        borderRadius: BorderRadius.circular(8),
        onTap: onEditar,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          child: Row(children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (endereco.sitio)
                        Icon(Icons.agriculture_outlined,
                            size: 18,
                            color: cs.primary,
                            semanticLabel: 'Sítio'),
                      Text(endereco.linhaPrincipal,
                          style: const TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w600)),
                      if (endereco.padrao)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: verde.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text('Padrão',
                              style: TextStyle(
                                  color: verde,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600)),
                        ),
                    ],
                  ),
                  if (endereco.linhaSecundaria.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(endereco.linhaSecundaria,
                        style: TextStyle(
                            color: cs.onSurfaceVariant,
                            fontSize: 12.5,
                            height: 1.35)),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(Icons.edit_outlined,
                semanticLabel: 'Editar endereço',
                color: cs.onSurfaceVariant,
                size: 18),
          ]),
        ),
      ),
    );
  }
}

class _ErroEnderecos extends StatelessWidget {
  const _ErroEnderecos({required this.mensagem, required this.onTentar});

  final String mensagem;
  final VoidCallback onTentar;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: cs.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(children: [
        Icon(Icons.error_outline_rounded, color: cs.onErrorContainer),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            mensagem,
            style: TextStyle(color: cs.onErrorContainer, fontSize: 12.5),
          ),
        ),
        TextButton(onPressed: onTentar, child: const Text('Tentar')),
      ]),
    );
  }
}

class _EstadoClientes extends StatelessWidget {
  const _EstadoClientes({
    required this.icone,
    required this.titulo,
    required this.descricao,
    required this.textoAcao,
    required this.onAcao,
  });

  final IconData icone;
  final String titulo;
  final String descricao;
  final String textoAcao;
  final VoidCallback? onAcao;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icone, size: 54, color: cs.onSurfaceVariant),
                const SizedBox(height: 14),
                Text(
                  titulo,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 6),
                Text(
                  descricao,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: cs.onSurfaceVariant),
                ),
                if (onAcao != null) ...[
                  const SizedBox(height: 18),
                  FilledButton.tonal(onPressed: onAcao, child: Text(textoAcao)),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}
