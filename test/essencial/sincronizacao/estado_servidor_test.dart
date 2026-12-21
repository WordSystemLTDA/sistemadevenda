import 'dart:io';

import 'package:app/src/essencial/sincronizacao/estado_servidor.dart';
import 'package:app/src/essencial/sincronizacao/sincronizador.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() => Sincronizador.instancia = null);

  test('identifica indisponibilidade de transporte', () {
    final opcoes = RequestOptions(path: '/teste');

    expect(
      EstadoServidor.indisponivel(DioException(
        requestOptions: opcoes,
        type: DioExceptionType.connectionTimeout,
      )),
      isTrue,
    );
  });

  test('identifica servidor temporariamente indisponivel', () {
    final opcoes = RequestOptions(path: '/teste');

    expect(
      EstadoServidor.indisponivel(DioException.badResponse(
        statusCode: 503,
        requestOptions: opcoes,
        response: Response<void>(requestOptions: opcoes, statusCode: 503),
      )),
      isTrue,
    );
  });

  test('reconhece socket descartado nas leituras', () {
    bool indisponivel(String rota, String metodo, String mensagem) =>
        EstadoServidor.indisponivel(DioException(
          requestOptions: RequestOptions(path: rota, method: metodo),
          error: HttpException(mensagem),
        ));

    expect(indisponivel('sincronizacao/estado.php', 'GET', 'Bad file descriptor'),
        isTrue);
    expect(indisponivel('produtos/listar.php', 'GET', 'Invalid response'),
        isFalse);
    expect(indisponivel('sincronizacao/operacoes.php', 'POST',
        'Bad file descriptor'), isFalse);
  });

  test('nao oculta falha funcional', () {
    expect(EstadoServidor.indisponivel(StateError('Dados inválidos')), isFalse);
  });
}
