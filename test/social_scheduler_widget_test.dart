import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfex_mobile/modules/social_scheduler/social_scheduler_manifest.dart';
import 'package:perfex_mobile/modules/social_scheduler/social_scheduler_screen.dart';

void main() {
  testWidgets(
    'hides SocialScheduler completely when manifest visible is false',
    (tester) async {
      final manifest = SocialSchedulerManifest.fromJson({
        'visible': false,
        'modules': [],
      });
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(home: SocialSchedulerScreen(manifest: manifest)),
        ),
      );
      expect(find.text('Social Scheduler'), findsNothing);
    },
  );

  testWidgets('renders SocialScheduler tabs when licensed and permitted', (
    tester,
  ) async {
    final manifest = SocialSchedulerManifest.fromJson({
      'visible': true,
      'modules': [
        {
          'title': 'Social Scheduler',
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
    expect(find.text('Social Scheduler'), findsOneWidget);
    expect(find.text('New Post (Step 1/5)'), findsOneWidget);
  });

  testWidgets(
    'AI generation request survives tab switch and renders result upon return',
    (tester) async {
      final completer = Completer<String>();
      final manifest = SocialSchedulerManifest.fromJson({
        'visible': true,
        'modules': [
          {
            'title': 'Social Scheduler',
            'can_create': true,
            'can_publish': true,
            'ai_enabled': true,
            'timezone': 'Asia/Kolkata',
          },
        ],
      });

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: SocialSchedulerScreen(
              manifest: manifest,
              onGenerateAi: (_, _) => completer.future,
            ),
          ),
        ),
      );

      await tester.tap(find.text('New Post (Step 1/5)'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('social_ai_prompt_input')),
        'Launch our new CRM release',
      );
      await tester.tap(find.byKey(const Key('social_ai_generate_btn')));
      await tester.pump();
      expect(find.text('Generating...'), findsOneWidget);

      // Switch back to main tabs & visit Approvals while request is in-flight
      await tester.tap(find.text('Back to Tabs'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Approvals'));
      await tester.pumpAndSettle();

      // Complete AI request while on another tab
      completer.complete('Introducing Perfex CRM Next with AI!');
      await tester.pumpAndSettle();

      // Return to Composer and verify completed AI result is immediately visible
      await tester.tap(find.text('New Post (Step 1/5)'));
      await tester.pumpAndSettle();
      expect(
        find.text('Introducing Perfex CRM Next with AI!'),
        findsOneWidget,
      );
    },
  );

  testWidgets('Publish Now hides scheduled datetime picker and shows Core TZ', (
    tester,
  ) async {
    final manifest = SocialSchedulerManifest.fromJson({
      'visible': true,
      'modules': [
        {
          'title': 'Social Scheduler',
          'can_create': true,
          'can_publish': true,
          'timezone': 'Asia/Kolkata',
          'locale': 'en',
          'date_format': 'F j, Y',
        },
      ],
    });

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(home: SocialSchedulerScreen(manifest: manifest)),
      ),
    );

    await tester.tap(find.text('New Post (Step 1/5)'));
    await tester.pumpAndSettle();

    // Advance to Schedule step (Step 4)
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
    }

    expect(
      find.byKey(const Key('social_scheduled_datetime_picker')),
      findsOneWidget,
    );
    expect(find.textContaining('Asia/Kolkata'), findsOneWidget);

    await tester.tap(find.byKey(const Key('social_publish_now_switch')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('social_scheduled_datetime_picker')),
      findsNothing,
    );
  });
}
