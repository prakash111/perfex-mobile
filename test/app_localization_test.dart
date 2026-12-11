import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfex_mobile/core/session.dart';
import 'package:perfex_mobile/i18n/app_strings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'all shipped catalogs cover core copy and preserve placeholders',
    () async {
      Set<String>? keys;
      final placeholders = RegExp(r'\{\d+\}');
      List<String> tokens(String text) =>
          (placeholders.allMatches(text).map((match) => match[0]!).toList()
            ..sort());
      for (final locale in AppStrings.supportedLocales.skip(1)) {
        final raw = await rootBundle.loadString('assets/i18n/$locale.json');
        final messages = Map<String, String>.from(jsonDecode(raw) as Map);
        keys ??= messages.keys.toSet();
        expect(messages.keys.toSet(), keys);
        for (final key in [
          'Create an account',
          'Invoice revenue',
          'Profile & Preferences',
        ]) {
          expect(messages[key], isNot(anyOf(isNull, equals(key))));
        }
        for (final entry in messages.entries) {
          expect(entry.value, isNotEmpty);
          expect(
            tokens(entry.value),
            tokens(entry.key),
            reason: '$locale: ${entry.key}',
          );
        }
      }
    },
  );

  test(
    'applying a language immediately changes the next API request',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final session = Session()..server = 'https://workspace.example';
      addTearDown(session.dispose);
      final acceptLanguages = <Object?>[];
      session.dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            acceptLanguages.add(request.headers['Accept-Language']);
            handler.resolve(Response(requestOptions: request, data: {}));
          },
        ),
      );
      session.applyLanguage('pt_BR');
      await session.call('flutter/v1/mobile/config', auth: false);
      session.applyLanguage('fr');
      await session.call('flutter/v1/mobile/config', auth: false);
      expect(acceptLanguages, ['pt-BR', 'fr']);
      expect(session.localizedCacheKey('menu'), 'fr|menu');
    },
  );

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
