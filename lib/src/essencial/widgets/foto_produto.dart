import 'package:app/src/essencial/utils/url_imagem.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

/// Mantém o espaço da miniatura mesmo durante a leitura do cache ou sem rede.
class FotoProduto extends StatefulWidget {
  const FotoProduto({
    super.key,
    required this.foto,
    this.lado,
    this.baseHostImagens,
    this.icone = Icons.restaurant_outlined,
  });

  final String foto;
  final double? lado;
  final String? baseHostImagens;
  final IconData icone;

  static bool temFoto(String? foto) {
    final caminho = foto?.trim().replaceAll('\\', '/').toLowerCase();
    if (caminho == null || caminho.isEmpty) return false;
    final arquivo = Uri.tryParse(caminho)?.path.split('/').last;
    return arquivo != null &&
        arquivo.isNotEmpty &&
        arquivo != 'null' &&
        arquivo != '0' &&
        !arquivo.replaceAll('_', '-').startsWith('sem-foto');
  }

  @override
  State<FotoProduto> createState() => _FotoProdutoState();
}

class _FotoProdutoState extends State<FotoProduto> {
  // Resolve o servidor só quando houver foto e reutiliza ao alterar a quantidade.
  late final _host = UrlImagem.obterBaseHostImagens();

  @override
  Widget build(BuildContext context) {
    final cores = Theme.of(context).colorScheme;
    final compacto = MediaQuery.sizeOf(context).width < 350 ||
        MediaQuery.textScalerOf(context).scale(14) > 18;
    final lado = widget.lado ?? (compacto ? 60.0 : 76.0);
    final corFundo =
        Color.alphaBlend(cores.primary.withValues(alpha: 0.09), cores.surface);
    final semFoto = Center(
      child: Icon(widget.icone,
          size: lado * 0.48,
          color: cores.onSurfaceVariant.withValues(alpha: 0.62)),
    );

    Widget imagem(String host) {
      final url = UrlImagem.montarUrlImagem(foto: widget.foto, baseHost: host);
      if (url.isEmpty) return semFoto;
      return CachedNetworkImage(
        key: ValueKey(url),
        imageUrl: url,
        fit: BoxFit.cover,
        alignment: Alignment.center,
        filterQuality: FilterQuality.medium,
        memCacheWidth:
            (lado * MediaQuery.devicePixelRatioOf(context) * 1.5).ceil(),
        fadeInDuration: const Duration(milliseconds: 140),
        placeholder: (_, __) => const SizedBox.expand(),
        errorWidget: (_, __, ___) => semFoto,
      );
    }

    final host = widget.baseHostImagens;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: lado,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(lado >= 96 ? 12 : 8),
          child: ColoredBox(
            color: corFundo,
            child: !FotoProduto.temFoto(widget.foto)
                ? semFoto
                : host != null
                    ? imagem(host)
                    : FutureBuilder<String>(
                        future: _host,
                        builder: (_, servidor) {
                          if (servidor.hasError) return semFoto;
                          if (!servidor.hasData) return const SizedBox.expand();
                          return imagem(servidor.requireData);
                        },
                      ),
          ),
        ),
      ),
    );
  }
}
