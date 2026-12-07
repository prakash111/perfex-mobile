import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:perfex_mobile/shared/formatters.dart';
import 'package:perfex_mobile/shared/label_resolver.dart';

void main() {
  group('UI Raw Interpolation & Formatter Lint', () {
    test('UI files do not interpolate raw errors, maps, lists, or enums', () {
      final libDir = Directory('lib');
      expect(libDir.existsSync(), isTrue);

      const ignoredFiles = {
        'lib/shared/label_resolver.dart',
        'lib/shared/formatters.dart',
        'lib/shared/widgets.dart',
        'lib/core/session.dart',
        'lib/extensions/ai_assistant/ai_client.dart',
        'lib/extensions/ai_assistant/ai_models.dart',
        'lib/extensions/ai_assistant/rich_text_converter.dart',
        'lib/extensions/ai_assistant/ai_record_slot.dart',
      };

      final forbiddenPatterns = <({String name, RegExp pattern})>[
        (
          name: 'raw error .toString() in UI',
          pattern: RegExp(r'\b(?:err|error|e)\.toString\(\)'),
        ),
        (
          name: 'raw map/list interpolation for billing_party/taxes/tags',
          pattern: RegExp(
            r"\$\{(?:values\['billing_party'\]|line\['taxes'\]|row\['tags'\]|row\['taxes'\])\}",
          ),
        ),
        (
          name: 'raw ISO timestamp interpolation in subtitle/Text',
          pattern: RegExp(
            r"\$\{(?:log|a|p|op)\['(?:created_at|effective_date)'\][^}]*\}",
          ),
        ),
        (
          name:
              'direct DateFormat(d MMM yyyy / yMMMMd) bypassing AppDateTimeFormatter',
          pattern: RegExp(r"DateFormat(?:\.yMMMMd|\('d MMM yyyy')"),
        ),
      ];

      final violations = <String>[];

      for (final entity in libDir.listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final normalized = entity.path.replaceAll('\\', '/');
        if (ignoredFiles.contains(normalized)) continue;

        final lines = entity.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final line = lines[i];
          if (line.trimLeft().startsWith('//')) continue;
          for (final rule in forbiddenPatterns) {
            if (rule.pattern.hasMatch(line)) {
              violations.add(
                '$normalized:${i + 1} [${rule.name}] -> ${line.trim()}',
              );
            }
          }
        }
      }

      expect(violations, isEmpty, reason: violations.join('\n'));
    });

    test(
      'LabelResolver formats nested records, terms, modes, taxes, and dates',
      () {
        AppDateTimeFormatter.configure(
          dateFormat: 'd MMM yyyy',
          timeFormat: 'H:i',
        );

        final nestedParty = {
          'type': 'contact',
          'id': {
            'id': 1,
            'full_name': 'Prakash Singh',
            'first_name': 'Prakash',
            'last_name': 'Singh',
            'email': 'prakash@example.com',
            'tags': [
              {'id': 2, 'name': 'delhi', 'color': '#000000'},
            ],
            'country': {'code': 'IN', 'localized': 'India'},
            'created_at': '2026-12-04T09:29:53.000000Z',
            'open_deals_count': 0,
            'label': 'Prakash Singh',
          },
        };

        final summary = LabelResolver.linkedRecord(nestedParty);
        expect(summary, isNotNull);
        expect(summary!.typeLabel, 'Contact');
        expect(summary.label, 'Prakash Singh');
        expect(summary.subtitle, 'prakash@example.com');
        expect(summary.label.contains('{'), isFalse);

        expect(LabelResolver.paymentTerm('net_30'), 'Net 30');
        expect(
          LabelResolver.paymentTerm(
            'net_45',
            serverOptions: [
              {'value': 'net_45', 'label': 'Net 45'},
            ],
          ),
          'Net 45',
        );
        expect(
          LabelResolver.taxMode('tax_exclusive'),
          'Taxes excluded from prices',
        );
        expect(
          LabelResolver.discountMode('after_tax'),
          'Discount applied after tax',
        );
        expect(
          LabelResolver.taxLabel({
            'name': 'gst',
            'rate': 18,
            'type': 'percentage',
          }),
          'GST 18%',
        );
        expect(LabelResolver.status('draft'), 'Draft');
        expect(
          LabelResolver.country({'code': 'IN', 'localized': 'India'}),
          'India',
        );
        expect(LabelResolver.safeText('2026-12-07'), '7 Dec 2026');
        expect(LabelResolver.safeText({'a': 'b'}), '—');
        expect(
          BillingNumberingFormatter.preview(
            prefix: 'INV-',
            nextNumber: 5,
            padding: 5,
            format: 'prefix_number',
          ),
          'INV-00005',
        );
      },
    );
  });
}
