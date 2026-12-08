import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('In-App Navigation & No External Browser Lint', () {
    test(
      'no external url_launcher, LaunchMode, or Desktop/Web-only strings appear outside AppLinkOpener',
      () {
        final libDir = Directory('lib');
        expect(libDir.existsSync(), isTrue);

        const allowedLauncherFiles = {'lib/shared/app_link_opener.dart'};

        final rules = <({String name, RegExp pattern, bool allowInOpener})>[
          (
            name: 'package:url_launcher import outside AppLinkOpener',
            pattern: RegExp(r'''import\s+['"]package:url_launcher/'''),
            allowInOpener: true,
          ),
          (
            name: 'direct launchUrl / canLaunchUrl call outside AppLinkOpener',
            pattern: RegExp(
              r'\b(?:launchUrl|launchUrlString|canLaunchUrl)\s*\(',
            ),
            allowInOpener: true,
          ),
          (
            name: 'LaunchMode reference outside AppLinkOpener',
            pattern: RegExp(r'\bLaunchMode\.'),
            allowInOpener: true,
          ),
          (
            name: 'Desktop / Web Only section banned',
            pattern: RegExp(r'Desktop\s*/\s*Web Only'),
            allowInOpener: false,
          ),
          (
            name: 'Edit on web button banned',
            pattern: RegExp(r'Edit on web'),
            allowInOpener: false,
          ),
          (
            name: 'custom BillingSettingsScreen class banned',
            pattern: RegExp(r'\bBillingSettingsScreen\b'),
            allowInOpener: false,
          ),
        ];

        final violations = <String>[];
        for (final entity in libDir.listSync(recursive: true)) {
          if (entity is! File || !entity.path.endsWith('.dart')) continue;
          final path = entity.path.replaceAll('\\', '/');
          final lines = entity.readAsLinesSync();
          for (var i = 0; i < lines.length; i++) {
            final line = lines[i];
            if (line.trimLeft().startsWith('//')) continue;
            for (final rule in rules) {
              if (rule.allowInOpener && allowedLauncherFiles.contains(path)) {
                continue;
              }
              if (rule.pattern.hasMatch(line)) {
                violations.add(
                  '$path:${i + 1} [${rule.name}] -> ${line.trim()}',
                );
              }
            }
          }
        }

        expect(violations, isEmpty, reason: violations.join('\n'));
      },
    );

    test('MainActivity.kt does not launch external ACTION_VIEW PDF intents', () {
      final mainActivity = File(
        'android/app/src/main/kotlin/com/zoomnearby/perfex_mobile/MainActivity.kt',
      );
      expect(mainActivity.existsSync(), isTrue);
      final source = mainActivity.readAsStringSync();
      expect(source.contains('Intent.ACTION_VIEW'), isFalse);
    });
  });
}
