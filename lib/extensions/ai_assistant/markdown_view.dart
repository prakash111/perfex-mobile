import 'package:flutter/material.dart';

/// Lightweight selectable Markdown renderer supporting headings, bold, italic,
/// inline code, fenced code blocks, bullet lists, numbered lists, checklists,
/// blockquotes, and tables using the host app's typography and colors.
class AiMarkdownView extends StatelessWidget {
  const AiMarkdownView({required this.markdown, this.textColor, super.key});

  final String markdown;
  final Color? textColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final baseStyle = (theme.textTheme.bodyMedium ?? const TextStyle())
        .copyWith(color: textColor ?? colors.onSurface, height: 1.45);
    final blocks = _parseBlocks(markdown);

    return SelectionArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          for (final block in blocks)
            _buildBlock(context, block, baseStyle, colors),
        ],
      ),
    );
  }

  Widget _buildBlock(
    BuildContext context,
    _MdBlock block,
    TextStyle baseStyle,
    ColorScheme colors,
  ) {
    return switch (block) {
      _HeadingBlock(:final level, :final text) => Text.rich(
        _inlineSpan(
          text,
          baseStyle.copyWith(
            fontSize: switch (level) {
              1 => 19,
              2 => 17,
              3 => 15.5,
              _ => 14.5,
            },
            fontWeight: FontWeight.w800,
          ),
          colors,
        ),
      ),
      _CodeBlock(:final code) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: colors.surfaceContainerHighest.withValues(alpha: .55),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colors.outlineVariant),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Text(
            code,
            style: baseStyle.copyWith(fontFamily: 'monospace', fontSize: 12.5),
          ),
        ),
      ),
      _QuoteBlock(:final lines) => Container(
        padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: colors.primary, width: 3)),
        ),
        child: Text.rich(
          _inlineSpan(
            lines.join('\n'),
            baseStyle.copyWith(color: colors.onSurfaceVariant),
            colors,
          ),
        ),
      ),
      _ListBlock(:final items) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          for (final item in items)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                if (item.checked != null)
                  Icon(
                    item.checked!
                        ? Icons.check_box_outlined
                        : Icons.check_box_outline_blank,
                    size: 18,
                    color: item.checked!
                        ? colors.primary
                        : colors.onSurfaceVariant,
                  )
                else
                  Text(
                    item.prefix,
                    style: baseStyle.copyWith(
                      fontWeight: FontWeight.w700,
                      color: colors.primary,
                    ),
                  ),
                Expanded(
                  child: Text.rich(_inlineSpan(item.text, baseStyle, colors)),
                ),
              ],
            ),
        ],
      ),
      _TableBlock(:final headers, :final rows) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Container(
          decoration: BoxDecoration(
            border: Border.all(color: colors.outlineVariant),
            borderRadius: BorderRadius.circular(10),
          ),
          child: DataTable(
            headingRowHeight: 36,
            dataRowMinHeight: 34,
            dataRowMaxHeight: 56,
            horizontalMargin: 10,
            columnSpacing: 14,
            columns: [
              for (final h in headers)
                DataColumn(
                  label: Text(
                    h,
                    style: baseStyle.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
            ],
            rows: [
              for (final row in rows)
                DataRow(
                  cells: [
                    for (var i = 0; i < headers.length; i++)
                      DataCell(
                        Text.rich(
                          _inlineSpan(
                            i < row.length ? row[i] : '',
                            baseStyle,
                            colors,
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
      _ParagraphBlock(:final text) => Text.rich(
        _inlineSpan(text, baseStyle, colors),
      ),
    };
  }

  TextSpan _inlineSpan(String text, TextStyle style, ColorScheme colors) {
    final pattern = RegExp(r'(`[^`]+`|\*\*[^*]+\*\*|__[^_]+__|\*[^*]+\*)');
    final spans = <InlineSpan>[];
    var last = 0;
    for (final match in pattern.allMatches(text)) {
      if (match.start > last) {
        spans.add(TextSpan(text: text.substring(last, match.start)));
      }
      final part = match.group(0)!;
      if ((part.startsWith('**') && part.endsWith('**')) ||
          (part.startsWith('__') && part.endsWith('__'))) {
        spans.add(
          TextSpan(
            text: part.substring(2, part.length - 2),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        );
      } else if (part.startsWith('`') && part.endsWith('`')) {
        spans.add(
          TextSpan(
            text: part.substring(1, part.length - 1),
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: (style.fontSize ?? 14) - 1,
              backgroundColor: colors.surfaceContainerHighest,
            ),
          ),
        );
      } else {
        spans.add(
          TextSpan(
            text: part.substring(1, part.length - 1),
            style: const TextStyle(fontStyle: FontStyle.italic),
          ),
        );
      }
      last = match.end;
    }
    if (last < text.length) {
      spans.add(TextSpan(text: text.substring(last)));
    }
    return TextSpan(style: style, children: spans);
  }

  List<_MdBlock> _parseBlocks(String input) {
    final lines = input.replaceAll('\r\n', '\n').split('\n');
    final blocks = <_MdBlock>[];
    var i = 0;

    while (i < lines.length) {
      final line = lines[i];
      final trimmed = line.trim();
      if (trimmed.isEmpty) {
        i++;
        continue;
      }

      if (trimmed.startsWith('```')) {
        final code = <String>[];
        i++;
        while (i < lines.length && !lines[i].trim().startsWith('```')) {
          code.add(lines[i]);
          i++;
        }
        if (i < lines.length) i++;
        blocks.add(_CodeBlock(code.join('\n')));
        continue;
      }

      final heading = RegExp(r'^(#{1,6})\s+(.+)$').firstMatch(trimmed);
      if (heading != null) {
        blocks.add(_HeadingBlock(heading.group(1)!.length, heading.group(2)!));
        i++;
        continue;
      }

      // Markdown Table
      if (trimmed.startsWith('|') &&
          i + 1 < lines.length &&
          RegExp(r'^\|?\s*:?-{2,}:?\s*(\||$)').hasMatch(lines[i + 1].trim())) {
        final headers = _splitRow(trimmed);
        i += 2;
        final rows = <List<String>>[];
        while (i < lines.length && lines[i].trim().startsWith('|')) {
          rows.add(_splitRow(lines[i].trim()));
          i++;
        }
        blocks.add(_TableBlock(headers, rows));
        continue;
      }

      if (trimmed.startsWith('>')) {
        final quotes = <String>[];
        while (i < lines.length && lines[i].trim().startsWith('>')) {
          quotes.add(lines[i].trim().replaceFirst(RegExp(r'^>\s?'), ''));
          i++;
        }
        blocks.add(_QuoteBlock(quotes));
        continue;
      }

      final taskRe = RegExp(r'^[-*]\s+\[( |x|X)\]\s+(.+)$');
      final bulletRe = RegExp(r'^[-*+]\s+(.+)$');
      final orderedRe = RegExp(r'^(\d+)\.\s+(.+)$');
      if (taskRe.hasMatch(trimmed) ||
          bulletRe.hasMatch(trimmed) ||
          orderedRe.hasMatch(trimmed)) {
        final items = <_ListItem>[];
        while (i < lines.length) {
          final current = lines[i].trim();
          final tm = taskRe.firstMatch(current);
          if (tm != null) {
            items.add(
              _ListItem(
                prefix: '',
                text: tm.group(2)!,
                checked: tm.group(1)!.toLowerCase() == 'x',
              ),
            );
            i++;
            continue;
          }
          final om = orderedRe.firstMatch(current);
          if (om != null) {
            items.add(_ListItem(prefix: '${om.group(1)}.', text: om.group(2)!));
            i++;
            continue;
          }
          final bm = bulletRe.firstMatch(current);
          if (bm != null) {
            items.add(_ListItem(prefix: '•', text: bm.group(1)!));
            i++;
            continue;
          }
          break;
        }
        blocks.add(_ListBlock(items));
        continue;
      }

      final para = <String>[trimmed];
      i++;
      while (i < lines.length) {
        final next = lines[i].trim();
        if (next.isEmpty ||
            next.startsWith('```') ||
            next.startsWith('#') ||
            next.startsWith('>') ||
            next.startsWith('|') ||
            bulletRe.hasMatch(next) ||
            orderedRe.hasMatch(next)) {
          break;
        }
        para.add(next);
        i++;
      }
      blocks.add(_ParagraphBlock(para.join(' ')));
    }

    return blocks;
  }

  List<String> _splitRow(String line) {
    var s = line.trim();
    if (s.startsWith('|')) s = s.substring(1);
    if (s.endsWith('|')) s = s.substring(0, s.length - 1);
    return s.split('|').map((cell) => cell.trim()).toList();
  }
}

sealed class _MdBlock {}

class _HeadingBlock extends _MdBlock {
  _HeadingBlock(this.level, this.text);
  final int level;
  final String text;
}

class _ParagraphBlock extends _MdBlock {
  _ParagraphBlock(this.text);
  final String text;
}

class _CodeBlock extends _MdBlock {
  _CodeBlock(this.code);
  final String code;
}

class _QuoteBlock extends _MdBlock {
  _QuoteBlock(this.lines);
  final List<String> lines;
}

class _ListItem {
  _ListItem({required this.prefix, required this.text, this.checked});
  final String prefix, text;
  final bool? checked;
}

class _ListBlock extends _MdBlock {
  _ListBlock(this.items);
  final List<_ListItem> items;
}

class _TableBlock extends _MdBlock {
  _TableBlock(this.headers, this.rows);
  final List<String> headers;
  final List<List<String>> rows;
}
