import 'dart:convert';
import 'dart:async';
import 'dart:math';

import 'package:app/src/app_widget.dart';
import 'package:app/src/essencial/api/socket/server.dart';
import 'package:app/src/essencial/config_sistema.dart';
import 'package:app/src/essencial/provedores/usuario/usuario_modelo.dart';
import 'package:app/src/essencial/provedores/usuario/usuario_provedor.dart';
import 'package:app/src/essencial/utils/dados_impressao_preparo.dart';
import 'package:app/src/essencial/utils/nome_cliente_atendimento.dart';
import 'package:app/src/essencial/utils/numero_pedido_operacional.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_dados_cardapio.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_destino_impressao.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_nome_lancamento.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_produto.dart';
import 'package:app/src/modulos/cardapio/paginas/pagina_cardapio.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:flutter/material.dart';

class Impressao {
  static int _sequencialRequisicao = 0;

  static String _gerarIdentificadorRequisicao() {
    _sequencialRequisicao++;
    final aleatorio = Random.secure().nextInt(0x7fffffff).toRadixString(16);
    return '${DateTime.now().microsecondsSinceEpoch}_${_sequencialRequisicao}_$aleatorio';
  }

  static String _normalizarNomeComputadorDestino(
      String? nomeComputadorDestino) {
    return (nomeComputadorDestino ?? '').trim();
  }

  static final _prefixoMesa =
      RegExp(r'^(?:mesa(?:\s*[:-]\s*|\s+|$))+', caseSensitive: false);
  static final _prefixoReimpressao =
      RegExp(r'^reimpressão\s*-\s*', caseSensitive: false);
  static final _prefixoComanda = RegExp(r'^comanda\s*:', caseSensitive: false);

  static String? _identificarMesa(String texto) {
    final nome = texto.trim().replaceFirst(_prefixoMesa, '').trim();
    if (const {'', '0', 'sem mesa', 'sem comanda'}
            .contains(nome.toLowerCase()) ||
        _prefixoComanda.hasMatch(nome)) {
      return null;
    }
    return nome;
  }

  static String _normalizarLocal(
      TipoCardapio tipo, String local, String atendimento) {
    if (tipo != TipoCardapio.mesa && tipo != TipoCardapio.comanda) {
      final texto = local.trim();
      return texto.isEmpty ? 'Sem Mesa' : texto;
    }
    final mesa = _identificarMesa(local) ??
        (tipo == TipoCardapio.mesa
            ? _identificarMesa(
                atendimento.trim().replaceFirst(_prefixoReimpressao, ''))
            : null);
    return mesa == null ? 'Sem Mesa' : 'Mesa: $mesa';
  }

  static Map<String, List<Modelowordprodutos>>
      _agruparProdutosPorComputadorDestino(
    List<Modelowordprodutos> produtos,
  ) {
    final Map<String, List<Modelowordprodutos>> grupos =
        <String, List<Modelowordprodutos>>{};

    for (final Modelowordprodutos produto in produtos) {
      final String nomeComputadorDestino = _normalizarNomeComputadorDestino(
        produto.destinoDeImpressao?.nomedopc,
      );

      if (nomeComputadorDestino.isEmpty) {
        continue;
      }

      grupos
          .putIfAbsent(nomeComputadorDestino, () => <Modelowordprodutos>[])
          .add(produto);
    }

    return grupos;
  }

  static List<String> prepararComprovanteDePedido({
    List<Modelowordprodutos> produtos = const [],
    String comanda = 'Sem Comanda',
    String numeroPedido = '0',
    String? nomeCliente,
    String? observacaoDoPedido,
    String nomeEmpresa = '',
    String tipodeentrega = '',
    String local = '',
    TipoCardapio tipoTela = TipoCardapio.balcao,
    bool enviarDeVolta = true,
  }) {
    if (!enviarDeVolta || produtos.isEmpty) return [];
    final usuario = Modular.get<UsuarioProvedor>();
    final localImpressao = _normalizarLocal(tipoTela, local, comanda);
    final grupos = DadosImpressaoPreparo.porComputador(
      produtos,
      modeloValorBorda: usuario.usuario?.configuracoes?.modelovaloradicionalpizza,
      imprimirCodigoSaboresPizza:
          usuario.configbigchef?.imprimeCodigoSaboresPizza ?? false,
    );
    // Serializa todos os destinos antes de qualquer operacao assincrona ou limpeza do carrinho.
    return grupos.entries
        .map((grupo) => jsonEncode({
              'idRequisicao': _gerarIdentificadorRequisicao(),
              'tipo': tipoTela.nome,
              'tipoImpressao': '1',
              'protocoloImpressao': 2,
              if (grupo.key.isNotEmpty) 'nomedopc': grupo.key,
              'nomeConexao': usuario.usuario?.nome ?? 'Sem Nome',
              'produtos': grupo.value,
              'comanda': comanda,
              'numeroPedido': numeroPedido,
              'nomeCliente': nomeClienteAtendimento(nomeCliente, observacaoDoPedido),
              'nomeEmpresa': nomeEmpresa,
              'tipodeentrega': tipodeentrega,
              'local': localImpressao,
              'nomeUsuario': usuario.usuario?.nome ?? '',
              'idEmpresa': usuario.usuario?.empresa ?? '0',
              'idUsuario': usuario.usuario?.id ?? '1',
              'enviarDeVolta': enviarDeVolta,
            }))
        .toList(growable: false);
  }

  static bool _temDestinoConfigurado(ModeloDestinoImpressao? destino) {
    if (destino == null) return false;
    final nome = destino.nomeDaImpressora.trim().toLowerCase();
    return nome.isNotEmpty && nome != 'sem impressora';
  }

  static List<String> prepararCancelamentoDeItem({
    required Modelowordprodutos produto,
    ModeloDestinoImpressao? destinoCaixa,
    String comanda = 'Sem Comanda',
    String numeroPedido = '0',
    String nomeCliente = '',
    String nomeEmpresa = '',
    String tipodeentrega = '',
    String local = '',
    TipoCardapio tipoTela = TipoCardapio.balcao,
  }) {
    final itemCancelado = Modelowordprodutos.fromMap(produto.toMap());
    final destinoOriginal = produto.destinoDeImpressao;
    if (!_temDestinoConfigurado(destinoOriginal) &&
        destinoOriginal?.nomeDaImpressora.trim().toLowerCase() !=
            'sem impressora') {
      itemCancelado.destinoDeImpressao = destinoCaixa;
    }
    itemCancelado.nome = 'CANCELAMENTO - ${produto.nome}';
    final observacaoOriginal = (produto.observacao ?? '').trim();
    itemCancelado.observacao = observacaoOriginal.isEmpty
        ? 'Item cancelado pelo App Garçom.'
        : 'Item cancelado pelo App Garçom. Obs. original: $observacaoOriginal';

    final mensagens = prepararComprovanteDePedido(
      produtos: [itemCancelado],
      comanda: comanda,
      numeroPedido: numeroPedido,
      nomeCliente: nomeCliente,
      nomeEmpresa: nomeEmpresa,
      tipodeentrega: tipodeentrega,
      local: local,
      tipoTela: tipoTela,
    );

    return mensagens.map((mensagem) {
      final dados = jsonDecode(mensagem) as Map<String, dynamic>;
      dados['cancelamento'] = true;
      dados['tipoComprovante'] = 'cancelamento_item';
      dados['tituloImpressao'] = 'CANCELAMENTO DE ITEM';
      return jsonEncode(dados);
    }).toList(growable: false);
  }

  static Future<void> comprovanteDePedido({
    List<Modelowordprodutos> produtos = const [],
    String comanda = 'Sem Comanda',
    String numeroPedido = '0',
    String? nomeCliente,
    String? observacaoDoPedido,
    String nomeEmpresa = '',
    String tipodeentrega = '',
    String local = '',
    TipoCardapio tipoTela = TipoCardapio.balcao,
    bool imprimirSomenteLocal = false,
    bool enviarDeVolta = true,
  }) async {
    final mensagens = prepararComprovanteDePedido(
      produtos: produtos,
      comanda: comanda,
      numeroPedido: numeroPedido,
      nomeCliente: nomeCliente,
      observacaoDoPedido: observacaoDoPedido,
      nomeEmpresa: nomeEmpresa,
      tipodeentrega: tipodeentrega,
      local: local,
      tipoTela: tipoTela,
      enviarDeVolta: enviarDeVolta,
    );
    if (mensagens.isNotEmpty) {
      // O pagamento ja foi salvo. A falha de impressao nao bloqueia a saida.
      unawaited(() async {
        try {
          await Modular.get<Server>().enviarImpressoes(mensagens);
        } catch (_) {
          final context = navigatorKey?.currentContext;
          if (context == null || !context.mounted) return;
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(
            content: Text(
                'Pedido salvo. A impressão não foi salva; confira com a cozinha.'),
            showCloseIcon: true,
          ));
        }
      }());
    }
  }

  static Future<void> comprovanteDeCupomNaoFiscal({
    ModeloDestinoImpressao? destinoDeImpressao,
    String idVenda = '0',
    String tipo = '',
  }) async {
    var server = Modular.get<Server>();
    var usuario = Modular.get<UsuarioProvedor>();

    if (destinoDeImpressao != null || idVenda.isNotEmpty) {
      server.write(jsonEncode({
        'idRequisicao': _gerarIdentificadorRequisicao(),
        'tipoImpressao': '4',
        'nomedopc': destinoDeImpressao?.nomedopc ?? '',
        'nomeConexao': usuario.usuario?.nome ?? 'Sem Nome',
        'destinoDeImpressao': destinoDeImpressao?.toMap(),
        'nomeDaImpressora': destinoDeImpressao?.nomeDaImpressora ?? '',
        'tamanhoDoPapel': destinoDeImpressao?.tamanhoDoPapel ?? '',
        'avancoPapel': destinoDeImpressao?.avancoPapel ?? '',
        if (destinoDeImpressao?.avisoSonoro == 'Sim') 'avisoSonoro': 'Sim',
        'id': idVenda,
        'tipo': tipo,
        'nomeUsuario': usuario.usuario?.nome ?? '',
        'idEmpresa': usuario.usuario?.empresa ?? '0',
        'idUsuario': usuario.usuario?.id ?? '1',
      }));
    }
  }

  static Future<void> comprovanteDeCupomFiscal({
    ModeloDestinoImpressao? destinoDeImpressao,
    String idVenda = '0',
    String tipo = '',
  }) async {
    // ComprovanteDeCupomFiscal(
    //   idVenda,
    //   destinoDeImpressao!,
    // ).call(tipo);
  }

  static Future<void> comprovanteCaixaFechamento({
    String datainicial = '',
    String datafinal = '',
    String tipodefechamentocaixa = '',
    ModeloDestinoImpressao? destinoImpressaoCaixa,
  }) async {
    // ComprovanteCaixaFechamento(
    //   datainicial,
    //   datafinal,
    //   tipodefechamentocaixa,
    //   destinoImpressaoCaixa,
    // ).call();
  }

  static Future<void> comprovanteCaixaMovimento({
    String tipomovimento = '',
    ModeloDestinoImpressao? destinoImpressaoCaixa,
  }) async {
    // ComprovanteCaixaMovimento(
    //   tipomovimento,
    //   destinoImpressaoCaixa,
    // ).call();
  }

  static Map<String, String> _preferenciasEntregador(UsuarioProvedor usuario) {
    final config = usuario.configbigchef;
    if (config == null) return const {};
    return {
      'aumentarfontenumeropedidoentregador':
          config.aumentarfontenumeropedidoentregador,
      'aumentarfontetotaisentregador': config.aumentarfontetotaisentregador,
      'aumentarfontepagamentoentregador':
          config.aumentarfontepagamentoentregador,
      'ativarnumerooperacionalpedido': config.ativarnumerooperacionalpedido,
      'imprimirnumerooperacionalentregador':
          config.imprimirnumerooperacionalentregador,
      'numerodopedidodestaquecomprovante':
          config.numerodopedidodestaquecomprovante,
    };
  }

  static void comprovanteDoEntregador({
    List<Modelowordprodutos> produtos = const [],
    List<ModeloNomeLancamento> nomelancamento = const [],
    String somaValorHistorico = '',
    String celularEmpresa = '',
    String cnpjEmpresa = '',
    String enderecoEmpresa = '',
    String nomeEmpresa = '',
    String total = '',
    String permanencia = '',
    String nomeCliente = '',
    String celularCliente = '',
    String enderecoCliente = '',
    String valortroco = '0',
    String valorentrega = '0',
    String numeroPedido = '0',
    String tipodeentrega = '0',
    String numeroCliente = '',
    String bairroCliente = '',
    String complementoCliente = '',
    String cidadeCliente = '',
    String valordesconto = '',
    String valoracrescimo = '',
    String? codigoCupom,
    String? descontoCupom,
    bool imprimirSomenteLocal = false,
    bool enviarDeVolta = true,
  }) {
    var server = Modular.get<Server>();
    var usuario = Modular.get<UsuarioProvedor>();

    if (enviarDeVolta == true && produtos.isNotEmpty) {
      final Map<String, List<Modelowordprodutos>> grupos =
          _agruparProdutosPorComputadorDestino(produtos);

      if (grupos.isNotEmpty) {
        for (final MapEntry<String, List<Modelowordprodutos>> grupo
            in grupos.entries) {
          server.write(jsonEncode({
            'idRequisicao': _gerarIdentificadorRequisicao(),
            'tipo': TipoCardapio.delivery.nome,
            'tipoImpressao': '3',
            ..._preferenciasEntregador(usuario),
            'nomedopc': grupo.key,
            'nomeConexao': usuario.usuario?.nome ?? 'Sem Nome',
            'produtos': grupo.value.map((e) => e.toMap(paraImpressao: true)).toList(),
            'nomelancamento': nomelancamento.map((e) => e.toMap()).toList(),
            'somaValorHistorico': somaValorHistorico,
            'celularEmpresa': celularEmpresa,
            'cnpjEmpresa': cnpjEmpresa,
            'enderecoEmpresa': enderecoEmpresa,
            'nomeEmpresa': nomeEmpresa,
            'total': total,
            'permanencia': permanencia,
            'valorentrega': valorentrega,
            'valordesconto': valordesconto,
            'valoracrescimo': valoracrescimo,
            if (codigoCupom != null) 'codigo_cupom': codigoCupom,
            if (descontoCupom != null) 'desconto_cupom': descontoCupom,
            'numeroPedido': numeroPedido,
            'tipodeentrega': tipodeentrega,
            'nomeCliente': nomeCliente,
            'celularCliente': celularCliente,
            'enderecoCliente': enderecoCliente,
            'valortroco': valortroco,
            'numeroCliente': numeroCliente,
            'bairroCliente': bairroCliente,
            'complementoCliente': complementoCliente,
            'cidadeCliente': cidadeCliente,
            'nomeUsuario': usuario.usuario?.nome ?? '',
            'idEmpresa': usuario.usuario?.empresa ?? '0',
            'idUsuario': usuario.usuario?.id ?? '1',
            'enviarDeVolta': enviarDeVolta,
          }));
        }
        return;
      }

      server.write(jsonEncode({
        'idRequisicao': _gerarIdentificadorRequisicao(),
        'tipo': TipoCardapio.delivery.nome,
        'tipoImpressao': '3',
        ..._preferenciasEntregador(usuario),
        'nomeConexao': usuario.usuario?.nome ?? 'Sem Nome',
        'produtos': produtos.map((e) => e.toMap(paraImpressao: true)).toList(),
        'nomelancamento': nomelancamento.map((e) => e.toMap()).toList(),
        'somaValorHistorico': somaValorHistorico,
        'celularEmpresa': celularEmpresa,
        'cnpjEmpresa': cnpjEmpresa,
        'enderecoEmpresa': enderecoEmpresa,
        'nomeEmpresa': nomeEmpresa,
        'total': total,
        'permanencia': permanencia,
        'valorentrega': valorentrega,
        'valordesconto': valordesconto,
        'valoracrescimo': valoracrescimo,
        if (codigoCupom != null) 'codigo_cupom': codigoCupom,
        if (descontoCupom != null) 'desconto_cupom': descontoCupom,
        'numeroPedido': numeroPedido,
        'tipodeentrega': tipodeentrega,
        'nomeCliente': nomeCliente,
        'celularCliente': celularCliente,
        'enderecoCliente': enderecoCliente,
        'valortroco': valortroco,
        'numeroCliente': numeroCliente,
        'bairroCliente': bairroCliente,
        'complementoCliente': complementoCliente,
        'cidadeCliente': cidadeCliente,
        'nomeUsuario': usuario.usuario?.nome ?? '',
        'idEmpresa': usuario.usuario?.empresa ?? '0',
        'idUsuario': usuario.usuario?.id ?? '1',
        'enviarDeVolta': enviarDeVolta,
      }));
    }
  }

  static List<String> prepararComprovanteDaConta(
    Modeloworddadoscardapio atendimento,
    TipoCardapio tipo, {
    UsuarioModelo? autor,
    String? idRequisicao,
    String troco = '0',
  }) {
    final abertura = DateTime.tryParse(atendimento.dataAbertura ?? '');
    return prepararComprovanteDeConsumo(
      tipoTela: tipo,
      agruparPorDestino: false,
      autor: autor,
      idRequisicao: idRequisicao,
      produtos: atendimento.produtos ?? const [],
      nomelancamento: atendimento.nomelancamento ?? const [],
      somaValorHistorico: atendimento.somaValorHistorico ?? '0',
      celularEmpresa: atendimento.celularEmpresa ?? '',
      cnpjEmpresa: atendimento.cnpjEmpresa ?? '',
      enderecoEmpresa: atendimento.enderecoEmpresa ?? '',
      nomeEmpresa: atendimento.nomeEmpresa ?? autor?.nomeEmpresa ?? '',
      numeroPedido: numeroPedidoParaImpressao(atendimento.numeroPedido),
      total: atendimento.valorTotal ?? '0',
      local: tipo == TipoCardapio.mesa
          ? atendimento.nomeMesa ?? atendimento.nome ?? ''
          : atendimento.nome ?? '',
      permanencia: abertura == null
          ? ''
          : ConfigSistema.formatarHora(DateTime.now().difference(abertura)),
      valorentrega: atendimento.valorentrega ?? '0',
      valortaxadeservico: atendimento.valorTaxaServico ?? '0',
      valordesconto: atendimento.valorDesconto ?? '0',
      codigoCupom: atendimento.codigoCupom,
      descontoCupom: atendimento.descontoCupom,
      valoracrescimo: atendimento.valorAcrescimo ?? '0',
      valortroco: troco,
      tipodeentrega: atendimento.tipodeentrega ?? '',
      observacaoDoPedido: atendimento.observacaoDoPedido ?? '',
      comanda: atendimento.nome ?? '',
      nomeCliente: nomeClienteAtendimento(
          atendimento.nomeCliente, atendimento.observacaoDoPedido),
    );
  }

  static List<String> prepararComprovanteDeConsumo({
    List<Modelowordprodutos> produtos = const [],
    List<ModeloNomeLancamento> nomelancamento = const [],
    String somaValorHistorico = '',
    String celularEmpresa = '',
    String cnpjEmpresa = '',
    String enderecoEmpresa = '',
    String nomeEmpresa = '',
    String numeroPedido = '',
    String total = '',
    String local = '',
    String permanencia = '',
    String valorentrega = '',
    String valortaxadeservico = '',
    String valordesconto = '',
    String? codigoCupom,
    String? descontoCupom,
    String valoracrescimo = '',
    String valortroco = '0',
    String tipodeentrega = '',
    String nomeCliente = '',
    String observacaoDoPedido = '',
    String comanda = '',
    bool imprimirSomenteLocal = false,
    bool enviarDeVolta = true,
    TipoCardapio tipoTela = TipoCardapio.delivery,
    bool agruparPorDestino = true,
    UsuarioModelo? autor,
    String? idRequisicao,
  }) {
    if (!enviarDeVolta || produtos.isEmpty) return const [];
    final usuario = autor ?? Modular.get<UsuarioProvedor>().usuario;

    String mensagem(List<Modelowordprodutos> itens, {String? nomeComputador}) =>
        jsonEncode({
          'idRequisicao': idRequisicao ?? _gerarIdentificadorRequisicao(),
          'protocoloImpressao': 2,
          'tipo': tipoTela.nome,
          'tipoImpressao': '2',
          if (nomeComputador?.isNotEmpty == true) 'nomedopc': nomeComputador,
          'nomeConexao': usuario?.nome ?? 'Sem Nome',
          'produtos': itens.map((e) => e.toMap(paraImpressao: true)).toList(),
          'nomelancamento': nomelancamento.map((e) => e.toMap()).toList(),
          'somaValorHistorico': somaValorHistorico,
          'celularEmpresa': celularEmpresa,
          'cnpjEmpresa': cnpjEmpresa,
          'enderecoEmpresa': enderecoEmpresa,
          'nomeEmpresa': nomeEmpresa,
          'numeroPedido': numeroPedido,
          'total': total,
          'local': local,
          'permanencia': permanencia,
          'valorentrega': valorentrega,
          'valortaxadeservico': valortaxadeservico,
          'valordesconto': valordesconto,
          if (codigoCupom != null) 'codigo_cupom': codigoCupom,
          if (descontoCupom != null) 'desconto_cupom': descontoCupom,
          'valoracrescimo': valoracrescimo,
          'valortroco': valortroco,
          'tipodeentrega': tipodeentrega,
          'nomeUsuario': usuario?.nome ?? '',
          'idEmpresa': usuario?.empresa ?? '0',
          'idUsuario': usuario?.id ?? '1',
          'nomeCliente': nomeCliente,
          'observacaoDoPedido': observacaoDoPedido,
          'comanda': comanda,
          'enviarDeVolta': enviarDeVolta,
        });

    final grupos = agruparPorDestino
        ? _agruparProdutosPorComputadorDestino(produtos)
        : <String, List<Modelowordprodutos>>{};
    if (grupos.isNotEmpty) {
      return grupos.entries
          .map((grupo) => mensagem(grupo.value, nomeComputador: grupo.key))
          .toList(growable: false);
    }
    return [mensagem(produtos)];
  }

  static void comprovanteDeConsumo({
    List<Modelowordprodutos> produtos = const [],
    List<ModeloNomeLancamento> nomelancamento = const [],
    String somaValorHistorico = '',
    String celularEmpresa = '',
    String cnpjEmpresa = '',
    String enderecoEmpresa = '',
    String nomeEmpresa = '',
    String numeroPedido = '',
    String total = '',
    String local = '',
    String permanencia = '',
    String valorentrega = '',
    String valortaxadeservico = '',
    String valordesconto = '',
    String? codigoCupom,
    String? descontoCupom,
    String valoracrescimo = '',
    String tipodeentrega = '',
    String nomeCliente = '',
    String observacaoDoPedido = '',
    String comanda = '',
    bool imprimirSomenteLocal = false,
    bool enviarDeVolta = true,
    TipoCardapio tipoTela = TipoCardapio.delivery,
    bool agruparPorDestino = true,
  }) {
    final server = Modular.get<Server>();
    final mensagens = prepararComprovanteDeConsumo(
      produtos: produtos,
      nomelancamento: nomelancamento,
      somaValorHistorico: somaValorHistorico,
      celularEmpresa: celularEmpresa,
      cnpjEmpresa: cnpjEmpresa,
      enderecoEmpresa: enderecoEmpresa,
      nomeEmpresa: nomeEmpresa,
      numeroPedido: numeroPedido,
      total: total,
      local: local,
      permanencia: permanencia,
      valorentrega: valorentrega,
      valortaxadeservico: valortaxadeservico,
      valordesconto: valordesconto,
      codigoCupom: codigoCupom,
      descontoCupom: descontoCupom,
      valoracrescimo: valoracrescimo,
      tipodeentrega: tipodeentrega,
      nomeCliente: nomeCliente,
      observacaoDoPedido: observacaoDoPedido,
      comanda: comanda,
      imprimirSomenteLocal: imprimirSomenteLocal,
      enviarDeVolta: enviarDeVolta,
      tipoTela: tipoTela,
      agruparPorDestino: agruparPorDestino,
    );
    for (final mensagem in mensagens) {
      server.write(mensagem);
    }
  }
}
