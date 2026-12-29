import 'package:flutter/material.dart';

class CampoBairroEntrega extends StatelessWidget {
  const CampoBairroEntrega({
    super.key,
    required this.bairros,
    required this.id,
    required this.aoSelecionar,
    required this.habilitado,
  });

  final Map<String, String> bairros;
  final String? id;
  final ValueChanged<String?> aoSelecionar;
  final bool habilitado;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<String>(
      initialValue: bairros.containsKey(id) ? id : null,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Bairro *',
        prefixIcon: Icon(Icons.location_city_outlined),
        border: OutlineInputBorder(),
      ),
      hint: Text(
          bairros.isEmpty ? 'Nenhum bairro cadastrado' : 'Selecione o bairro',
          overflow: TextOverflow.ellipsis),
      items: [
        for (final bairro in bairros.entries)
          DropdownMenuItem(
              value: bairro.key,
              child: Text(bairro.value, overflow: TextOverflow.ellipsis)),
      ],
      onChanged: habilitado ? aoSelecionar : null,
      validator: (valor) => bairros.containsKey(valor)
          ? null
          : 'Selecione um bairro cadastrado pela empresa.',
    );
  }
}
