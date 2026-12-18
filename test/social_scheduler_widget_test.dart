import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfex_mobile/core/extension_registry.dart';
import 'package:perfex_mobile/core/session.dart';
import 'package:perfex_mobile/modules/social_scheduler/social_scheduler_controller.dart';
import 'package:perfex_mobile/modules/social_scheduler/social_scheduler_extension.dart';
import 'package:perfex_mobile/modules/social_scheduler/social_scheduler_manifest.dart';
import 'package:perfex_mobile/modules/social_scheduler/social_scheduler_screen.dart';

class _TestSession extends Session {
  _TestSession() {
    stage = Stage.ready;
    server = 'https://perfex.zoomnearby.com';
    bootstrap = {
      'staff': {'id': 1, 'name': 'Admin'},
    };
  }
}

void main() {
  tearDown(() {
    SocialSchedulerController.instance.reset();
    AppExtensionRegistry.instance.reset();
  });

  test('strict gating hides disabled or unlicensed manifest', () {
    final disabled = SocialSchedulerManifest.fromJson({
      'visible': true,
      'modules': [
        {'enabled': false, 'licensed': true},
      ],
    });
    expect(disabled.visible, isFalse);

    final unlicensed = SocialSchedulerManifest.fromJson({
      'visible': true,
      'modules': [
        {'enabled': true, 'licensed': false},
      ],
    });
    expect(unlicensed.visible, isFalse);

    final noView = SocialSchedulerManifest.fromJson({
      'visible': true,
      'modules': [
        {
          'enabled': true,
          'licensed': true,
          'permissions': {'view': false},
        },
      ],
    });
    expect(noView.visible, isFalse);
  });

  test(
    'places Social Scheduler under Tools & Administration, not Other modules',
    () {
      final session = _TestSession();
      registerSocialSchedulerExtension(session: session);
      SocialSchedulerController.instance.setManifestForTesting(
        const SocialSchedulerManifest(
          visible: true,
          enabled: true,
          licensed: true,
          canView: true,
        ),
      );
      final entries = AppExtensionRegistry.instance.menuEntries(session);
      final item = entries.firstWhere((e) => e.key == 'social-scheduler');
      expect(item.group, 'Tools & Administration');
      expect(item.group, isNot('Other modules'));
    },
  );

  testWidgets('hides SocialScheduler when manifest visible is false', (
    tester,
  ) async {
    const manifest = SocialSchedulerManifest(visible: false);
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: SocialSchedulerScreen(manifest: manifest)),
      ),
    );
    expect(find.byKey(const Key('social_fab_new_post')), findsNothing);
  });

  testWidgets(
    'renders full untruncated tabs at 360dp width without placeholder stubs',
    (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final manifest = SocialSchedulerManifest.fromJson({
        'visible': true,
        'modules': [
          {
            'title': 'Social Scheduler',
            'enabled': true,
            'licensed': true,
            'can_create': true,
            'can_approve': true,
            'can_publish': true,
            'can_analytics': true,
            'ai_enabled': true,
            'timezone': 'Asia/Kolkata',
            'locale': 'en',
          },
        ],
      });

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(home: SocialSchedulerScreen(manifest: manifest)),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Agenda'), findsOneWidget);
      expect(find.text('Approvals'), findsOneWidget);
      expect(find.text('Analytics'), findsOneWidget);
      expect(find.text('Accounts'), findsOneWidget);
      expect(find.text('Scheduled Posts Agenda'), findsNothing);
      expect(find.text('Approvals Inbox'), findsNothing);
      expect(find.text('Performance Overview'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'FormWizard opens from FAB, supports Publish Now, and keeps AI state alive across steps',
    (tester) async {
      final completer = Completer<String>();
      final manifest = SocialSchedulerManifest.fromJson({
        'visible': true,
        'modules': [
          {
            'title': 'Social Scheduler',
            'enabled': true,
            'licensed': true,
            'can_create': true,
            'can_publish': true,
            'ai_enabled': true,
            'timezone': 'Asia/Kolkata',
            'locale': 'en',
          },
        ],
      });

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: SocialSchedulerScreen(
              manifest: manifest,
              onGenerateAi:
                  (
                    _,
                    _, {
                    action = 'generate',
                    content = '',
                    networks = const [],
                    maxChars,
                  }) => completer.future,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.byKey(const Key('social_fab_new_post')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Step 1 -> Step 2 (Content)
      await tester.tap(find.text('Next'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.byKey(const Key('social_inline_ai_toggle')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(
        find.byKey(const Key('social_ai_prompt_input')),
        'Launch Perfex CRM Next',
      );
      await tester.tap(find.byKey(const Key('social_ai_generate_btn')));
      await tester.pump();

      // Switch to Step 3 (Schedule) while AI request is in-flight
      await tester.tap(find.text('Next'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.textContaining('Asia/Kolkata'), findsOneWidget);
      await tester.tap(find.byKey(const Key('social_publish_now_radio')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.byKey(const Key('social_scheduled_datetime_picker')),
        findsNothing,
      );

      // Complete AI request while on Schedule step, then return to Content
      completer.complete('Perfex CRM Next is live!');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.text('Back'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Perfex CRM Next is live!'), findsOneWidget);
    },
  );
}
