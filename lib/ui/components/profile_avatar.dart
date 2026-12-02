import 'dart:typed_data';

import 'package:flutter/material.dart';

/// Round profile picture; falls back to the user's initial.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({super.key, required this.name, this.bytes, this.radius = 48});

  final String name;
  final Uint8List? bytes;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final trimmed = name.trim();
    final initial = trimmed.isEmpty ? '?' : trimmed.characters.first.toUpperCase();
    return CircleAvatar(
      radius: radius,
      backgroundColor: scheme.primaryContainer,
      foregroundColor: scheme.onPrimaryContainer,
      backgroundImage: bytes == null ? null : MemoryImage(bytes!),
      child: bytes == null ? Text(initial, style: TextStyle(fontSize: radius * 0.8)) : null,
    );
  }
}
