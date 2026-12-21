import 'dart:async';

import 'package:clock/clock.dart';

/// Executa a primeira leitura imediatamente e agrupa os eventos recebidos
/// durante a consulta em uma nova leitura com os parametros mais recentes.
/// Nao armazena respostas: toda execucao consulta novamente o servidor.
class AtualizacaoAgrupada {
  AtualizacaoAgrupada({this.intervaloMinimo = Duration.zero}) {
    if (intervaloMinimo < Duration.zero) {
      throw ArgumentError.value(intervaloMinimo, 'intervaloMinimo');
    }
  }

  final Duration intervaloMinimo;
  DateTime? _ultimoInicio;
  Timer? _intervalo;
  Completer<void>? _liberarIntervalo;
  Future<void>? _execucao;
  Future<void> Function()? _pendente;
  bool _descartada = false;

  bool get emAndamento => _execucao != null;

  Future<void> executar(Future<void> Function() atualizar) {
    if (_descartada) return Future.value();
    _pendente = atualizar;
    final atual = _execucao;
    if (atual != null) return atual;
    final conclusao = Completer<void>();
    _execucao = conclusao.future;
    unawaited(_processar(conclusao));
    return conclusao.future;
  }

  Future<void> _processar(Completer<void> conclusao) async {
    Object? falha;
    StackTrace? pilha;
    while (!_descartada && _pendente != null) {
      // So agenda a espera quando existe outra leitura para executar.
      final inicio = _ultimoInicio;
      if (inicio != null) {
        final decorrido = clock.now().difference(inicio);
        final restante = decorrido.isNegative
            ? intervaloMinimo
            : intervaloMinimo - decorrido;
        if (restante > Duration.zero) {
          final liberar = _liberarIntervalo = Completer<void>();
          _intervalo = Timer(restante, liberar.complete);
          await liberar.future;
          _intervalo = null;
          _liberarIntervalo = null;
          if (_descartada) break;
        }
      }
      // Durante a espera, novos eventos podem ter substituido a consulta.
      final atualizar = _pendente!;
      _pendente = null;
      if (intervaloMinimo > Duration.zero) _ultimoInicio = clock.now();
      try {
        await atualizar();
        falha = null;
        pilha = null;
      } catch (erro, stack) {
        falha = erro;
        pilha = stack;
      }
    }
    _execucao = null;
    if (falha != null) {
      conclusao.completeError(falha, pilha);
    } else {
      conclusao.complete();
    }
  }

  void dispose() {
    _descartada = true;
    _pendente = null;
    _intervalo?.cancel();
    final liberar = _liberarIntervalo;
    if (liberar != null && !liberar.isCompleted) liberar.complete();
  }
}
