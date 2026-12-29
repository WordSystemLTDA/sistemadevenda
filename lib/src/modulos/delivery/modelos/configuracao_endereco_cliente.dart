class ConfiguracaoEnderecoCliente {
  final Map<String, String>? bairrosEntrega;
  final String cep;
  final String cidade;
  final String uf;
  final bool bloquearCidade;

  const ConfiguracaoEnderecoCliente({
    this.bairrosEntrega,
    this.cep = '',
    this.cidade = '',
    this.uf = '',
    this.bloquearCidade = false,
  });

  factory ConfiguracaoEnderecoCliente.fromResposta(dynamic resposta) {
    final dados = switch (resposta) {
      Map valor => Map<String, dynamic>.from(valor),
      List valor when valor.isNotEmpty && valor.first is Map =>
        Map<String, dynamic>.from(valor.first as Map),
      _ => <String, dynamic>{},
    };
    final bairros = dados['bairrosEntrega'];
    return ConfiguracaoEnderecoCliente(
      bairrosEntrega: bairros is List
          ? {
              for (final bairro in bairros.whereType<Map>())
                if (bairro['id'] != null && bairro['nome'] != null)
                  bairro['id'].toString(): bairro['nome'].toString(),
            }
          : null,
      cep: _texto(dados, ['padrao_cep', 'padraoCep']),
      cidade: _texto(dados, ['padrao_nome_cidade', 'padraoNomeCidade']),
      uf: _texto(dados, ['padrao_estado', 'padraoEstado']).toUpperCase(),
      bloquearCidade: _ativo(
          _texto(dados, ['bloquear_edicao_cidade', 'bloquearEdicaoCidade'])),
    );
  }

  static String _texto(Map<String, dynamic> dados, List<String> chaves) {
    for (final chave in chaves) {
      final valor = dados[chave]?.toString().trim() ?? '';
      if (valor.isNotEmpty) return valor;
    }
    return '';
  }

  static bool _ativo(Object? valor) {
    final texto = valor?.toString().trim().toLowerCase() ?? '';
    return texto == 'sim' || texto == 's' || texto == '1' || texto == 'true';
  }
}
