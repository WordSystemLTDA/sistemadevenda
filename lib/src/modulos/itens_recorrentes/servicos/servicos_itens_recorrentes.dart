import 'package:app/src/essencial/api/dio_cliente.dart';
import 'package:app/src/essencial/provedores/usuario/usuario_provedor.dart';
import 'package:app/src/modulos/cardapio/modelos/modelo_dados_cardapio.dart';
import 'package:app/src/modulos/cardapio/modelos/contexto_carrinho.dart';
import 'package:app/src/modulos/cardapio/servicos/armazenamento_carrinhos.dart';
import 'package:app/src/modulos/cardapio/servicos/servico_cardapio.dart';
import 'package:app/src/modulos/cardapio/paginas/pagina_cardapio.dart';

class ServicosItensRecorrentes {
  final DioCliente dio;
  final UsuarioProvedor usuarioProvedor;

  ServicosItensRecorrentes(this.dio, this.usuarioProvedor);

  Future<Modeloworddadoscardapio> listarPorId(
      String id, TipoCardapio tipo, String mostraritens,
      {String? codigoQrcode}) async {
    // A consulta de Pedidos também resolve aberturas locais e inclui os
    // lançamentos ainda na fila de envio, com a identidade do atendimento.
    final dados = await ServicoCardapio(dio, usuarioProvedor)
        .listarPorId(id, tipo, mostraritens, codigoQrcode: codigoQrcode);
    if (dados.id == id && dados.status == 'Andamento') {
      final mesa = tipo == TipoCardapio.mesa;
      await ArmazenamentoCarrinhos.instancia
          .importarRecorrentes(ContextoCarrinho(
        empresa: usuarioProvedor.usuario?.empresa ?? '',
        tipo: tipo.name,
        idAtendimento: id,
        idRecurso: (mesa ? dados.idMesa : dados.idComanda) ?? '',
      ));
    }
    return dados;
  }
}
