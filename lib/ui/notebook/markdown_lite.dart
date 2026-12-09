import 'package:flutter/material.dart';

/// A small Markdown renderer for notebook pages: headings, bullets, numbered
/// lines, **bold**, *italic*, and the `*— source · date*` line that marks where
/// a clip came from (drawn small and muted). No dependency, no HTML.
class MarkdownLite extends StatelessWidget {
  const MarkdownLite(this.markdown, {super.key, this.fontFamily, this.mutedColor});

  final String markdown;
  final String? fontFamily;
  final Color? mutedColor;

  static final _attribution = RegExp(r'^\*— .+\*$');
  static final _bullet = RegExp(r'^\s*[-*•]\s+');
  static final _numbered = RegExp(r'^\s*(\d+)[.)]\s+');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final muted = mutedColor ?? theme.colorScheme.onSurfaceVariant;
    TextStyle? base(TextStyle? s) => s?.copyWith(fontFamily: fontFamily, height: 1.45);

    final out = <Widget>[];
    for (final raw in markdown.split('\n')) {
      final line = raw.trimRight();
      final trimmed = line.trim();
      if (trimmed.isEmpty) {
        out.add(const SizedBox(height: 8));
      } else if (_attribution.hasMatch(trimmed)) {
        out.add(Padding(
          padding: const EdgeInsets.only(top: 2, bottom: 6),
          child: Text(
            trimmed.substring(1, trimmed.length - 1),
            style: base(text.labelSmall)?.copyWith(color: muted, fontStyle: FontStyle.italic),
          ),
        ));
      } else if (trimmed.startsWith('#')) {
        final level = RegExp(r'^#+').firstMatch(trimmed)!.group(0)!.length;
        final style = level <= 1 ? text.headlineSmall : (level == 2 ? text.titleLarge : text.titleMedium);
        out.add(Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 4),
          child: Text(
            trimmed.replaceFirst(RegExp(r'^#+\s*'), ''),
            style: base(style)?.copyWith(fontWeight: FontWeight.bold),
          ),
        ));
      } else if (_bullet.hasMatch(line)) {
        out.add(_listRow('•', line.replaceFirst(_bullet, ''), base(text.bodyLarge)));
      } else if (_numbered.hasMatch(line)) {
        final n = _numbered.firstMatch(line)!.group(1)!;
        out.add(_listRow('$n.', line.replaceFirst(_numbered, ''), base(text.bodyLarge)));
      } else {
        out.add(Padding(padding: const EdgeInsets.only(bottom: 2), child: _inline(trimmed, base(text.bodyLarge))));
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: out);
  }

  Widget _listRow(String marker, String content, TextStyle? style) => Padding(
        padding: const EdgeInsets.only(left: 6, bottom: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 22, child: Text(marker, style: style)),
            Expanded(child: _inline(content, style)),
          ],
        ),
      );

  /// **bold** and *italic* spans. Unbalanced markers are shown as typed.
  static Widget _inline(String s, TextStyle? style) {
    final spans = <InlineSpan>[];
    final re = RegExp(r'\*\*(.+?)\*\*|\*(.+?)\*');
    var last = 0;
    for (final m in re.allMatches(s)) {
      if (m.start > last) spans.add(TextSpan(text: s.substring(last, m.start)));
      if (m.group(1) != null) {
        spans.add(TextSpan(text: m.group(1), style: const TextStyle(fontWeight: FontWeight.bold)));
      } else {
        spans.add(TextSpan(text: m.group(2), style: const TextStyle(fontStyle: FontStyle.italic)));
      }
      last = m.end;
    }
    if (last < s.length) spans.add(TextSpan(text: s.substring(last)));
    return Text.rich(TextSpan(children: spans, style: style));
  }

  /// The page as plain text: no Markdown symbols, attribution lines kept.
  static String toPlainText(String md) {
    return md
        .split('\n')
        .map((l) {
          var t = l.trimRight();
          if (_attribution.hasMatch(t.trim())) return '(${t.trim().substring(3, t.trim().length - 1)})';
          t = t.replaceFirst(RegExp(r'^\s*#+\s*'), '');
          t = t.replaceFirst(_bullet, '- ');
          return t.replaceAll('**', '').replaceAllMapped(RegExp(r'\*(.+?)\*'), (m) => m.group(1)!);
        })
        .join('\n')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
  }
}
