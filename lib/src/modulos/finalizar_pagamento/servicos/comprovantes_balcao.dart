import 'dart:convert';
import 'dart:developer';

import 'package:app/src/essencial/api/socket/server.dart';
import 'package:app/src/essencial/config_sistema.dart';
import 'package:app/src/essencial/provedores/usuario/usuario_provedor.dart';
import 'package:app/src/essencial/servicos/servico_config_bigchef.dart';
import 'package:app/src/essencial/utils/impressao.dart';
import 'package:app/src/essencial/utils/numero_pedido_operacional.dart';
import 'package:app/src/modulos/balcao/provedores/provedor_balcao.dart';
import 'package:app/src/modulos/balcao/servicos/servico_balcao.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_nome_lancamento.dart';
import 'package:app/src/modulos/cardapio/paginas/pagina_cardapio.dart';
import 'package:app/src/modulos/cardapio/provedores/provedor_cardapio.dart';
import 'package:app/src/modulos/cardapio/provedores/provedor_carrinho.dart';
import 'package:brasil_fields/brasil_fields.dart';
import 'package:flutter_modular/flutter_modular.dart';

/// Executado somente após a quitação confirmada no servidor.
/// Uma falha na leitura dos comprovantes não deve repetir o pagamento.
Future<bool> emitirComprovantesBalcao({
  required String idvenda,
  required String numeroConfirmado,
  required String tipoSelecionado,
  required ProvedorBalcao provedorBalcao,
  required ProvedorCardapio provedorCardapio,
  required ProvedorCarrinho carrinhoProvedor,
}) async {
  try {
    final servico = Modular.get<ServicoBalcao>();
    final usuarioProvedor = Modular.get<UsuarioProvedor>();
    final server = Modular.get<Server>();
    final produtos =
        carrinhoProvedor.itensCarrinho.listaComandosPedidos.toList();
    final (_, configuracaoImpressao) = await (
      provedorBalcao.listar(),
      Modular.get<ServicoConfigBigchef>().listar(forcarAtualizacao: true),
    ).wait;
    final vendaBalcao =
        provedorBalcao.dados.where((venda) => venda.id == idvenda).firstOrNull;
    if (vendaBalcao == null) return false;

    final numeroPedido = numeroPedidoParaImpressao(
      numeroConfirmado,
      alternativo: vendaBalcao.numeropedido,
    );
    server.write(jsonEncode({
      'tipo': TipoCardapio.balcao.nome,
      'nomeConexao': usuarioProvedor.usuario!.nome,
    }));

    final imprimirPreparoNoComprovante = configuracaoImpressao
            ?.imprimePreparoNoComprovanteConsumacao ??
        provedorCardapio.configBigchef?.imprimePreparoNoComprovanteConsumacao ??
        false;
    if (configuracaoImpressao != null) {
      provedorCardapio.configBigchef = configuracaoImpressao;
    }

    if (!imprimirPreparoNoComprovante) {
      await Impressao.comprovanteDePedido(
        local: '',
        tipoTela: TipoCardapio.balcao,
        comanda: "Balcão $idvenda",
        numeroPedido: numeroPedido,
        nomeCliente: vendaBalcao.nomecliente,
        observacaoDoPedido: vendaBalcao.observacaoDoPedido,
        nomeEmpresa: vendaBalcao.nomeEmpresa,
        produtos: produtos,
        tipodeentrega: vendaBalcao.tipoEntregaComprovante(
          selecionado: tipoSelecionado,
        ),
      );
    }

    final (informacoes, parcelas) = await (
      servico.listarPorId(idvenda),
      servico.listarFinanceiroVenda(idvenda),
    ).wait;

    final duration =
        DateTime.now().difference(DateTime.parse(vendaBalcao.dataHora));
    final newDuration = ConfigSistema.formatarHora(duration);

    Impressao.comprovanteDeConsumo(
      tipoTela: TipoCardapio.balcao,
      agruparPorDestino: false,
      valorentrega: informacoes.informacoes.valorentrega,
      nomeEmpresa: vendaBalcao.nomeEmpresa,
      produtos: informacoes.produtos,
      nomelancamento: List<ModeloNomeLancamento>.from(parcelas.map((elemento) {
        return ModeloNomeLancamento(
            nome: elemento.entradaMov,
            valor: UtilBrasilFields.converterMoedaParaDouble(elemento.valorMovF)
                .toStringAsExponential(2));
      })),
      somaValorHistorico: informacoes.informacoes.subtotal,
      cnpjEmpresa: informacoes.informacoes.docempresa,
      celularEmpresa: informacoes.informacoes.celularempresa,
      enderecoEmpresa: informacoes.informacoes.enderecoempresa,
      permanencia: newDuration,
      local: '',
      total: informacoes.informacoes.subtotal,
      valordesconto: informacoes.informacoes.valordodesconto,
      valoracrescimo: informacoes.informacoes.acrescimo,
      codigoCupom: informacoes.informacoes.codigoCupom,
      descontoCupom: informacoes.informacoes.descontoCupom,
      numeroPedido: numeroPedido,
      comanda: 'Balcão $idvenda',
      tipodeentrega: vendaBalcao.tipoEntregaComprovante(
        registrado: informacoes.informacoes.tipodeentrega,
        selecionado: tipoSelecionado,
      ),
      nomeCliente: (informacoes.informacoes.nomeCliente == ''
              ? null
              : informacoes.informacoes.nomeCliente) ??
          'Sem Cliente',
    );
    return true;
  } catch (erro, pilha) {
    log('Falha ao gerar comprovantes de uma venda já paga no Balcão.',
        error: erro, stackTrace: pilha);
    return false;
  }
}
