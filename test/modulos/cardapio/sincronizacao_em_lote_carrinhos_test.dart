import 'dart:convert';

import 'package:app/src/essencial/sincronizacao/banco_local.dart';
import 'package:app/src/modulos/cardapio/modelos/contexto_carrinho.dart';
import 'package:app/src/modulos/cardapio/servicos/armazenamento_carrinhos.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _BancoContado extends BancoLocal {
  _BancoContado(super.db);

  int leituras = 0;
  int gravacoes = 0;

  @override
  Future<String?> ler(String chave) {
    leituras++;
    return super.ler(chave);
  }

  @override
  Future<void> gravar(String chave, String valor) {
    gravacoes++;
    return super.gravar(chave, valor);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  for (final tipo in ['mesa', 'comanda']) {
    test('33 recursos de $tipo usam uma leitura e preservam os rascunhos',
        () async {
      SharedPreferences.setMockInitialValues({});
      final local = await BancoLocal.abrir(
          factory: databaseFactoryFfi, path: inMemoryDatabasePath);
      final banco = _BancoContado(local.db);
      BancoLocal.instancia = banco;
      final carrinhos = ArmazenamentoCarrinhos();
      addTearDown(() async {
        carrinhos.dispose();
        BancoLocal.instancia = null;
        await banco.db.close();
      });

      ContextoCarrinho contexto(int i, {String empresa = '32'}) =>
          ContextoCarrinho(
              empresa: empresa,
              tipo: tipo,
              idAtendimento: 'a$i',
              idRecurso: '$i');
      final outra = contexto(1, empresa: '33');
      final registros = {
        for (final c in [for (int i = 1; i <= 33; i++) contexto(i), outra])
          c.chave: {
            ...c.toMap(),
            'bloqueado': false,
            'itens': [
              {'id': c.idAtendimento}
            ],
          },
      };
      await local.gravar(local.chaveCarrinhos, jsonEncode(registros));
      var avisos = 0;
      carrinhos.addListener(() => avisos++);
      Future<void> atualizar() =>
          carrinhos.sincronizarRecursos(empresa: '32', tipo: tipo, recursos: [
            for (int i = 1; i <= 33; i++)
              (
                idRecurso: '$i',
                idAtendimento: i == 2 ? 'novo' : 'a$i',
                idServidorDaAbertura: null,
                aberto: true,
                bloqueado: i.isOdd,
              )
          ]);
      await atualizar();
      expect([banco.leituras, banco.gravacoes, avisos], [1, 1, 1]);
      final dados = jsonDecode((await local.ler(local.chaveCarrinhos))!) as Map;
      expect(dados[outra.chave], registros[outra.chave]);
      expect(dados[contexto(2).chave]['encerrado'], isTrue);
      for (int i = 1; i <= 33; i++) {
        final salvo = dados[contexto(i).chave];
        expect(salvo['bloqueado'], i.isOdd);
        expect(salvo['itens'].single['id'], 'a$i');
      }
      await atualizar();
      expect([banco.leituras, banco.gravacoes, avisos], [2, 1, 1]);
    });
  }
}
