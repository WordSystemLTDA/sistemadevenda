import 'package:app/src/essencial/shared_prefs/chaves_sharedpreferences.dart';
import 'package:app/src/essencial/shared_prefs/modelo_conexao.dart';

class Apis {
  static const versaoApiVenda = 49;
  static const _caminhoApiVenda =
      '/sistema/apis_restaurantes/api_restaurantes_venda/api$versaoApiVenda/';

  final ConfigSharedPreferences _config = ConfigSharedPreferences();

  Future<ModeloConexao> getConexao({String tipo = ''}) async {
    final conexao = await _config.getConexao();

    if (conexao!.tipoConexao == 'online' || tipo == 'online') {
      return ModeloConexao(
        tipoConexao: 'online',
        servidor: 'https://bigchef.com.br$_caminhoApiVenda',
        porta: '',
      );
    }

    return ModeloConexao(
      tipoConexao: conexao.tipoConexao,
      porta: conexao.porta,
      servidor: 'http://${conexao.servidor}$_caminhoApiVenda',
    );
  }
}
