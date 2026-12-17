import 'package:flutter/material.dart';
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
        MaterialApp(home: SocialSchedulerScreen(manifest: manifest)),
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
          'can_analytics': true,
        },
      ],
    });
    await tester.pumpWidget(
      MaterialApp(home: SocialSchedulerScreen(manifest: manifest)),
    );
    expect(find.text('Social Scheduler'), findsOneWidget);
    expect(find.text('New Post (Step 1/5)'), findsOneWidget);
  });
}
