const horaInicioDiaOperacional = 5;

DateTime inicioDiaOperacional(DateTime instante) {
  final local = instante.toLocal();
  final dia = local.day - (local.hour < horaInicioDiaOperacional ? 1 : 0);
  return DateTime(local.year, local.month, dia, horaInicioDiaOperacional);
}

DateTime deslocarDiaOperacional(DateTime dia, int dias) =>
    DateTime(dia.year, dia.month, dia.day + dias, horaInicioDiaOperacional);
