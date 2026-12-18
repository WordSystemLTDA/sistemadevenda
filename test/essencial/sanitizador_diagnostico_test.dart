import 'package:flutter_test/flutter_test.dart';
import 'package:app/src/essencial/diagnosticos/sanitizador_diagnostico.dart';

void main() {
  test('bloco de mídia grande não impede ocultar chaves e e-mail no mesmo texto', () {
    final bloco = 'A' * 18000;
    final dados = SanitizadorDiagnostico.limpar(
      'base=$bloco==; x-token=privado; minha_licenca_online: "lic"; teste+cx@empresa.test',
    );
    expect(dados, 'base=$bloco==; [dado oculto]; [dado oculto]; [email oculto]');
    expect(SanitizadorDiagnostico.limpar(bloco), bloco);
  });
}
