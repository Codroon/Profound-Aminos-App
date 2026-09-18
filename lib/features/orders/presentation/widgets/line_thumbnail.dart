import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../../../core/theme/app_tokens.dart';
import '../../domain/order_detail.dart';

/// A product image, or its initial when the store sent none.
class LineThumbnail extends StatelessWidget {
  const LineThumbnail({super.key, required this.line, this.size = 44});

  final OrderLine line;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fallback = Container(
      alignment: Alignment.center,
      color: t.primary.withValues(alpha: dark ? 0.18 : 0.10),
      child: Text(
        line.name.isEmpty ? '?' : line.name[0].toUpperCase(),
        style: TextStyle(
          fontSize: size * 0.4,
          fontWeight: FontWeight.w800,
          color: t.primary,
        ),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.25),
      child: SizedBox(
        width: size,
        height: size,
        child:
            line.imageUrl == null
                ? fallback
                : CachedNetworkImage(
                  imageUrl: line.imageUrl!,
                  fit: BoxFit.cover,
                  placeholder: (_, __) => fallback,
                  errorWidget: (_, __, ___) => fallback,
                ),
      ),
    );
  }
}
