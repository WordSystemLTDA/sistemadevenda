import 'package:app/src/essencial/utils/url_imagem.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

/// A lista e a personalização usam a mesma miniatura e a mesma chave de cache.
class FotoComponente extends StatelessWidget {
  const FotoComponente({
    super.key,
    required this.foto,
    required this.baseHostImagens,
  });

  final String foto;
  final String? baseHostImagens;

  static bool temFoto(String foto) {
    final caminho = foto.trim().replaceAll('\\', '/').toLowerCase();
    final arquivo = Uri.tryParse(caminho)?.path.split('/').last;
    return arquivo != null &&
        arquivo.isNotEmpty &&
        arquivo != 'null' &&
        arquivo != '0' &&
        !arquivo.replaceAll('_', '-').startsWith('sem-foto');
  }

  @override
  Widget build(BuildContext context) {
    final cores = Theme.of(context).colorScheme;
    final compacto = MediaQuery.sizeOf(context).width < 350 ||
        MediaQuery.textScalerOf(context).scale(14) > 18;
    final lado = compacto ? 60.0 : 76.0;
    final icone = Center(
      child: Icon(Icons.restaurant_outlined,
          size: lado * 0.44, color: cores.primary),
    );
    final url = !temFoto(foto)
        ? ''
        : baseHostImagens == null
            ? foto.trim()
            : UrlImagem.montarUrlImagem(foto: foto, baseHost: baseHostImagens!);
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: lado,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: ColoredBox(
            color: Color.alphaBlend(
              cores.primary.withValues(alpha: 0.09),
              cores.surface,
            ),
            child: url.isEmpty
                ? icone
                : CachedNetworkImage(
                    key: ValueKey(url),
                    imageUrl: url,
                    fit: BoxFit.cover,
                    filterQuality: FilterQuality.medium,
                    memCacheWidth:
                        (lado * MediaQuery.devicePixelRatioOf(context) * 1.5)
                            .ceil(),
                    fadeInDuration: const Duration(milliseconds: 140),
                    placeholder: (_, __) => icone,
                    errorWidget: (_, __, ___) => icone,
                  ),
          ),
        ),
      ),
    );
  }
}
