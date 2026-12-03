import 'dart:async';

import 'package:app/src/essencial/provedores/usuario/usuario_modelo.dart';
import 'package:app/src/essencial/provedores/usuario/usuario_provedor.dart';
import 'package:app/src/essencial/servicos/servico_config_bigchef.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_dados_cardapio.dart';
import 'package:app/src/modulos/cardapio/paginas/pagina_cardapio.dart';
import 'package:app/src/modulos/cardapio/paginas/pagina_detalhes_pedidos.dart';
import 'package:app/src/modulos/cardapio/servicos/servico_cardapio.dart';
import 'package:app/src/modulos/comandas/paginas/pagina_comanda_desocupada.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:flutter_nfc_kit/flutter_nfc_kit.dart';
// ignore: depend_on_referenced_packages
import 'package:ndef/ndef.dart' as ndef;

/// Ativa o leitor somente enquanto a lista de atendimento está visível.
class LeitorTagAtendimento extends StatefulWidget {
  const LeitorTagAtendimento({
    super.key,
    required this.tipo,
    required this.builder,
    this.iniciarAutomaticamente = false,
    this.idAtendimentoNaLista,
  });

  final TipoCardapio tipo;
  final Widget Function(BuildContext context, VoidCallback? lerTag) builder;
  final bool iniciarAutomaticamente;
  final String? Function(String codigo)? idAtendimentoNaLista;

  @override
  State<LeitorTagAtendimento> createState() => _LeitorTagAtendimentoState();
}

class _LeitorTagAtendimentoState extends State<LeitorTagAtendimento>
    with WidgetsBindingObserver {
  static const _canalAndroid =
      MethodChannel('br.com.bigchefgarcom/nfc_atendimento');
  static const _intervalo = Duration(milliseconds: 400);
  final _usuarios = Modular.get<UsuarioProvedor>();
  late final UsuarioModelo? _conta;
  ModalRoute<dynamic>? _rota;
  bool _visivel = false;
  bool _disponivel = false;
  bool _lendo = false;
  bool _processando = false;
  late bool _pausado = !widget.iniciarAutomaticamente;
  int _revisao = 0;
  Timer? _inicio;
  Future<void>? _encerramento;
  String? _ultimaTag;
  DateTime? _ultimaLeitura;

  bool get _ios => defaultTargetPlatform == TargetPlatform.iOS;
  AppLifecycleState? get _estadoApp => WidgetsBinding.instance.lifecycleState;
  bool get _appAtivo =>
      _estadoApp == null || _estadoApp == AppLifecycleState.resumed;
  bool get _podeLer =>
      mounted &&
      _visivel &&
      _rota?.isCurrent == true &&
      _conta != null &&
      identical(_conta, _usuarios.usuario) &&
      _disponivel &&
      !_pausado;

  @override
  void initState() {
    super.initState();
    // Captura a conta antes da consulta para descartar respostas de outra sessão.
    _conta = _usuarios.usuario;
    WidgetsBinding.instance.addObserver(this);
    _usuarios.addListener(_conferirConta);
    unawaited(_configurar());
  }

  Future<void> _configurar() async {
    if (_conta == null) return;
    try {
      final config = await Modular.get<ServicoConfigBigchef>().listar();
      if (!mounted ||
          kIsWeb ||
          (!_ios && defaultTargetPlatform != TargetPlatform.android) ||
          config?.autenticarcomtag != 'Sim') {
        return;
      }
      final disponivel =
          await FlutterNfcKit.nfcAvailability == NFCAvailability.available;
      if (!mounted || !identical(_conta, _usuarios.usuario)) return;
      setState(() => _disponivel = disponivel);
      _agendar();
    } catch (_) {
      // Busca, QR Code e digitação de código continuam disponíveis.
    }
  }

  void _conferirConta() {
    if (!identical(_conta, _usuarios.usuario)) _interromper();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Também acompanha diálogos, o QR Code e páginas abertas pelo Navigator.
    // Compatível com o SDK mínimo usado pelo aplicativo.
    // ignore: deprecated_member_use
    final tickerAtivo = TickerMode.of(context);
    final ativa = ModalRoute.isCurrentOf(context) == true && tickerAtivo;
    _rota = ModalRoute.of(context);
    if (_visivel == ativa) return;
    _visivel = ativa;
    if (ativa) {
      _agendar();
    } else {
      // Ao voltar de outro fluxo, a próxima leitura depende do botão Ler tag.
      _pausado = true;
      _interromper();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _agendar();
    } else if (!_ios || state != AppLifecycleState.inactive) {
      _interromper();
    }
  }

  void _interromper() {
    _revisao++;
    _inicio?.cancel();
    _inicio = null;
    if (_lendo) unawaited(_encerrar());
  }

  void _agendar({Duration atraso = Duration.zero}) {
    if (!_podeLer || !_appAtivo || _processando || _inicio != null) return;
    _inicio = Timer(atraso, () {
      _inicio = null;
      if (_podeLer && _appAtivo && !_processando) unawaited(_ler());
    });
  }

  void _ativar() {
    if (_processando) return;
    _pausado = false;
    _ultimaTag = null;
    _inicio?.cancel();
    _inicio = null;
    _agendar();
  }

  Future<String?> _codigoDaTag() async {
    if (!_ios) return _canalAndroid.invokeMethod<String>('ler');
    final tag = await FlutterNfcKit.poll(
      iosMultipleTagMessage: 'Aproxime apenas uma tag.',
      iosAlertMessage: 'Aproxime a tag do atendimento.',
    );
    if (tag.ndefAvailable != true) {
      throw const FormatException('Tag sem código de atendimento.');
    }
    final dados = await FlutterNfcKit.readNDEFRecords();
    return dados.whereType<ndef.TextRecord>().firstOrNull?.text;
  }

  Future<void> _encerrar() => _encerramento ??= _encerrarLeitor();

  Future<void> _encerrarLeitor() async {
    try {
      if (_ios) {
        await FlutterNfcKit.finish();
      } else {
        await _canalAndroid.invokeMethod<void>('cancelar');
      }
    } on PlatformException {
      // A sessão também pode ter sido encerrada pelo sistema.
    } on MissingPluginException {
      // Instaladores antigos podem não ter o leitor Android da lista.
    } finally {
      _lendo = false;
      _encerramento = null;
    }
  }

  bool _valida(int revisao) => _podeLer && revisao == _revisao;

  Future<void> _ler() async {
    _processando = true;
    final revisao = _revisao;
    try {
      _lendo = true;
      final codigo = (await _codigoDaTag())?.trim();
      // O leitor nativo do Android já encerra a sessão antes de devolver o
      // código. No iPhone, a consulta pode começar enquanto a janela fecha.
      final encerramento = _ios && _lendo ? _encerrar() : null;
      if (!_ios) _lendo = false;
      if (!_valida(revisao)) return;
      if (codigo == null) {
        if (!_ios) return;
        throw const FormatException('Tag sem código de atendimento.');
      }
      if (codigo.isEmpty) {
        throw const FormatException('Tag sem código de atendimento.');
      }

      final agora = DateTime.now();
      if (codigo == _ultimaTag &&
          agora.difference(_ultimaLeitura!) < const Duration(seconds: 1)) {
        return;
      }
      _ultimaTag = codigo;
      _ultimaLeitura = agora;
      await _abrirAtendimento(codigo, revisao, encerramento);
    } on PlatformException catch (erro) {
      if (!_valida(revisao)) return;
      if (_ios || erro.code != 'tag_invalida') _pausado = true;
      if (!const {'406', '408', '409'}.contains(erro.code)) {
        _mensagem(erro.code == 'tag_invalida'
            ? 'Tag sem código de atendimento.'
            : 'Leitura da tag interrompida. Toque em Ler tag para retomar.');
      }
    } on FormatException catch (erro) {
      if (!_valida(revisao)) return;
      if (_ios) _pausado = true;
      _mensagem(erro.message.toString());
    } on MissingPluginException {
      if (_valida(revisao)) _pausado = true;
    } catch (_) {
      if (!_valida(revisao)) return;
      if (_ios) _pausado = true;
      _mensagem('Não foi possível consultar o atendimento da tag.');
    } finally {
      final encerramento = _lendo ? _encerrar() : _encerramento;
      if (encerramento != null) await encerramento;
      _processando = false;
      _agendar(atraso: _intervalo);
    }
  }

  Future<void> _abrirAtendimento(
      String codigo, int revisao, Future<void>? encerramento) async {
    final tipo = widget.tipo;
    final servico = Modular.get<ServicoCardapio>();
    final idPrevisto = widget.idAtendimentoNaLista?.call(codigo);
    final consulta = servico.listarIdCodigoQrcode(tipo, codigo);
    final prevista =
        idPrevisto == null || idPrevisto.isEmpty || idPrevisto == '0'
            ? null
            : servico.listarPorId(idPrevisto, tipo, 'Não',
                sincronizarCarrinho: false);
    prevista?.ignore();
    final dados = await consulta;
    if (!_valida(revisao)) return;
    final mesa = tipo == TipoCardapio.mesa;
    Future<Modeloworddadoscardapio> carregarDetalhe() async {
      if (idPrevisto == dados.idComandaPedido && prevista != null) {
        final antecipado = await prevista.then<Modeloworddadoscardapio?>(
            (valor) => valor,
            onError: (Object _, StackTrace __) => null);
        final recurso = mesa ? antecipado?.idMesa : antecipado?.idComanda;
        final status = dados.fechamento ? 'Fechamento' : 'Andamento';
        if (antecipado != null &&
            antecipado.id == dados.idComandaPedido &&
            recurso == dados.id &&
            antecipado.status == status) {
          return antecipado;
        }
      }
      return servico.listarPorId(dados.idComandaPedido, tipo, 'Não');
    }

    final detalhe = dados.sucesso && dados.ocupado ? carregarDetalhe() : null;
    detalhe?.ignore();
    if (encerramento != null) await encerramento;
    // O iOS pode continuar inativo durante a animação de saída do NFC.
    // Se foi para segundo plano, a revisão da leitura já mudou.
    if (!mounted || !_valida(revisao)) return;
    if (!dados.sucesso) {
      if (_ios) _pausado = true;
      _mensagem(tipo == TipoCardapio.mesa
          ? 'Nenhuma mesa encontrada para esta tag.'
          : 'Nenhuma comanda encontrada para esta tag.');
      return;
    }

    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) {
        if (!dados.ocupado) {
          return PaginaComandaDesocupada(
            id: dados.id,
            nome: dados.nome,
            tipo: tipo,
            mostrarDetalhesAposAbrir: true,
          );
        }
        return PaginaDetalhesPedido(
          idComandaPedido: dados.idComandaPedido,
          tipo: tipo,
          idMesa: mesa ? dados.id : '0',
          idComanda: mesa ? '0' : dados.id,
          consultaInicialTag: detalhe,
        );
      },
    ));
    _ultimaLeitura = DateTime.now();
  }

  void _mensagem(String texto) {
    if (!mounted || !_visivel || _rota?.isCurrent != true) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(texto)));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _usuarios.removeListener(_conferirConta);
    _interromper();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _disponivel ? _ativar : null);
}
