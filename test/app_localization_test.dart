import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfex_mobile/i18n/app_strings.dart';

void main() {
  testWidgets(
    'changing the locale translates active app copy without a restart',
    (tester) async {
      await tester.runAsync(() async {
        await AppStrings.delegate.load(const Locale('fr'));
        await AppStrings.delegate.load(const Locale('en'));
      });
      final language = ValueNotifier(const Locale('en'));
      addTearDown(language.dispose);
      await tester.pumpWidget(
        ValueListenableBuilder(
          valueListenable: language,
          builder: (context, locale, child) => MaterialApp(
            locale: locale,
            supportedLocales: AppStrings.supportedLocales,
            localizationsDelegates: const [
              AppStrings.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            builder: (context, child) => AppLanguageBoundary(child: child!),
            home: child,
          ),
          child: const _Screen(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Create an account'), findsOneWidget);
      language.value = const Locale('fr');
      await tester.pumpAndSettle();
      expect(find.text('Create an account'), findsNothing);
      expect(find.text(tr('Create an account')), findsOneWidget);
      expect(tr('Create an account'), isNot('Create an account'));
      language.value = const Locale('en');
      await tester.pumpAndSettle();
      expect(find.text('Create an account'), findsOneWidget);
    },
  );
}

class _Screen extends StatelessWidget {
  const _Screen();

  @override
  Widget build(BuildContext context) =>
      Scaffold(body: Text(tr('Create an account')));
}
