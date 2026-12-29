import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:app/src/essencial/widgets/visual_atendimento.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_windows/webview_windows.dart' as win;

import 'painel_pagamento.dart';

typedef ConsultarCartao = Future<Map<String, dynamic>> Function(Map<String, dynamic> acao);

/// Apenas a API autenticada pode aprovar. O formulário comunica tokens de uso único.
class CartaoMercadoPago extends StatefulWidget {
  const CartaoMercadoPago({
    super.key,
    required this.centavos,
    required this.consultar,
    required this.titulo,
  });

  final int centavos;
  final ConsultarCartao consultar;
  final String titulo;

  static Future<bool?> abrir(BuildContext context, int centavos, ConsultarCartao consultar,
      {required String titulo}) {
    return Navigator.of(context, rootNavigator: true).push<bool>(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => CartaoMercadoPago(centavos: centavos, consultar: consultar, titulo: titulo),
    ));
  }

  @override
  State<CartaoMercadoPago> createState() => _CartaoMercadoPagoState();
}

class _CartaoMercadoPagoState extends State<CartaoMercadoPago> {
  Timer? _timer;
  Map<String, dynamic>? _formulario;
  bool _ocupado = false, _rejeitado = false, _pendente = false, _sandbox = false;
  String _mensagem = 'Preparando o cartão…';
  Uri? _desafio;

  @override
  void initState() {
    super.initState();
    unawaited(_consultar());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  // O timer só consulta a referência, inclusive após uma resposta perdida.
  Future<Map<String, dynamic>?> _consultar(
      {Map<String, dynamic>? cartao, bool trocar = false}) async {
    if (_ocupado || !mounted || _rejeitado) return null;
    _timer?.cancel();
    final salvar = cartao?['saveCardConsent'] == true;
    bool repetir = false;
    setState(() {
      _ocupado = true;
      if (cartao != null && !salvar) {
        _pendente = true;
        _mensagem = 'Consultando o pagamento…';
        _formulario = null;
      }
    });
    try {
      final r = await widget.consultar({
        if (cartao != null) 'cartao': cartao,
        if (trocar) 'trocar': true,
      });
      if (!mounted) return null;
      _sandbox = r['ambiente'] == 'sandbox';
      final status = r['status'];
      if (status == 'approved') {
        Navigator.of(context).pop(true);
        return null;
      }
      if (status == 'salvo' && salvar && r['linkedCard'] is Map) {
        return Map<String, dynamic>.from(r['linkedCard']);
      }
      if (status == 'cartao' && r['publicKey'] is String && r['cards'] is List) {
        _pendente = false;
        _formulario = r;
        return null;
      }
      _formulario = null;
      _rejeitado = status == 'rejected';
      _pendente = status == 'pending';
      repetir = _pendente;
      final url = Uri.tryParse(r['challengeUrl']?.toString() ?? '');
      _desafio = _pendente &&
              url != null &&
              url.scheme == 'https' &&
              url.host.isNotEmpty &&
              url.userInfo.isEmpty
          ? url
          : null;
      _mensagem = _desafio != null
          ? 'Confirme o pagamento no seu banco.'
          : _pendente
              ? 'Aguardando aprovação do Mercado Pago…'
              : r['mensagem']?.toString() ??
                  (_rejeitado
                      ? 'Cartão recusado ou cancelado.'
                      : 'Confira o pagamento no Mercado Pago.');
    } on StateError catch (e) {
      _formulario = null;
      _desafio = null;
      _pendente = false;
      _mensagem = e.message;
    } on Exception {
      _formulario = null;
      _mensagem = salvar
          ? 'Confira se o cartão foi salvo antes de continuar.'
          : 'Sem confirmação. Consultando o Mercado Pago…';
      repetir = !salvar;
    } finally {
      if (mounted) {
        setState(() => _ocupado = false);
        if (repetir) {
          _timer = Timer(const Duration(seconds: 5), () => _consultar());
        }
      }
    }
    return null;
  }

  Future<void> _abrirBanco() async {
    try {
      if (await launchUrl(_desafio!, mode: LaunchMode.externalApplication)) {
        return;
      }
    } catch (_) {}
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Confira o pagamento no app do banco.')));
    }
  }

  String get _situacao {
    if (_rejeitado) return 'Pagamento recusado ou cancelado';
    if (_formulario != null) return _ocupado ? 'Salvando cartão' : 'Aguardando pagamento';
    if (_desafio != null) return 'Confirmação necessária';
    if (_pendente) return 'Pagamento em análise';
    return _ocupado ? 'Preparando pagamento' : 'Pagamento não confirmado';
  }

  Widget _estado() {
    final tema = Theme.of(context);
    final alerta = _rejeitado || (!_pendente && !_ocupado);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Icon(alerta ? Icons.error_outline_rounded : Icons.credit_card_rounded,
            size: 40, color: alerta ? tema.colorScheme.error : tema.colorScheme.primary),
        const SizedBox(height: 12),
        Text('Crédito · Mercado Pago',
            textAlign: TextAlign.center, style: tema.textTheme.titleMedium),
        const SizedBox(height: 8),
        Semantics(
            liveRegion: true,
            child: Text(_mensagem,
                textAlign: TextAlign.center,
                style:
                    tema.textTheme.bodyMedium?.copyWith(color: tema.colorScheme.onSurfaceVariant))),
        if (_ocupado) ...[
          const SizedBox(height: 16),
          const LinearProgressIndicator(),
        ],
        if (_desafio != null) ...[
          const SizedBox(height: 16),
          FilledButton.icon(
              style: PainelPagamento.botaoPrincipal(context),
              onPressed: _abrirBanco,
              icon: const Icon(Icons.open_in_new_rounded),
              label: const Text('Confirmar no banco')),
        ],
        if (!_ocupado) ...[
          const SizedBox(height: 12),
          if (_rejeitado)
            FilledButton(
                onPressed: () => Navigator.of(context).pop(false),
                style: PainelPagamento.botaoPrincipal(context),
                child: const Text('Voltar ao pagamento'))
          else
            OutlinedButton.icon(
                style: PainelPagamento.botaoSecundario(context),
                onPressed: () => _consultar(),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Consultar')),
          if (_pendente)
            TextButton(
                onPressed: () => _consultar(trocar: true), child: const Text('Cancelar cobrança')),
        ],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final formulario = _formulario;
    final painel = PainelPagamento(
      centavos: widget.centavos,
      situacao: _situacao,
      sandbox: _sandbox,
      formulario: formulario != null,
      aviso: formulario == null && _pendente
          ? 'A confirmação é automática. Não repita o pagamento enquanto aguarda a aprovação.'
          : '',
      child: formulario == null
          ? _estado()
          : Stack(fit: StackFit.expand, children: [
              CamposCartaoMercadoPago(
                  config: formulario, enviar: (dados) => _consultar(cartao: dados)),
              if (_ocupado)
                const Align(alignment: Alignment.topCenter, child: LinearProgressIndicator()),
            ]),
    );
    return PopScope(
      canPop: !_ocupado,
      child: Scaffold(
        appBar: barraPagamento(context,
            titulo: widget.titulo,
            voltar: _ocupado ? null : () => Navigator.of(context).pop(_rejeitado ? false : null)),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: formulario == null ? SingleChildScrollView(child: painel) : painel,
                )),
          ),
        ),
      ),
    );
  }
}

/// O HTML empacotado usa o Card Payment Brick e o campo seguro de CVV.
/// Sessão, credenciais privadas e decisão de baixa ficam fora da WebView.
class CamposCartaoMercadoPago extends StatefulWidget {
  const CamposCartaoMercadoPago({super.key, required this.config, required this.enviar});
  final Map<String, dynamic> config;
  final Future<Map<String, dynamic>?> Function(Map<String, dynamic>) enviar;
  @override
  State<CamposCartaoMercadoPago> createState() => _CamposCartaoMercadoPagoState();
}

class _CamposCartaoMercadoPagoState extends State<CamposCartaoMercadoPago> {
  static const _host = 'caixa.example';
  static const _asset = 'assets/mercado_pago/cartao.html';
  final _canal = base64Url.encode(List.generate(24, (_) => Random.secure().nextInt(256)));
  win.WebviewController? _windows;
  WebViewController? _mobile;
  StreamSubscription<dynamic>? _mensagens;
  Timer? _prazo;
  bool _erro = false, _pronto = false;

  @override
  void initState() {
    super.initState();
    _prazo = Timer(const Duration(seconds: 30), _falha);
    unawaited(_iniciar());
  }

  void _falha() {
    if (mounted) setState(() => _erro = true);
  }

  Future<void> _iniciar() async {
    try {
      if (Platform.isWindows) {
        final web = win.WebviewController();
        await web.initialize();
        if (!mounted) {
          await web.dispose();
          return;
        }
        _windows = web;
        _mensagens = web.webMessage.listen(_mensagem, onError: (_) => _falha());
        await web.setPopupWindowPolicy(win.WebviewPopupWindowPolicy.deny);
        final pasta = File(Platform.resolvedExecutable)
            .parent
            .uri
            .resolve('data/flutter_assets/$_asset')
            .resolve('.')
            .toFilePath();
        await web.addVirtualHostNameMapping(_host, pasta, win.WebviewHostResourceAccessKind.deny);
        await web.loadUrl('https://$_host/cartao.html');
      } else {
        final html = await rootBundle.loadString(_asset);
        if (!mounted) return;
        final web = WebViewController();
        _mobile = web;
        await web.setJavaScriptMode(JavaScriptMode.unrestricted);
        await web.addJavaScriptChannel('CaixaMP', onMessageReceived: (m) => _mensagem(m.message));
        await web.setNavigationDelegate(NavigationDelegate(
            onNavigationRequest: (req) => !req.isMainFrame ||
                    req.url == 'about:blank' ||
                    req.url.startsWith('https://$_host/')
                ? NavigationDecision.navigate
                : NavigationDecision.prevent));
        await web.loadHtmlString(html, baseUrl: 'https://$_host/');
      }
      if (mounted) setState(() {});
    } catch (_) {
      _falha();
    }
  }

  Future<void> _executar(String js) async {
    if (!mounted) return;
    if (_windows != null) {
      await _windows!.executeScript(js);
    } else {
      await _mobile!.runJavaScript(js);
    }
  }

  Future<void> _mensagem(dynamic entrada) async {
    if (!mounted || _erro) return;
    try {
      final msg = entrada is String ? jsonDecode(entrada) : entrada;
      if (msg is! Map) return;
      if (msg['evento'] == 'pronto' && !_pronto) {
        _prazo?.cancel();
        final cores = Theme.of(context).colorScheme;
        String css(Color cor) =>
            '#${cor.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}';
        final estilo = {
          'primaria': css(cores.primary),
          'sobre': css(cores.onPrimary),
          'texto': css(cores.onSurface),
          'fundo': css(VisualAtendimento.superficie(context)),
          'secundaria': css(cores.onSurfaceVariant),
          'suave': css(cores.surfaceContainerLow),
          'destaque': css(cores.primaryContainer),
          'borda': css(cores.outlineVariant),
          'erro': css(cores.error)
        };
        final config = {
          for (final k in [
            'publicKey',
            'centavos',
            'maxInstallments',
            'cards',
            'email',
            'canSave',
            'customerName'
          ])
            k: widget.config[k],
          'escuro': cores.brightness == Brightness.dark
        };
        setState(() => _pronto = true);
        await _executar(
            'if (location.host === "$_host" || location.href === "about:blank") window.iniciar?.(${jsonEncode(config)},${jsonEncode(estilo)},"$_canal");');
      } else if (msg['evento'] == 'cartao' && msg['canal'] == _canal && msg['dados'] is Map) {
        final salvo = await widget.enviar(Map<String, dynamic>.from(msg['dados']));
        if (salvo != null && mounted) {
          await _executar(
              'if (location.host === "$_host" || location.href === "about:blank") window.vinculado?.(${jsonEncode(salvo)});');
        }
      }
    } catch (_) {
      _falha();
    }
  }

  @override
  void dispose() {
    _prazo?.cancel();
    _mensagens?.cancel();
    _windows?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_erro) {
      return const Center(
        child: SingleChildScrollView(
            padding: EdgeInsets.all(16),
            child: Text(
                'Não foi possível abrir os campos seguros. Confira a conexão e reabra o pagamento.',
                textAlign: TextAlign.center)),
      );
    }
    return Stack(fit: StackFit.expand, children: [
      if (_windows != null) win.Webview(_windows!),
      if (_mobile != null) WebViewWidget(controller: _mobile!),
      if (!_pronto)
        ColoredBox(
          color: VisualAtendimento.superficie(context),
          child: const Center(
              child: SingleChildScrollView(
                  child: Column(children: [
            CircularProgressIndicator(),
            SizedBox(height: 12),
            Text('Carregando cartão…'),
          ]))),
        ),
    ]);
  }
}
