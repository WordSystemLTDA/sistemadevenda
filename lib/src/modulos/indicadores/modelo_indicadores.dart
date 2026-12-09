import 'package:app/src/essencial/provedores/usuario/usuario_modelo.dart';
import 'package:app/src/essencial/utils/dia_operacional.dart';

bool podeVerIndicadoresDaEmpresa(UsuarioModelo? usuario) =>
    ['0', '1'].contains(usuario?.nivel?.trim());

const int horaInicioDiaOperacionalIndicadores = horaInicioDiaOperacional;

DateTime dataOperacionalIndicadores(DateTime agora) {
  final data = DateTime(agora.year, agora.month, agora.day);
  return agora.hour < horaInicioDiaOperacionalIndicadores
      ? data.subtract(const Duration(days: 1))
      : data;
}

// Dias civis nao devem perder uma coluna em periodos historicos com horario de verao.
int diasEntreDatas(DateTime inicio, DateTime fim) =>
    DateTime.utc(fim.year, fim.month, fim.day)
        .difference(DateTime.utc(inicio.year, inicio.month, inicio.day))
        .inDays;

/// Sem uma base positiva, a variação não é comparável.
double? variacaoPercentualIndicadores(num atual, num anterior) {
  if (!atual.isFinite || !anterior.isFinite || anterior <= 0) return null;
  return (atual - anterior) / anterior * 100;
}

String _normalizarStatus(String status) => status
    .trim()
    .toLowerCase()
    .replaceAll('í', 'i')
    .replaceAll('ú', 'u')
    .replaceAll('ã', 'a');

class MetasIndicadores {
  const MetasIndicadores({
    this.consumoDiarioCentavos = 0,
    this.atendimentosDiarios = 0,
    this.ticketMedioCentavos = 0,
  });

  factory MetasIndicadores.fromMap(Map<String, dynamic> map) {
    int valor(String campo) {
      final item = map[campo] ?? 0;
      if (item is! int || item < 0) {
        throw const FormatException('Metas inválidas.');
      }
      return item;
    }

    return MetasIndicadores(
      consumoDiarioCentavos: valor('consumo_diario_centavos'),
      atendimentosDiarios: valor('atendimentos_diarios'),
      ticketMedioCentavos: valor('ticket_medio_centavos'),
    );
  }

  final int consumoDiarioCentavos;
  final int atendimentosDiarios;
  final int ticketMedioCentavos;

  bool get configuradas =>
      consumoDiarioCentavos > 0 ||
      atendimentosDiarios > 0 ||
      ticketMedioCentavos > 0;

  Map<String, int> toMap() => {
        'consumo_diario_centavos': consumoDiarioCentavos,
        'atendimentos_diarios': atendimentosDiarios,
        'ticket_medio_centavos': ticketMedioCentavos,
      };
}

class ProdutoIndicadores {
  const ProdutoIndicadores._(
      this.id, this.nome, this.canal, this.quantidade, this.consumoCentavos);

  ProdutoIndicadores.fromMap(Map<String, dynamic> map)
      : id = map['id'].toString(),
        nome = map['nome'] as String,
        canal = map['canal'] as String,
        quantidade = (map['quantidade'] as num).toDouble(),
        consumoCentavos = map['consumo_centavos'] as int {
    if (!quantidade.isFinite || quantidade < 0) {
      throw const FormatException('Quantidade de produto inválida.');
    }
  }

  final String id;
  final String nome;
  final String canal;
  final double quantidade;
  final int consumoCentavos;
}

enum CanalIndicadores {
  todos('Todos', ''),
  mesa('Mesas', 'Mesa'),
  comanda('Comandas', 'Comanda'),
  balcao('Balcão', 'Balcao');

  const CanalIndicadores(this.rotulo, this.codigo);
  final String rotulo;
  final String codigo;
}

class GrupoIndicadores {
  GrupoIndicadores.fromMap(Map<String, dynamic> map)
      : dia = DateTime.parse(map['dia'] as String),
        hora = map['hora'] as int?,
        minuto = _minutoValido(map['minuto']),
        canal = map['canal'] as String,
        status = map['status'] as String,
        quantidade = map['quantidade'] as int,
        consumoCentavos = map['consumo_centavos'] as int {
    if (quantidade < 0 || (hora != null && (hora! < 0 || hora! > 23))) {
      throw const FormatException('Indicadores inválidos.');
    }
  }
  final DateTime dia;
  final int? hora;
  final int? minuto;
  final String canal;
  final String status;
  final int quantidade;
  final int consumoCentavos;
  bool get cancelado =>
      const {'cancelada', 'cancelado'}.contains(_normalizarStatus(status));
  bool get finalizado => const {
        'finalizada',
        'finalizado',
        'concluida',
        'concluido',
        'fechada',
        'fechado',
        'encerrada',
        'encerrado',
      }.contains(_normalizarStatus(status));
}

int? _minutoValido(Object? valor) =>
    valor is int && valor >= 0 && valor < 60 ? valor : null;

class ModeloIndicadores {
  ModeloIndicadores.fromMap(Map<String, dynamic> map, {this.offline = false})
      : inicio = DateTime.parse(map['inicio'] as String),
        fim = DateTime.parse(map['fim'] as String),
        atualizadoEm = DateTime.parse(map['atualizado_em'] as String),
        escopo = map['escopo'] as String? ?? 'empresa',
        criterioPessoal = map['criterio_pessoal'] as String? ??
            'Atendimentos registrados pelo seu usuário.',
        suporteMetas = map['suporte_metas'] == true,
        metas = map['metas'] is Map
            ? MetasIndicadores.fromMap(Map<String, dynamic>.from(map['metas']))
            : null,
        comparacao = map['comparacao'] is Map
            ? ModeloIndicadores.fromMap({
                'versao': 1,
                'atualizado_em': map['atualizado_em'],
                'escopo': map['escopo'] ?? 'empresa',
                ...Map<String, dynamic>.from(map['comparacao']),
              }, offline: offline)
            : null,
        produtos = (map['produtos'] as List? ?? const [])
            .map((item) =>
                ProdutoIndicadores.fromMap(Map<String, dynamic>.from(item)))
            .toList(growable: false),
        grupos = (map['grupos'] as List)
            .map((item) =>
                GrupoIndicadores.fromMap(Map<String, dynamic>.from(item)))
            .toList(growable: false) {
    if (map['versao'] != 1 ||
        !const {'empresa', 'pessoal'}.contains(escopo) ||
        fim.isBefore(inicio) ||
        diasEntreDatas(inicio, fim) >= 90) {
      throw const FormatException('Versão ou período inválido.');
    }
  }
  final DateTime inicio;
  final DateTime fim;
  final DateTime atualizadoEm;
  final bool offline;
  final String escopo;
  final String criterioPessoal;
  final bool suporteMetas;
  final MetasIndicadores? metas;
  final ModeloIndicadores? comparacao;
  final List<ProdutoIndicadores> produtos;
  final List<GrupoIndicadores> grupos;

  bool get pessoal => escopo == 'pessoal';
  int get diasNoPeriodo => diasEntreDatas(inicio, fim) + 1;

  ResumoIndicadores? resumirComparacao(CanalIndicadores canal) =>
      comparacao?.resumir(canal);

  List<ProdutoIndicadores> produtosDoCanal(CanalIndicadores canal) => produtos
      .where((p) => canal == CanalIndicadores.todos || p.canal == canal.codigo)
      .toList(growable: false);

  List<ProdutoIndicadores> rankingProdutos(CanalIndicadores canal,
      {bool porQuantidade = false}) {
    final itens = <String, ProdutoIndicadores>{};
    for (final produto in produtosDoCanal(canal)) {
      final chave = const {'0', 'null', ''}.contains(produto.id)
          ? 'nome:${produto.nome.trim().toLowerCase()}'
          : produto.id;
      final acumulado = itens[chave];
      itens[chave] = ProdutoIndicadores._(
        produto.id,
        produto.nome,
        canal.codigo,
        produto.quantidade + (acumulado?.quantidade ?? 0),
        produto.consumoCentavos + (acumulado?.consumoCentavos ?? 0),
      );
    }
    return itens.values.toList()
      ..sort((a, b) {
        final valor = b.consumoCentavos.compareTo(a.consumoCentavos);
        final quantidade = b.quantidade.compareTo(a.quantidade);
        final principal = porQuantidade ? quantidade : valor;
        if (principal != 0) return principal;
        final secundario = porQuantidade ? valor : quantidade;
        if (secundario != 0) return secundario;
        return a.nome.toLowerCase().compareTo(b.nome.toLowerCase());
      });
  }

  ResumoIndicadores resumir(CanalIndicadores canal) => ResumoIndicadores(
      this,
      grupos
          .where(
              (g) => canal == CanalIndicadores.todos || g.canal == canal.codigo)
          .toList());
}

class PontoIndicadores {
  const PontoIndicadores(this.posicao, this.quantidade,
      {this.consumoCentavos = 0});
  final int posicao;
  final int quantidade;
  final int consumoCentavos;
}

class MovimentoIndicadores {
  const MovimentoIndicadores(this.intervaloMinutos, this.faixas);

  final int intervaloMinutos;
  final List<PontoIndicadores> faixas;

  List<PontoIndicadores> get picos {
    final maior = faixas.fold<int>(0,
        (maximo, faixa) => faixa.quantidade > maximo ? faixa.quantidade : maximo);
    return maior == 0
        ? const []
        : faixas.where((faixa) => faixa.quantidade == maior).toList();
  }

  int get totalComHora =>
      faixas.fold(0, (total, faixa) => total + faixa.quantidade);

  int posicaoDoHorario(DateTime horario) =>
      (horario.hour * 60 + horario.minute) ~/ intervaloMinutos;

  String inicioDaFaixa(PontoIndicadores faixa) =>
      _formatarHora(faixa.posicao * intervaloMinutos);

  String rotuloDaFaixa(PontoIndicadores faixa) =>
      '${inicioDaFaixa(faixa)}–${_formatarHora((faixa.posicao + 1) * intervaloMinutos)}';

  String _formatarHora(int minutos) =>
      '${(minutos ~/ 60 % 24).toString().padLeft(2, '0')}:${(minutos % 60).toString().padLeft(2, '0')}';
}

class ResumoIndicadores {
  ResumoIndicadores(this.modelo, this.grupos);
  final ModeloIndicadores modelo;
  final List<GrupoIndicadores> grupos;
  Iterable<GrupoIndicadores> get validos => grupos.where((g) => !g.cancelado);
  int get quantidade => validos.fold(0, (soma, g) => soma + g.quantidade);
  int get consumoCentavos =>
      validos.fold(0, (soma, g) => soma + g.consumoCentavos);
  int get ticketMedioCentavos =>
      quantidade > 0 ? (consumoCentavos / quantidade).round() : 0;
  int get diasNoPeriodo => modelo.diasNoPeriodo;
  int get cancelados => grupos
      .where((g) => g.cancelado)
      .fold(0, (soma, g) => soma + g.quantidade);
  int get totalAtendimentos => quantidade + cancelados;
  double get taxaCancelamento =>
      totalAtendimentos > 0 ? cancelados / totalAtendimentos * 100 : 0;
  int get finalizados => validos
      .where((g) => g.finalizado)
      .fold(0, (soma, g) => soma + g.quantidade);
  int get emAndamento => validos
      .where((g) => g.canal != 'Balcao' && g.status == 'Andamento')
      .fold(0, (soma, g) => soma + g.quantidade);
  int get emFechamento => validos
      .where((g) => g.canal != 'Balcao' && g.status == 'Fechamento')
      .fold(0, (soma, g) => soma + g.quantidade);
  List<PontoIndicadores> _agrupar(
      int tamanho, int? Function(GrupoIndicadores) posicao) {
    final quantidades = List<int>.filled(tamanho, 0);
    final consumos = List<int>.filled(tamanho, 0);
    for (final grupo in validos) {
      final indice = posicao(grupo);
      if (indice == null || indice < 0 || indice >= tamanho) continue;
      quantidades[indice] += grupo.quantidade;
      consumos[indice] += grupo.consumoCentavos;
    }
    return List.generate(
        tamanho,
        (indice) => PontoIndicadores(indice, quantidades[indice],
            consumoCentavos: consumos[indice]));
  }

  List<PontoIndicadores> get porHora => _agrupar(24, (g) => g.hora);
  List<PontoIndicadores> get porHoraOperacional {
    final horas = porHora;
    return [
      ...horas.skip(horaInicioDiaOperacionalIndicadores),
      ...horas.take(horaInicioDiaOperacionalIndicadores),
    ];
  }

  MovimentoIndicadores get movimento {
    final comHorario = validos.where((g) => g.hora != null && g.quantidade > 0);
    if (comHorario.isEmpty || comHorario.any((g) => g.minuto == null)) {
      return MovimentoIndicadores(60, porHoraOperacional);
    }
    const intervalo = 15;
    final faixas = _agrupar(
        24 * 60 ~/ intervalo,
        (g) => g.hora == null || g.minuto == null
            ? null
            : (g.hora! * 60 + g.minuto!) ~/ intervalo);
    const inicio = horaInicioDiaOperacionalIndicadores * 60 ~/ intervalo;
    return MovimentoIndicadores(
        intervalo, [...faixas.skip(inicio), ...faixas.take(inicio)]);
  }

  List<PontoIndicadores> get porDia =>
      _agrupar(diasNoPeriodo, (g) => diasEntreDatas(modelo.inicio, g.dia));
  PontoIndicadores? get pico {
    PontoIndicadores? maior;
    for (final ponto in porHora) {
      if (ponto.quantidade > (maior?.quantidade ?? 0)) maior = ponto;
    }
    return maior;
  }
}
