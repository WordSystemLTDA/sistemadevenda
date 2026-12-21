import 'package:app/src/essencial/provedores/usuario/usuario_modelo.dart';
import 'package:app/src/essencial/servicos/modelos/modelo_config_bigchef.dart';
import 'package:flutter/material.dart';
import '../../diagnosticos/servico_diagnostico.dart';

class UsuarioProvedor extends ChangeNotifier {
  UsuarioModelo? _usuario;
  // Somente em memória. O login offline não autoriza operações bancárias.
  String tokenC6 = '';
  ModeloConfigBigchef? _configbigchef;

  UsuarioModelo? get usuario => _usuario;
  ModeloConfigBigchef? get configbigchef => _configbigchef;

  void setUsuario(UsuarioModelo? novoUsuario) {
    tokenC6 = '';
    if (novoUsuario == null) ServicoDiagnostico.instancia.encerrarEnvio();
    ServicoDiagnostico.instancia.atualizarContexto(
        {'empresa': novoUsuario?.empresa, 'usuario_id': novoUsuario?.id});
    if (novoUsuario?.empresa != _usuario?.empresa) {
      _configbigchef = null;
    }
    _usuario = novoUsuario;

    notifyListeners();
  }

  void setConfigBigChef(ModeloConfigBigchef? config) {
    _configbigchef = config;
    notifyListeners();
  }
}
