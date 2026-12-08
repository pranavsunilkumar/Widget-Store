import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../models/notebook.dart';
import 'covers.dart';
import 'notebook_style.dart';

/// A notebook cover: a built-in illustration, a photo from the phone, or a
/// plain color. Takes the raw values so the editor can show unsaved choices.
class NotebookCoverView extends StatefulWidget {
  const NotebookCoverView({
    super.key,
    required this.coverType,
    required this.coverRef,
    required this.color,
    this.child,
  });

  final CoverType coverType;
  final String? coverRef;

  /// The notebook's own color: the fallback when there is no cover.
  final int color;
  final Widget? child;

  @override
  State<NotebookCoverView> createState() => _NotebookCoverViewState();
}

class _NotebookCoverViewState extends State<NotebookCoverView> {
  Uint8List? _photo;
  String? _decodedFrom;

  /// Decodes a device photo once per value, not on every rebuild.
  Uint8List? _photoBytes() {
    if (widget.coverType != CoverType.device || widget.coverRef == null) return null;
    if (_decodedFrom != widget.coverRef) {
      _decodedFrom = widget.coverRef;
      try {
        _photo = base64Decode(widget.coverRef!);
      } on FormatException {
        _photo = null; // a corrupt synced value shows the fallback instead of crashing
      }
    }
    return _photo;
  }

  @override
  Widget build(BuildContext context) {
    Widget base;
    final art = widget.coverType == CoverType.library ? NotebookCovers.byId(widget.coverRef) : null;
    final photo = _photoBytes();
    if (art != null) {
      base = CustomPaint(painter: CoverPainter(art), child: const SizedBox.expand());
    } else if (photo != null) {
      base = Image.memory(photo, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, _, _) => _flat(widget.color));
    } else if (widget.coverType == CoverType.color) {
      base = _flat(int.tryParse(widget.coverRef ?? '') ?? widget.color);
    } else {
      base = _flat(widget.color);
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        base,
        if (widget.child != null) widget.child!,
      ],
    );
  }

  static Widget _flat(int color) {
    final c = Color(color);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [c, Color.lerp(c, Colors.black, .35)!],
        ),
      ),
    );
  }
}

/// How a notebook looks in lists and in the editor's live preview: the cover
/// on top, then a sample page in the notebook's theme and texture.
class NotebookPreviewCard extends StatelessWidget {
  const NotebookPreviewCard({
    super.key,
    required this.name,
    required this.color,
    required this.theme,
    required this.texture,
    required this.coverType,
    required this.coverRef,
    this.subtitle,
  });

  final String name;
  final int color;
  final NotebookTheme theme;
  final NotebookTexture texture;
  final CoverType coverType;
  final String? coverRef;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final palette = NotebookPalette.of(theme);
    final text = Theme.of(context).textTheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: DecoratedBox(
        decoration: BoxDecoration(color: palette.surface, border: Border.all(color: palette.ink.withValues(alpha: .6))),
        child: Column(
          children: [
            SizedBox(
              height: 110,
              width: double.infinity,
              child: NotebookCoverView(
                coverType: coverType,
                coverRef: coverRef,
                color: color,
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.center, colors: [Color(0x99000000), Color(0x00000000)]),
                  ),
                  child: Align(
                    alignment: Alignment.bottomLeft,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        name.trim().isEmpty ? 'Untitled notebook' : name.trim(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: palette.style(text.titleLarge, color: Colors.white).copyWith(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(
              height: 92,
              width: double.infinity,
              child: Stack(
                children: [
                  Positioned.fill(child: CustomPaint(painter: TexturePainter(texture, palette.ink))),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(color: Color(color).withValues(alpha: .18), borderRadius: BorderRadius.circular(8)),
                          child: Text('Sample clip', style: palette.style(text.labelSmall, color: Color(color))),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'A body at rest stays at rest unless a net force acts on it.',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: palette.style(text.bodyMedium),
                        ),
                        if (subtitle != null) ...[
                          const Spacer(),
                          Text(subtitle!, style: palette.style(text.labelSmall, color: palette.muted)),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
