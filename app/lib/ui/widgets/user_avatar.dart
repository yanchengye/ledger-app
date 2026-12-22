import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

/// Decodes a base64 avatar string into an [ImageProvider], or returns null
/// when the value is empty or not valid base64.
ImageProvider<Object>? avatarImageProvider(String? base64) {
  if (base64 == null || base64.isEmpty) return null;
  try {
    final bytes = base64Decode(base64);
    if (bytes.isEmpty) return null;
    return MemoryImage(Uint8List.fromList(bytes));
  } catch (_) {
    return null;
  }
}

/// Draws a circular avatar: the base64 image when available, otherwise the
/// [fallback] widget (typically an initial letter or a person icon).
class AvatarImage extends StatelessWidget {
  const AvatarImage({
    super.key,
    required this.base64,
    this.size = 40,
    required this.fallback,
    this.backgroundColor = Colors.transparent,
  });

  final String? base64;
  final double size;
  final Widget fallback;
  final Color backgroundColor;

  @override
  Widget build(BuildContext context) {
    final provider = avatarImageProvider(base64);
    if (provider == null) return fallback;
    return ClipOval(
      child: Container(
        width: size,
        height: size,
        color: backgroundColor,
        child: Image(
          image: provider,
          width: size,
          height: size,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => fallback,
        ),
      ),
    );
  }
}
