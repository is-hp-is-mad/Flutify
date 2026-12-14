import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../theme/md3e_typography.dart';

/// Markdown rendering of release notes (the GitHub Release body).
///
/// Implements only the subset release notes actually use, with no
/// third-party Markdown dependency:
/// - Blocks: `#`~`######` headings, `-` / `*` / `+` lists (nested by
///   indent), `>` quotes, blank lines between paragraphs;
/// - Inline: `**bold**`, `` `code` ``, `[text](link)`, bare http(s) links.
/// Other syntax is shown as is. As on GitHub, line breaks inside a paragraph
/// are kept. Links only open http(s).
class ReleaseNotesView extends StatefulWidget {
  const ReleaseNotesView(this.markdown, {super.key});

  final String markdown;

  @override
  State<ReleaseNotesView> createState() => _ReleaseNotesViewState();
}

class _ReleaseNotesViewState extends State<ReleaseNotesView> {
  final List<TapGestureRecognizer> _recognizers = [];

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  void _disposeRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  @override
  Widget build(BuildContext context) {
    _disposeRecognizers();
    final blocks = parseReleaseNotes(widget.markdown);
    final children = <Widget>[];
    for (var i = 0; i < blocks.length; i++) {
      final block = blocks[i];
      if (i > 0) {
        children.add(SizedBox(height: _gapBefore(block, blocks[i - 1])));
      }
      children.add(_buildBlock(context, block));
    }
    return SelectionArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }

  double _gapBefore(ReleaseNotesBlock block, ReleaseNotesBlock previous) {
    if (block.kind == ReleaseNotesBlockKind.heading) return 16;
    if (block.kind == ReleaseNotesBlockKind.bullet &&
        previous.kind == ReleaseNotesBlockKind.bullet) {
      return 4;
    }
    return previous.kind == ReleaseNotesBlockKind.heading ? 6 : 10;
  }

  Widget _buildBlock(BuildContext context, ReleaseNotesBlock block) {
    final theme = Theme.of(context);
    final base = DefaultTextStyle.of(context).style;
    switch (block.kind) {
      case ReleaseNotesBlockKind.heading:
        final style =
            (block.level <= 2
                    ? theme.textTheme.titleMedium
                    : theme.textTheme.titleSmall)
                ?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurface,
                );
        return Text.rich(_inline(context, block.text, style ?? base));
      case ReleaseNotesBlockKind.bullet:
        return Padding(
          padding: EdgeInsets.only(left: 16.0 * block.level),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 16,
                child: Text(block.level == 0 ? '•' : '◦', style: base),
              ),
              Expanded(child: Text.rich(_inline(context, block.text, base))),
            ],
          ),
        );
      case ReleaseNotesBlockKind.quote:
        return Container(
          padding: const EdgeInsets.only(left: 12),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(
                color: theme.colorScheme.outlineVariant,
                width: 3,
              ),
            ),
          ),
          child: Text.rich(_inline(context, block.text, base)),
        );
      case ReleaseNotesBlockKind.paragraph:
        return Text.rich(_inline(context, block.text, base));
    }
  }

  static final RegExp _inlinePattern = RegExp(
    r'\*\*(.+?)\*\*'
    r'|`([^`]+)`'
    r'|\[([^\]]+)\]\((https?://[^\s)]+)\)'
    r'|(https?://[^\s<>()]+[^\s<>().,;:!?，。；：！？）])',
  );

  TextSpan _inline(BuildContext context, String text, TextStyle style) {
    final scheme = Theme.of(context).colorScheme;
    final spans = <InlineSpan>[];
    var last = 0;
    for (final m in _inlinePattern.allMatches(text)) {
      if (m.start > last) {
        spans.add(TextSpan(text: text.substring(last, m.start)));
      }
      if (m[1] != null) {
        spans.add(
          TextSpan(
            text: m[1],
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        );
      } else if (m[2] != null) {
        spans.add(
          TextSpan(
            text: m[2],
            style: TextStyle(
              // Same monospace font as embed_code_panel; Chinese text still
              // falls back to the app font family MiSans
              fontFamily: 'Consolas',
              fontFamilyFallback: const [
                'Menlo',
                'Roboto Mono',
                'monospace',
                MD3ETypography.fontFamily,
              ],
              backgroundColor: scheme.surfaceContainerHighest,
            ),
          ),
        );
      } else {
        final label = m[3] ?? m[5]!;
        final url = m[4] ?? m[5]!;
        final recognizer = TapGestureRecognizer()..onTap = () => _open(url);
        _recognizers.add(recognizer);
        spans.add(
          TextSpan(
            text: label,
            style: TextStyle(
              color: scheme.primary,
              decoration: TextDecoration.underline,
              decorationColor: scheme.primary,
            ),
            recognizer: recognizer,
            mouseCursor: SystemMouseCursors.click,
          ),
        );
      }
      last = m.end;
    }
    if (last < text.length) spans.add(TextSpan(text: text.substring(last)));
    return TextSpan(style: style, children: spans);
  }

  static Future<void> _open(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }
}

enum ReleaseNotesBlockKind { heading, bullet, quote, paragraph }

/// One parsed block. [level]: 1-6 for headings, the indent level (from 0)
/// for lists, 0 otherwise.
class ReleaseNotesBlock {
  const ReleaseNotesBlock(this.kind, this.text, {this.level = 0});

  final ReleaseNotesBlockKind kind;
  final String text;
  final int level;

  @override
  bool operator ==(Object other) =>
      other is ReleaseNotesBlock &&
      other.kind == kind &&
      other.text == text &&
      other.level == level;

  @override
  int get hashCode => Object.hash(kind, text, level);

  @override
  String toString() => '$kind($level, $text)';
}

/// Splits release notes into blocks; inline syntax is handled at render time.
@visibleForTesting
List<ReleaseNotesBlock> parseReleaseNotes(String markdown) {
  final blocks = <ReleaseNotesBlock>[];
  final paragraph = <String>[];
  final quote = <String>[];

  void flush() {
    if (paragraph.isNotEmpty) {
      blocks.add(
        ReleaseNotesBlock(
          ReleaseNotesBlockKind.paragraph,
          paragraph.join('\n'),
        ),
      );
      paragraph.clear();
    }
    if (quote.isNotEmpty) {
      blocks.add(
        ReleaseNotesBlock(ReleaseNotesBlockKind.quote, quote.join('\n')),
      );
      quote.clear();
    }
  }

  final heading = RegExp(r'^(#{1,6})\s+(.*?)\s*#*\s*$');
  final bullet = RegExp(r'^(\s*)[-*+]\s+(.*)$');
  for (final raw in markdown.replaceAll('\r\n', '\n').split('\n')) {
    final line = raw.trimRight();
    if (line.trim().isEmpty) {
      flush();
      continue;
    }
    final h = heading.firstMatch(line);
    if (h != null) {
      flush();
      blocks.add(
        ReleaseNotesBlock(
          ReleaseNotesBlockKind.heading,
          h[2]!,
          level: h[1]!.length,
        ),
      );
      continue;
    }
    final b = bullet.firstMatch(line);
    if (b != null) {
      flush();
      final indent = b[1]!.replaceAll('\t', '    ').length;
      blocks.add(
        ReleaseNotesBlock(
          ReleaseNotesBlockKind.bullet,
          b[2]!,
          level: (indent / 2).floor().clamp(0, 3),
        ),
      );
      continue;
    }
    final trimmed = line.trimLeft();
    if (trimmed.startsWith('>')) {
      if (paragraph.isNotEmpty) flush();
      quote.add(trimmed.substring(1).trimLeft());
      continue;
    }
    if (quote.isNotEmpty) flush();
    // Continuation lines of a list item (indented plain lines) merge into the
    // previous item
    if (paragraph.isEmpty &&
        raw.startsWith(' ') &&
        blocks.isNotEmpty &&
        blocks.last.kind == ReleaseNotesBlockKind.bullet) {
      final prev = blocks.removeLast();
      blocks.add(
        ReleaseNotesBlock(
          prev.kind,
          '${prev.text}\n$trimmed',
          level: prev.level,
        ),
      );
      continue;
    }
    paragraph.add(trimmed);
  }
  flush();
  return blocks;
}
