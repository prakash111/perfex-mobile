import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfex_mobile/app/auth.dart';
import 'package:perfex_mobile/app/theme.dart';
import 'package:perfex_mobile/core/session.dart';

void main() {
  for (final variant in ['phone', 'tablet', 'dark', 'reduced-motion']) {
    testWidgets('Connect server on $variant', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = variant == 'tablet'
          ? const Size(820, 1180)
          : const Size(390, 844);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final session = Session()..stage = Stage.connect;
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(
            const Color(0xff4f46e5),
            variant == 'dark' ? Brightness.dark : Brightness.light,
          ),
          home: Builder(
            builder: (context) {
              return MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(disableAnimations: variant == 'reduced-motion'),
                child: AuthScreen(session),
              );
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 150));
      await expectLater(
        find.byType(Scaffold),
        matchesGoldenFile('goldens/connect-$variant.png'),
      );
    });
  }
}
