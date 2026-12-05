import 'dart:convert';

/// Bidirectional Markdown/plain-text <-> ProseMirror rich-text document
/// converter producing `{"type": "doc", "content": [...]}` compatible with CRM
/// EditorContent fields (`description`, `content`, `message.body`).
final class RichTextConverter {
  RichTextConverter._();

  static Map<String, dynamic>? toDocument(String? input) {
    if (input == null) return null;
    final normalized = input
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .trim();
    if (normalized.isEmpty) return null;

    if (normalized.startsWith('{')) {
      try {
        final decoded = jsonDecode(normalized);
        if (decoded is Map &&
            decoded['type'] == 'doc' &&
            decoded['content'] is List) {
          return Map<String, dynamic>.from(decoded);
        }
      } catch (_) {}
    }

    final lines = normalized.split('\n');
    final nodes = <Map<String, dynamic>>[];
    var i = 0;

    while (i < lines.length) {
      final trimmed = lines[i].trim();
      if (trimmed.isEmpty) {
        i++;
        continue;
      }

      // Fenced code block
      final codeMatch = RegExp(r'^```([a-zA-Z0-9_-]*)\s*$').firstMatch(trimmed);
      if (codeMatch != null) {
        final lang = codeMatch.group(1) ?? '';
        final codeLines = <String>[];
        i++;
        while (i < lines.length &&
            !RegExp(r'^```\s*$').hasMatch(lines[i].trim())) {
          codeLines.add(lines[i]);
          i++;
        }
        if (i < lines.length) i++;
        nodes.add({
          'type': 'codeBlock',
          if (lang.isNotEmpty) 'attrs': {'language': lang},
          'content': [
            {'type': 'text', 'text': codeLines.join('\n')},
          ],
        });
        continue;
      }

      // Horizontal rule
      if (RegExp(r'^(-{3,}|\*{3,})$').hasMatch(trimmed)) {
        nodes.add({'type': 'horizontalRule'});
        i++;
        continue;
      }

      // Heading (# .. ######)
      final headingMatch = RegExp(r'^(#{1,6})\s+(.+)$').firstMatch(trimmed);
      if (headingMatch != null) {
        nodes.add({
          'type': 'heading',
          'attrs': {'level': headingMatch.group(1)!.length},
          'content': _parseInline(headingMatch.group(2)!),
        });
        i++;
        continue;
      }

      // Task checklist (- [ ] / - [x])
      final taskRe = RegExp(r'^[-*]\s+\[( |x|X)\]\s+(.+)$');
      if (taskRe.hasMatch(trimmed)) {
        final items = <Map<String, dynamic>>[];
        while (i < lines.length) {
          final tm = taskRe.firstMatch(lines[i].trim());
          if (tm == null) break;
          items.add({
            'type': 'taskItem',
            'attrs': {'checked': tm.group(1)!.toLowerCase() == 'x'},
            'content': [
              {'type': 'paragraph', 'content': _parseInline(tm.group(2)!)},
            ],
          });
          i++;
        }
        nodes.add({'type': 'taskList', 'content': items});
        continue;
      }

      // Bullet list
      final bulletRe = RegExp(r'^[-*+]\s+(.+)$');
      if (bulletRe.hasMatch(trimmed)) {
        final items = <Map<String, dynamic>>[];
        while (i < lines.length) {
          final bm = bulletRe.firstMatch(lines[i].trim());
          if (bm == null) break;
          items.add({
            'type': 'listItem',
            'content': [
              {'type': 'paragraph', 'content': _parseInline(bm.group(1)!)},
            ],
          });
          i++;
        }
        nodes.add({'type': 'bulletList', 'content': items});
        continue;
      }

      // Ordered list
      final orderedRe = RegExp(r'^\d+\.\s+(.+)$');
      if (orderedRe.hasMatch(trimmed)) {
        final items = <Map<String, dynamic>>[];
        while (i < lines.length) {
          final om = orderedRe.firstMatch(lines[i].trim());
          if (om == null) break;
          items.add({
            'type': 'listItem',
            'content': [
              {'type': 'paragraph', 'content': _parseInline(om.group(1)!)},
            ],
          });
          i++;
        }
        nodes.add({'type': 'orderedList', 'content': items});
        continue;
      }

      // Blockquote
      final quoteRe = RegExp(r'^>\s?(.*)$');
      if (quoteRe.hasMatch(trimmed)) {
        final paragraphs = <Map<String, dynamic>>[];
        while (i < lines.length) {
          final qm = quoteRe.firstMatch(lines[i].trim());
          if (qm == null) break;
          final body = qm.group(1)!.trim();
          if (body.isNotEmpty) {
            paragraphs.add({
              'type': 'paragraph',
              'content': _parseInline(body),
            });
          }
          i++;
        }
        if (paragraphs.isNotEmpty) {
          nodes.add({'type': 'blockquote', 'content': paragraphs});
        }
        continue;
      }

      // Paragraph
      final para = <String>[trimmed];
      i++;
      while (i < lines.length) {
        final next = lines[i].trim();
        if (next.isEmpty ||
            RegExp(
              r'^(#{1,6}\s|[-*+]\s|\d+\.\s|>\s?|```|---+$|\*\*\*+$)',
            ).hasMatch(next)) {
          break;
        }
        para.add(next);
        i++;
      }
      nodes.add({'type': 'paragraph', 'content': _parseInline(para.join(' '))});
    }

    if (nodes.isEmpty) return null;
    return {'type': 'doc', 'content': nodes};
  }

  static String toMarkdown(Object? doc) {
    if (doc == null) return '';
    Map? map;
    if (doc is Map) {
      map = doc;
    } else if (doc is String) {
      final trimmed = doc.trim();
      if (trimmed.isEmpty) return '';
      if (trimmed.startsWith('{')) {
        try {
          final decoded = jsonDecode(trimmed);
          if (decoded is Map) {
            map = decoded;
          } else {
            return trimmed;
          }
        } catch (_) {
          return trimmed;
        }
      } else {
        return trimmed;
      }
    } else {
      return doc.toString();
    }

    final content = map['content'];
    if (content is! List) return '';

    final blocks = <String>[];
    for (final node in content) {
      if (node is Map) {
        final rendered = _renderNode(node);
        if (rendered.isNotEmpty) blocks.add(rendered);
      }
    }
    return blocks.join('\n\n').trim();
  }

  static String toPlainText(Object? input) {
    final md = input is Map ? toMarkdown(input) : (input?.toString() ?? '');
    if (md.isEmpty) return '';
    return md
        .replaceAllMapped(RegExp(r'^#{1,6}\s+', multiLine: true), (_) => '')
        .replaceAllMapped(
          RegExp(r'^[-*]\s+\[( |x|X)\]\s+', multiLine: true),
          (m) => m.group(1)!.toLowerCase() == 'x' ? '[done] ' : '- ',
        )
        .replaceAllMapped(
          RegExp(r'```[a-zA-Z0-9_-]*\n?([\s\S]*?)```'),
          (m) => m.group(1)!.trim(),
        )
        .replaceAllMapped(RegExp(r'\*\*(.*?)\*\*'), (m) => m.group(1)!)
        .replaceAllMapped(RegExp(r'__(.*?)__'), (m) => m.group(1)!)
        .replaceAllMapped(RegExp(r'\*(.*?)\*'), (m) => m.group(1)!)
        .replaceAllMapped(RegExp(r'`([^`]+)`'), (m) => m.group(1)!)
        .trim();
  }

  static List<Map<String, dynamic>> _parseInline(String text) {
    final pattern = RegExp(
      r'(`[^`]+`|\*\*[^*]+\*\*|__[^_]+__|\*[^*]+\*|_[^_]+_)',
    );
    final tokens = <Map<String, dynamic>>[];
    var last = 0;
    for (final match in pattern.allMatches(text)) {
      if (match.start > last) {
        tokens.add({'type': 'text', 'text': text.substring(last, match.start)});
      }
      final part = match.group(0)!;
      if ((part.startsWith('**') && part.endsWith('**')) ||
          (part.startsWith('__') && part.endsWith('__'))) {
        tokens.add({
          'type': 'text',
          'text': part.substring(2, part.length - 2),
          'marks': [
            {'type': 'bold'},
          ],
        });
      } else if (part.startsWith('`') && part.endsWith('`')) {
        tokens.add({
          'type': 'text',
          'text': part.substring(1, part.length - 1),
          'marks': [
            {'type': 'code'},
          ],
        });
      } else {
        tokens.add({
          'type': 'text',
          'text': part.substring(1, part.length - 1),
          'marks': [
            {'type': 'italic'},
          ],
        });
      }
      last = match.end;
    }
    if (last < text.length) {
      tokens.add({'type': 'text', 'text': text.substring(last)});
    }
    return tokens.isEmpty
        ? [
            {'type': 'text', 'text': text},
          ]
        : tokens;
  }

  static String _renderNode(Map node) {
    final type = node['type']?.toString() ?? '';
    final children = node['content'] is List
        ? (node['content'] as List)
        : const [];

    switch (type) {
      case 'heading':
        final level = ((node['attrs'] as Map?)?['level'] as num?)?.toInt() ?? 1;
        return '${'#' * level.clamp(1, 6)} ${_renderInline(children)}';
      case 'paragraph':
        return _renderInline(children);
      case 'blockquote':
        final inner = children
            .whereType<Map>()
            .map(_renderNode)
            .where((s) => s.isNotEmpty)
            .join('\n');
        return inner.split('\n').map((line) => '> $line').join('\n');
      case 'bulletList':
        return [
          for (final item in children.whereType<Map>())
            '- ${_listItemText(item)}',
        ].join('\n');
      case 'orderedList':
        return [
          for (final (idx, item) in children.whereType<Map>().indexed)
            '${idx + 1}. ${_listItemText(item)}',
        ].join('\n');
      case 'taskList':
        return [
          for (final item in children.whereType<Map>())
            '- [${((item['attrs'] as Map?)?['checked'] == true) ? 'x' : ' '}] ${_listItemText(item)}',
        ].join('\n');
      case 'codeBlock':
        final lang = ((node['attrs'] as Map?)?['language'] ?? '').toString();
        return '```$lang\n${_renderInline(children)}\n```';
      case 'horizontalRule':
        return '---';
      case 'text':
        return _renderInline([node]);
      default:
        return children
            .whereType<Map>()
            .map(_renderNode)
            .where((s) => s.isNotEmpty)
            .join(' ')
            .trim();
    }
  }

  static String _listItemText(Map item) {
    final content = item['content'] is List
        ? item['content'] as List
        : const [];
    return content
        .whereType<Map>()
        .map(_renderNode)
        .where((s) => s.isNotEmpty)
        .join(' ')
        .trim();
  }

  static String _renderInline(List nodes) {
    final buffer = StringBuffer();
    for (final raw in nodes) {
      if (raw is! Map) continue;
      if (raw['type'] == 'hardBreak') {
        buffer.write('\n');
        continue;
      }
      if (raw['type'] != 'text') {
        if (raw['content'] is List) {
          buffer.write(_renderInline(raw['content'] as List));
        }
        continue;
      }
      var text = raw['text']?.toString() ?? '';
      final marks = raw['marks'] is List ? raw['marks'] as List : const [];
      for (final mark in marks.whereType<Map>()) {
        switch (mark['type']) {
          case 'bold':
          case 'strong':
            text = '**$text**';
          case 'italic':
          case 'em':
            text = '*$text*';
          case 'code':
            text = '`$text`';
        }
      }
      buffer.write(text);
    }
    return buffer.toString();
  }
}
