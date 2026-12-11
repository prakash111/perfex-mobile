import 'dart:convert';

import 'package:flutter/material.dart';
import '../i18n/app_strings.dart';

/// Utilities for CRM ProseMirror rich-text documents:
/// `{"type": "doc", "attrs"?: {...}, "content": [...]}`.
final class RichTextDocument {
  RichTextDocument._();

  static const Set<String> _editableBlockTypes = {
    'paragraph',
    'heading',
    'bulletList',
    'orderedList',
    'blockquote',
    'codeBlock',
    'horizontalRule',
  };

  static bool isDocumentMap(Object? value) =>
      value is Map && value['type'] == 'doc' && value['content'] is List;

  static bool isDocumentString(Object? value) {
    if (value is! String) return false;
    final trimmed = value.trim();
    if (!trimmed.startsWith('{') && !trimmed.startsWith('"{')) return false;
    return tryParseMap(trimmed) != null;
  }

  static bool isDocumentValue(Object? value) =>
      isDocumentMap(value) || isDocumentString(value);

  /// Identifies fields stored as CRM EditorContent (`format: 'html'` in CRM
  /// schema, nested `message.body`, or any runtime `{"type":"doc",...}` value).
  static bool isRichTextField(
    Map<String, dynamic> field,
    Object? value, {
    String parentAttr = '',
  }) {
    if (isDocumentValue(value)) return true;
    final format = field['format']?.toString();
    if (format == 'html' || format == 'richtext' || format == 'rich_text') {
      return true;
    }
    final attr = field['attribute']?.toString() ?? '';
    return parentAttr == 'message' && attr == 'body';
  }

  static Map<String, dynamic>? tryParseMap(Object? value) {
    if (value == null) return null;
    dynamic current = value;
    for (var depth = 0; depth < 2 && current is String; depth++) {
      final trimmed = current.trim();
      if (trimmed.isEmpty) return null;
      if (!trimmed.startsWith('{') && !trimmed.startsWith('"')) break;
      try {
        current = jsonDecode(trimmed);
      } catch (_) {
        return null;
      }
    }
    if (current is Map && current['type'] == 'doc') {
      final cloned = jsonDecode(jsonEncode(current)) as Map<String, dynamic>;
      cloned['content'] ??= <dynamic>[];
      return cloned;
    }
    return null;
  }

  static List<String> unsupportedNodeLabels(Object? value) {
    final doc = tryParseMap(value);
    if (doc == null) return const [];
    final content = doc['content'] is List ? doc['content'] as List : const [];
    final labels = <String>{};
    for (final node in content.whereType<Map>()) {
      final type = node['type']?.toString() ?? '';
      if (type.isNotEmpty && !_editableBlockTypes.contains(type)) {
        labels.add(_friendlyBlockName(type));
      }
    }
    return labels.toList();
  }

  static bool hasUnsupportedNodes(Object? value) =>
      unsupportedNodeLabels(value).isNotEmpty;

  static String _friendlyBlockName(String type) => switch (type) {
    'table' => 'tables',
    'image' || 'imageRow' || 'splitImage' => 'images',
    'embed' => 'embeds',
    'banner' => 'banners',
    'button' || 'cta' => 'buttons',
    'columns' || 'section' || 'card' || 'cards' => 'layouts',
    _ => type,
  };

  /// Loads a CRM value (ProseMirror doc Map/JSON, HTML, plain text, or null)
  /// into clean editable text without exposing raw JSON.
  static String toEditableText(Object? value) {
    if (value == null) return '';

    final doc = tryParseMap(value);
    if (doc != null) {
      return _docToEditableText(doc);
    }

    final raw = value.toString();
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';

    if (_looksLikeHtml(trimmed)) {
      return _htmlToEditableText(trimmed);
    }
    return raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  }

  /// Plain-text preview with formatting stripped for list tiles and cards.
  static String toPlainText(Object? value) {
    final doc = tryParseMap(value);
    if (doc != null) {
      final parts = <String>[];
      final content = doc['content'] is List
          ? doc['content'] as List
          : const [];
      for (final rawNode in content) {
        if (rawNode is! Map) continue;
        final text = _nodeToPlainText(rawNode).trim();
        if (text.isNotEmpty) parts.add(text);
      }
      return parts.join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    }

    final editable = toEditableText(value);
    if (editable.isEmpty) return '';
    return _stripMarkdownSyntax(
      editable,
    ).replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// Serializes edited text (or HTML/plain/doc input) into a real CRM
  /// ProseMirror JSON Map (`{"type":"doc","content":[...]}`) or `null` if
  /// completely empty without preserved web-only blocks.
  static Map<String, dynamic>? toDocument(Object? input, {Object? original}) {
    final originalDoc = tryParseMap(original ?? input);

    if (input == null) return null;
    if (input is Map) {
      final parsed = tryParseMap(input);
      if (parsed != null) return _isDocEmpty(parsed) ? null : parsed;
      return null;
    }

    final raw = input.toString();
    if (isDocumentString(raw)) {
      final parsed = tryParseMap(raw);
      return parsed == null || _isDocEmpty(parsed) ? null : parsed;
    }

    final normalized = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final trimmed = normalized.trim();
    final preservedBlocks = _extractUnsupportedTopBlocks(originalDoc);
    final docAttrs = originalDoc?['attrs'] is Map
        ? Map<String, dynamic>.from(originalDoc!['attrs'] as Map)
        : null;

    if (trimmed.isEmpty) {
      if (preservedBlocks.isEmpty) return null;
      return {
        'type': 'doc',
        if (docAttrs != null && docAttrs.isNotEmpty) 'attrs': docAttrs,
        'content': [for (final entry in preservedBlocks) entry.node],
      };
    }

    final editableNodes = _looksLikeHtml(trimmed)
        ? _parseHtmlToNodes(trimmed)
        : _parseEditableTextToNodes(
            trimmed,
            mentions: _extractMentions(originalDoc),
          );

    final merged = _mergePreservedBlocks(
      editableNodes,
      preservedBlocks,
      originalDoc,
    );

    if (merged.isEmpty) return null;

    return {
      'type': 'doc',
      if (docAttrs != null && docAttrs.isNotEmpty) 'attrs': docAttrs,
      'content': merged,
    };
  }

  static bool _isDocEmpty(Map<String, dynamic> doc) {
    final content = doc['content'];
    if (content is! List || content.isEmpty) {
      return !(doc['attrs'] is Map && (doc['attrs'] as Map).isNotEmpty);
    }
    for (final node in content) {
      if (node is! Map) continue;
      final type = node['type']?.toString() ?? '';
      if (!_editableBlockTypes.contains(type)) return false;
      if (type == 'horizontalRule') return false;
      if (_nodeToPlainText(node).trim().isNotEmpty) return false;
    }
    return !(doc['attrs'] is Map && (doc['attrs'] as Map).isNotEmpty);
  }

  static String _docToEditableText(Map<String, dynamic> doc) {
    final content = doc['content'] is List ? doc['content'] as List : const [];
    final blocks = <String>[];

    for (final rawNode in content) {
      if (rawNode is! Map) continue;
      final type = rawNode['type']?.toString() ?? '';
      if (!_editableBlockTypes.contains(type)) continue;
      final text = _renderEditableBlock(rawNode);
      if (text.isNotEmpty) blocks.add(text);
    }

    return blocks.join('\n\n').trim();
  }

  static String _renderEditableBlock(Map node) {
    final type = node['type']?.toString() ?? '';
    final children = node['content'] is List
        ? node['content'] as List
        : const [];

    return switch (type) {
      'heading' =>
        '${'#' * (((node['attrs'] as Map?)?['level'] as num?)?.toInt() ?? 1).clamp(1, 6)} ${_renderInline(children)}',
      'paragraph' => _renderInline(children),
      'blockquote' =>
        children
            .whereType<Map>()
            .map(_renderEditableBlock)
            .where((s) => s.isNotEmpty)
            .expand((s) => s.split('\n'))
            .map((line) => '> $line')
            .join('\n'),
      'bulletList' => [
        for (final item in children.whereType<Map>())
          '- ${_renderListItem(item)}',
      ].join('\n'),
      'orderedList' => [
        for (final (idx, item) in children.whereType<Map>().indexed)
          '${idx + 1}. ${_renderListItem(item)}',
      ].join('\n'),
      'codeBlock' =>
        '```${((node['attrs'] as Map?)?['language'] ?? '')}\n${_renderInline(children)}\n```',
      'horizontalRule' => '---',
      _ => _renderInline(children),
    };
  }

  static String _renderListItem(Map item) {
    final children = item['content'] is List
        ? item['content'] as List
        : const [];
    return children
        .whereType<Map>()
        .map(_renderEditableBlock)
        .where((s) => s.isNotEmpty)
        .join(' ')
        .trim();
  }

  static String _renderInline(List nodes) {
    final out = StringBuffer();
    for (final raw in nodes) {
      if (raw is! Map) continue;
      final type = raw['type']?.toString() ?? '';
      if (type == 'hardBreak') {
        out.write('\n');
        continue;
      }
      if (type == 'mention') {
        final label =
            ((raw['attrs'] as Map?)?['label'] ??
                    (raw['attrs'] as Map?)?['id'] ??
                    '')
                .toString();
        if (label.isNotEmpty) {
          out.write(label.startsWith('@') ? label : '@$label');
        }
        continue;
      }
      if (type != 'text') {
        if (raw['content'] is List) {
          out.write(_renderInline(raw['content'] as List));
        }
        continue;
      }
      var text = raw['text']?.toString() ?? '';
      final marks = raw['marks'] is List ? raw['marks'] as List : const [];
      String? linkHref;
      for (final mark in marks.whereType<Map>()) {
        switch (mark['type']) {
          case 'bold':
          case 'strong':
            text = '**$text**';
          case 'italic':
          case 'em':
            text = '*$text*';
          case 'strike':
            text = '~~$text~~';
          case 'code':
            text = '`$text`';
          case 'link':
            linkHref = (mark['attrs'] as Map?)?['href']?.toString();
        }
      }
      if (linkHref != null && linkHref.isNotEmpty && linkHref != text) {
        text = '[$text]($linkHref)';
      }
      out.write(text);
    }
    return out.toString();
  }

  static String _nodeToPlainText(Map node) {
    final type = node['type']?.toString() ?? '';
    if (type == 'hardBreak') return '\n';
    if (type == 'text') return node['text']?.toString() ?? '';
    if (type == 'mention') {
      final label = ((node['attrs'] as Map?)?['label'] ?? '').toString();
      return label.isEmpty ? '' : '@$label';
    }
    final children = node['content'] is List
        ? node['content'] as List
        : const [];
    if (type == 'table') {
      final cells = <String>[];
      for (final row in children.whereType<Map>()) {
        final rowChildren = row['content'] is List
            ? row['content'] as List
            : const [];
        for (final cell in rowChildren.whereType<Map>()) {
          final cellText = _nodeToPlainText(cell).trim();
          if (cellText.isNotEmpty) cells.add(cellText);
        }
      }
      return cells.join(' ');
    }
    return children
        .whereType<Map>()
        .map(_nodeToPlainText)
        .where((s) => s.isNotEmpty)
        .join(type == 'paragraph' || type == 'heading' ? '' : ' ');
  }

  static bool _looksLikeHtml(String text) => RegExp(
    r'<\s*(?:p|div|br|h[1-6]|ul|ol|li|strong|b|em|i|u|s|del|code|pre|blockquote|a)\b[^>]*>',
    caseSensitive: false,
  ).hasMatch(text);

  static String _htmlToEditableText(String html) {
    final nodes = _parseHtmlToNodes(html);
    return _docToEditableText({'type': 'doc', 'content': nodes});
  }

  static List<Map<String, dynamic>> _parseHtmlToNodes(String html) {
    final clean = html.replaceAll('\r\n', '\n').replaceAll('\r', '\n').trim();
    final blockRe = RegExp(
      r'<(h[1-6]|p|blockquote|ul|ol|pre)\b[^>]*>([\s\S]*?)<\/\1>',
      caseSensitive: false,
    );
    final matches = blockRe.allMatches(clean).toList();
    if (matches.isEmpty) {
      final lines = _splitHtmlLineBreaks(clean);
      return [
        for (final chunk in clean.split(RegExp(r'\n\s*\n')))
          if (chunk.trim().isNotEmpty)
            {'type': 'paragraph', 'content': _parseHtmlInlineNodes(chunk)},
        if (lines.isEmpty)
          {'type': 'paragraph', 'content': _parseHtmlInlineNodes(clean)},
      ];
    }

    final nodes = <Map<String, dynamic>>[];
    for (final m in matches) {
      final tag = m.group(1)!.toLowerCase();
      final inner = m.group(2) ?? '';
      if (tag.startsWith('h')) {
        nodes.add({
          'type': 'heading',
          'attrs': {'level': int.tryParse(tag.substring(1)) ?? 1},
          'content': _parseHtmlInlineNodes(inner),
        });
      } else if (tag == 'ul' || tag == 'ol') {
        final liRe = RegExp(
          r'<li\b[^>]*>([\s\S]*?)<\/li>',
          caseSensitive: false,
        );
        final items = [
          for (final li in liRe.allMatches(inner))
            {
              'type': 'listItem',
              'content': [
                {
                  'type': 'paragraph',
                  'content': _parseHtmlInlineNodes(li.group(1) ?? ''),
                },
              ],
            },
        ];
        if (items.isNotEmpty) {
          nodes.add({
            'type': tag == 'ul' ? 'bulletList' : 'orderedList',
            'content': items,
          });
        }
      } else if (tag == 'blockquote') {
        nodes.add({
          'type': 'blockquote',
          'content': [
            {'type': 'paragraph', 'content': _parseHtmlInlineNodes(inner)},
          ],
        });
      } else if (tag == 'pre') {
        nodes.add({
          'type': 'codeBlock',
          'content': [
            {
              'type': 'text',
              'text': _decodeHtmlEntities(
                inner.replaceAll(RegExp(r'<[^>]+>'), ''),
              ),
            },
          ],
        });
      } else {
        final inline = _parseHtmlInlineNodes(inner);
        if (inline.isNotEmpty) {
          nodes.add({'type': 'paragraph', 'content': inline});
        }
      }
    }
    return nodes.isEmpty
        ? [
            {'type': 'paragraph', 'content': _parseHtmlInlineNodes(clean)},
          ]
        : nodes;
  }

  static List<String> _splitHtmlLineBreaks(String s) =>
      s.split(RegExp(r'<br\s*/?>', caseSensitive: false));

  static List<Map<String, dynamic>> _parseHtmlInlineNodes(String html) {
    final segments = _splitHtmlLineBreaks(html);
    final nodes = <Map<String, dynamic>>[];

    for (var idx = 0; idx < segments.length; idx++) {
      if (idx > 0) nodes.add({'type': 'hardBreak'});
      final seg = segments[idx];
      final inlineRe = RegExp(
        r'<(strong|b|em|i|u|s|del|code|a)\b([^>]*)>([\s\S]*?)<\/\1>',
        caseSensitive: false,
      );
      var last = 0;
      for (final m in inlineRe.allMatches(seg)) {
        if (m.start > last) {
          final plain = _decodeHtmlEntities(
            seg.substring(last, m.start).replaceAll(RegExp(r'<[^>]+>'), ''),
          );
          if (plain.isNotEmpty) {
            nodes.add({'type': 'text', 'text': plain});
          }
        }
        final tag = m.group(1)!.toLowerCase();
        final attrs = m.group(2) ?? '';
        final innerText = _decodeHtmlEntities(
          (m.group(3) ?? '').replaceAll(RegExp(r'<[^>]+>'), ''),
        );
        if (innerText.isNotEmpty) {
          final mark = switch (tag) {
            'strong' || 'b' => {'type': 'bold'},
            'em' || 'i' => {'type': 'italic'},
            'u' => {'type': 'underline'},
            's' || 'del' => {'type': 'strike'},
            'code' => {'type': 'code'},
            'a' => {
              'type': 'link',
              'attrs': {
                'href':
                    RegExp(
                      r'''href\s*=\s*["']([^"']+)["']''',
                      caseSensitive: false,
                    ).firstMatch(attrs)?.group(1) ??
                    '',
              },
            },
            _ => null,
          };
          nodes.add({
            'type': 'text',
            'text': innerText,
            if (mark != null) 'marks': [mark],
          });
        }
        last = m.end;
      }
      if (last < seg.length) {
        final plain = _decodeHtmlEntities(
          seg.substring(last).replaceAll(RegExp(r'<[^>]+>'), ''),
        );
        if (plain.isNotEmpty) {
          nodes.add({'type': 'text', 'text': plain});
        }
      }
    }

    return nodes;
  }

  static String _decodeHtmlEntities(String text) => text
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&#039;', "'");

  static List<Map<String, dynamic>> _parseEditableTextToNodes(
    String text, {
    Map<String, Map<String, dynamic>> mentions = const {},
  }) {
    final lines = text.split('\n');
    final nodes = <Map<String, dynamic>>[];
    var i = 0;

    while (i < lines.length) {
      final line = lines[i];
      final trimmed = line.trim();
      if (trimmed.isEmpty) {
        i++;
        continue;
      }

      final codeStart = RegExp(r'^```([a-zA-Z0-9_-]*)\s*$').firstMatch(trimmed);
      if (codeStart != null) {
        final lang = codeStart.group(1) ?? '';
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

      if (RegExp(r'^(-{3,}|\*{3,})$').hasMatch(trimmed)) {
        nodes.add({'type': 'horizontalRule'});
        i++;
        continue;
      }

      final heading = RegExp(r'^(#{1,6})\s+(.+)$').firstMatch(trimmed);
      if (heading != null) {
        nodes.add({
          'type': 'heading',
          'attrs': {'level': heading.group(1)!.length},
          'content': _parseInlineMarkdown(
            heading.group(2)!,
            mentions: mentions,
          ),
        });
        i++;
        continue;
      }

      final bulletRe = RegExp(r'^[-*+]\s+(.+)$');
      if (bulletRe.hasMatch(trimmed)) {
        final items = <Map<String, dynamic>>[];
        while (i < lines.length) {
          final bm = bulletRe.firstMatch(lines[i].trim());
          if (bm == null) break;
          items.add({
            'type': 'listItem',
            'content': [
              {
                'type': 'paragraph',
                'content': _parseInlineMarkdown(
                  bm.group(1)!,
                  mentions: mentions,
                ),
              },
            ],
          });
          i++;
        }
        nodes.add({'type': 'bulletList', 'content': items});
        continue;
      }

      final orderedRe = RegExp(r'^\d+\.\s+(.+)$');
      if (orderedRe.hasMatch(trimmed)) {
        final items = <Map<String, dynamic>>[];
        while (i < lines.length) {
          final om = orderedRe.firstMatch(lines[i].trim());
          if (om == null) break;
          items.add({
            'type': 'listItem',
            'content': [
              {
                'type': 'paragraph',
                'content': _parseInlineMarkdown(
                  om.group(1)!,
                  mentions: mentions,
                ),
              },
            ],
          });
          i++;
        }
        nodes.add({'type': 'orderedList', 'content': items});
        continue;
      }

      final quoteRe = RegExp(r'^>\s?(.*)$');
      if (quoteRe.hasMatch(trimmed)) {
        final quoteLines = <String>[];
        while (i < lines.length) {
          final qm = quoteRe.firstMatch(lines[i].trim());
          if (qm == null) break;
          quoteLines.add(qm.group(1)!);
          i++;
        }
        nodes.add({
          'type': 'blockquote',
          'content': [
            {
              'type': 'paragraph',
              'content': _parseParagraphLines(quoteLines, mentions: mentions),
            },
          ],
        });
        continue;
      }

      // Single-line breaks inside a paragraph become hardBreak nodes, while
      // blank lines separate paragraphs (matching CRM EditorContent::fromText).
      final paraLines = <String>[line.trimRight()];
      i++;
      while (i < lines.length) {
        final next = lines[i];
        final nextTrim = next.trim();
        if (nextTrim.isEmpty ||
            RegExp(
              r'^(#{1,6}\s|[-*+]\s|\d+\.\s|>\s?|```|---+$|\*\*\*+$)',
            ).hasMatch(nextTrim)) {
          break;
        }
        paraLines.add(next.trimRight());
        i++;
      }

      nodes.add({
        'type': 'paragraph',
        'content': _parseParagraphLines(paraLines, mentions: mentions),
      });
    }

    return nodes;
  }

  static List<Map<String, dynamic>> _parseParagraphLines(
    List<String> lines, {
    Map<String, Map<String, dynamic>> mentions = const {},
  }) {
    final result = <Map<String, dynamic>>[];
    for (var i = 0; i < lines.length; i++) {
      if (i > 0) result.add({'type': 'hardBreak'});
      result.addAll(_parseInlineMarkdown(lines[i], mentions: mentions));
    }
    return result;
  }

  static List<Map<String, dynamic>> _parseInlineMarkdown(
    String text, {
    Map<String, Map<String, dynamic>> mentions = const {},
  }) {
    final pattern = RegExp(
      r'(\[[^\]]+\]\([^)]+\)|`[^`]+`|\*\*[^*]+\*\*|__[^_]+__|~~[^~]+~~|\*[^*]+\*|@[A-Za-z0-9._-]+)',
    );
    final tokens = <Map<String, dynamic>>[];
    var last = 0;
    for (final m in pattern.allMatches(text)) {
      if (m.start > last) {
        tokens.add({'type': 'text', 'text': text.substring(last, m.start)});
      }
      final part = m.group(0)!;
      if (part.startsWith('@')) {
        final mentionNode = mentions[part.substring(1).toLowerCase()];
        if (mentionNode != null) {
          tokens.add(
            jsonDecode(jsonEncode(mentionNode)) as Map<String, dynamic>,
          );
        } else {
          tokens.add({'type': 'text', 'text': part});
        }
      } else if (part.startsWith('[')) {
        final lm = RegExp(r'^\[([^\]]+)\]\(([^)]+)\)$').firstMatch(part);
        if (lm != null) {
          tokens.add({
            'type': 'text',
            'text': lm.group(1)!,
            'marks': [
              {
                'type': 'link',
                'attrs': {'href': lm.group(2)!},
              },
            ],
          });
        }
      } else if ((part.startsWith('**') && part.endsWith('**')) ||
          (part.startsWith('__') && part.endsWith('__'))) {
        tokens.add({
          'type': 'text',
          'text': part.substring(2, part.length - 2),
          'marks': [
            {'type': 'bold'},
          ],
        });
      } else if (part.startsWith('~~') && part.endsWith('~~')) {
        tokens.add({
          'type': 'text',
          'text': part.substring(2, part.length - 2),
          'marks': [
            {'type': 'strike'},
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
      last = m.end;
    }
    if (last < text.length) {
      tokens.add({'type': 'text', 'text': text.substring(last)});
    }
    return tokens;
  }

  static Map<String, Map<String, dynamic>> _extractMentions(
    Map<String, dynamic>? doc,
  ) {
    final map = <String, Map<String, dynamic>>{};
    if (doc == null) return map;
    void walk(dynamic node) {
      if (node is! Map) return;
      if (node['type'] == 'mention') {
        final label =
            ((node['attrs'] as Map?)?['label'] ??
                    (node['attrs'] as Map?)?['id'] ??
                    '')
                .toString()
                .toLowerCase();
        if (label.isNotEmpty) {
          map[label] = jsonDecode(jsonEncode(node)) as Map<String, dynamic>;
        }
      }
      if (node['content'] is List) {
        for (final child in node['content'] as List) {
          walk(child);
        }
      }
    }

    walk(doc);
    return map;
  }

  static List<({int originalIndex, Map<String, dynamic> node})>
  _extractUnsupportedTopBlocks(Map<String, dynamic>? doc) {
    if (doc == null || doc['content'] is! List) return const [];
    final out = <({int originalIndex, Map<String, dynamic> node})>[];
    final list = doc['content'] as List;
    for (var i = 0; i < list.length; i++) {
      final item = list[i];
      if (item is Map && !_editableBlockTypes.contains(item['type'])) {
        out.add((
          originalIndex: i,
          node: jsonDecode(jsonEncode(item)) as Map<String, dynamic>,
        ));
      }
    }
    return out;
  }

  static List<Map<String, dynamic>> _mergePreservedBlocks(
    List<Map<String, dynamic>> editableNodes,
    List<({int originalIndex, Map<String, dynamic> node})> preserved,
    Map<String, dynamic>? originalDoc,
  ) {
    if (preserved.isEmpty) return editableNodes;
    final origCount = originalDoc?['content'] is List
        ? (originalDoc!['content'] as List).length
        : 0;
    if (origCount == 0) {
      return [...editableNodes, for (final p in preserved) p.node];
    }

    final result = [...editableNodes];
    for (final item in preserved) {
      final insertAt = item.originalIndex.clamp(0, result.length);
      result.insert(insertAt, item.node);
    }
    return result;
  }

  static String _stripMarkdownSyntax(String md) => md
      .replaceAllMapped(RegExp(r'^#{1,6}\s+', multiLine: true), (_) => '')
      .replaceAllMapped(RegExp(r'^>\s?', multiLine: true), (_) => '')
      .replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]+\)'), (m) => m.group(1)!)
      .replaceAllMapped(RegExp(r'\*\*(.*?)\*\*'), (m) => m.group(1)!)
      .replaceAllMapped(RegExp(r'__(.*?)__'), (m) => m.group(1)!)
      .replaceAllMapped(RegExp(r'~~(.*?)~~'), (m) => m.group(1)!)
      .replaceAllMapped(RegExp(r'\*(.*?)\*'), (m) => m.group(1)!)
      .replaceAllMapped(RegExp(r'`([^`]+)`'), (m) => m.group(1)!);
}

/// Editable CRM rich-text form field that displays ProseMirror JSON documents
/// cleanly as editable text, preserves unsupported web blocks (tables, images,
/// mentions), and emits real ProseMirror JSON objects back on save.
class RichTextField extends StatefulWidget {
  const RichTextField({
    required this.value,
    required this.decoration,
    required this.onChanged,
    this.validator,
    this.enabled = true,
    super.key,
  });

  final Object? value;
  final InputDecoration decoration;
  final ValueChanged<Object?> onChanged;
  final FormFieldValidator<String>? validator;
  final bool enabled;

  @override
  State<RichTextField> createState() => _RichTextFieldState();
}

class _RichTextFieldState extends State<RichTextField> {
  late final TextEditingController _controller;
  Map<String, dynamic>? _originalDoc;
  late String _baselineText;

  @override
  void initState() {
    super.initState();
    _originalDoc = RichTextDocument.tryParseMap(widget.value);
    _baselineText = RichTextDocument.toEditableText(widget.value);
    _controller = TextEditingController(text: _baselineText);
  }

  @override
  void didUpdateWidget(covariant RichTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextText = RichTextDocument.toEditableText(widget.value);
    if (nextText != _controller.text &&
        jsonEncode(oldWidget.value) != jsonEncode(widget.value)) {
      _originalDoc = RichTextDocument.tryParseMap(widget.value);
      _baselineText = nextText;
      _controller.text = nextText;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final unsupported = RichTextDocument.unsupportedNodeLabels(_originalDoc);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        TextFormField(
          controller: _controller,
          enabled: widget.enabled,
          decoration: widget.decoration,
          minLines: 3,
          maxLines: 6,
          keyboardType: TextInputType.multiline,
          validator: widget.validator,
          onChanged: (text) {
            if (text == _baselineText && _originalDoc != null) {
              widget.onChanged(jsonDecode(jsonEncode(_originalDoc)));
              return;
            }
            widget.onChanged(
              RichTextDocument.toDocument(text, original: _originalDoc),
            );
          },
        ),
        if (unsupported.isNotEmpty)
          Text(
            tr('Preserves {0} added on the web.', [unsupported.join(', ')]),
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }
}

/// Formatted read-only renderer for CRM ProseMirror rich-text documents on
/// record detail screens.
class RichTextView extends StatelessWidget {
  const RichTextView({required this.document, super.key});

  final Object? document;

  @override
  Widget build(BuildContext context) {
    final doc = RichTextDocument.tryParseMap(document);
    if (doc == null) {
      final plain = RichTextDocument.toEditableText(document);
      return plain.isEmpty ? const SizedBox.shrink() : Text(plain);
    }

    final nodes = (doc['content'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    if (nodes.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final baseStyle =
        theme.textTheme.bodyMedium ?? const TextStyle(height: 1.45);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        for (final node in nodes) _renderNode(context, node, baseStyle, colors),
      ],
    );
  }

  Widget _renderNode(
    BuildContext context,
    Map node,
    TextStyle baseStyle,
    ColorScheme colors,
  ) {
    final type = node['type']?.toString() ?? '';
    final children = node['content'] is List
        ? node['content'] as List
        : const [];

    switch (type) {
      case 'heading':
        final level = ((node['attrs'] as Map?)?['level'] as num?)?.toInt() ?? 2;
        return Text.rich(
          _inlineSpan(
            children,
            baseStyle.copyWith(
              fontWeight: FontWeight.w800,
              fontSize: level == 1 ? 18 : 16,
            ),
            colors,
          ),
        );
      case 'paragraph':
        return Text.rich(_inlineSpan(children, baseStyle, colors));
      case 'blockquote':
        return Container(
          padding: const EdgeInsets.only(left: 10),
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: colors.primary, width: 3)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              for (final child in children.whereType<Map>())
                _renderNode(
                  context,
                  child,
                  baseStyle.copyWith(color: colors.onSurfaceVariant),
                  colors,
                ),
            ],
          ),
        );
      case 'bulletList':
      case 'orderedList':
        final ordered = type == 'orderedList';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 3,
          children: [
            for (final (idx, item) in children.whereType<Map>().indexed)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 6,
                children: [
                  Text(
                    ordered ? '${idx + 1}.' : '•',
                    style: baseStyle.copyWith(fontWeight: FontWeight.w700),
                  ),
                  Expanded(
                    child: Text.rich(
                      _inlineSpan(
                        (item['content'] as List? ?? const [])
                            .whereType<Map>()
                            .expand((p) => (p['content'] as List? ?? const []))
                            .toList(),
                        baseStyle,
                        colors,
                      ),
                    ),
                  ),
                ],
              ),
          ],
        );
      case 'codeBlock':
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: colors.surfaceContainerHighest.withValues(alpha: .5),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            children.whereType<Map>().map((n) => n['text'] ?? '').join(),
            style: baseStyle.copyWith(fontFamily: 'monospace', fontSize: 12.5),
          ),
        );
      case 'horizontalRule':
        return const Divider(height: 12);
      case 'image':
      case 'table':
      case 'embed':
        final preview = RichTextDocument._nodeToPlainText(node).trim();
        return Text(
          preview.isNotEmpty
              ? preview
              : '[${type[0].toUpperCase()}${type.substring(1)}]',
          style: baseStyle.copyWith(color: colors.onSurfaceVariant),
        );
      default:
        final text = RichTextDocument._nodeToPlainText(node).trim();
        return text.isEmpty
            ? const SizedBox.shrink()
            : Text(text, style: baseStyle);
    }
  }

  TextSpan _inlineSpan(List nodes, TextStyle baseStyle, ColorScheme colors) {
    final spans = <InlineSpan>[];
    for (final raw in nodes) {
      if (raw is! Map) continue;
      final type = raw['type']?.toString() ?? '';
      if (type == 'hardBreak') {
        spans.add(const TextSpan(text: '\n'));
        continue;
      }
      if (type == 'mention') {
        final label = ((raw['attrs'] as Map?)?['label'] ?? '').toString();
        spans.add(
          TextSpan(
            text: '@$label',
            style: TextStyle(
              color: colors.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
        );
        continue;
      }
      if (type != 'text') {
        if (raw['content'] is List) {
          spans.add(_inlineSpan(raw['content'] as List, baseStyle, colors));
        }
        continue;
      }
      var style = const TextStyle();
      final marks = raw['marks'] is List ? raw['marks'] as List : const [];
      for (final mark in marks.whereType<Map>()) {
        switch (mark['type']) {
          case 'bold':
          case 'strong':
            style = style.copyWith(fontWeight: FontWeight.w700);
          case 'italic':
          case 'em':
            style = style.copyWith(fontStyle: FontStyle.italic);
          case 'underline':
            style = style.copyWith(decoration: TextDecoration.underline);
          case 'strike':
            style = style.copyWith(decoration: TextDecoration.lineThrough);
          case 'code':
            style = style.copyWith(
              fontFamily: 'monospace',
              backgroundColor: colors.surfaceContainerHighest,
            );
          case 'link':
            style = style.copyWith(
              color: colors.primary,
              decoration: TextDecoration.underline,
            );
        }
      }
      spans.add(TextSpan(text: raw['text']?.toString() ?? '', style: style));
    }
    return TextSpan(style: baseStyle, children: spans);
  }
}
