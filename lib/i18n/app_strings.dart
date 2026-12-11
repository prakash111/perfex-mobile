import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

class AppStrings {
  AppStrings._(this._messages);

  final Map<String, String> _messages;

  static const supportedLocales = [
    Locale('en'),
    Locale('de'),
    Locale('es'),
    Locale('fr'),
    Locale('id'),
    Locale('it'),
    Locale('pt', 'BR'),
    Locale('tr'),
  ];

  static const delegate = _AppStringsDelegate();
  static final Map<String, Map<String, String>> _catalogs = {};
  static final _parameter = RegExp(r'\{(\d+)\}');
  static Map<String, String> _current = const {};

  static Locale? localeFor(String? code) {
    if (code == null || code.trim().isEmpty) return null;
    final language = code.trim().split(RegExp('[-_]')).first.toLowerCase();
    return supportedLocales.firstWhere(
      (locale) => locale.languageCode == language,
      orElse: () => supportedLocales.first,
    );
  }
}

class _AppStringsDelegate extends LocalizationsDelegate<AppStrings> {
  const _AppStringsDelegate();

  @override
  bool isSupported(Locale locale) =>
      AppStrings.supportedLocales.contains(locale);

  @override
  Future<AppStrings> load(Locale locale) {
    final code = locale.toString();
    final cached = AppStrings._catalogs[code];
    if (locale.languageCode == 'en' || cached != null) {
      return SynchronousFuture(AppStrings._(cached ?? const {}));
    }
    return rootBundle.loadString('assets/i18n/$code.json').then((data) {
      final messages = Map<String, String>.from(jsonDecode(data) as Map);
      AppStrings._catalogs[code] = messages;
      return AppStrings._(messages);
    });
  }

  @override
  bool shouldReload(_AppStringsDelegate old) => false;
}

/// Translate application copy and interpolate values supplied by the workspace.
String tr(String message, [List<Object?> arguments = const []]) {
  final localized = AppStrings._current[message] ?? message;
  if (arguments.isEmpty) return localized;
  return localized.replaceAllMapped(AppStrings._parameter, (match) {
    final index = int.parse(match[1]!);
    return index < arguments.length ? '${arguments[index]}' : match[0]!;
  });
}

/// Use complete phrases for each plural form so translations can inflect them.
String trCount(num count, String one, String other) => tr(
  Intl.pluralLogic(count, one: one, other: other),
  [NumberFormat.decimalPattern().format(count)],
);

/// Existing routes and forms retain their state when the language changes.
class AppLanguageBoundary extends StatefulWidget {
  const AppLanguageBoundary({required this.child, super.key});

  final Widget child;

  @override
  State<AppLanguageBoundary> createState() => _AppLanguageBoundaryState();
}

class _AppLanguageBoundaryState extends State<AppLanguageBoundary> {
  Locale? _locale;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final locale = Localizations.localeOf(context);
    AppStrings._current =
        Localizations.of<AppStrings>(context, AppStrings)?._messages ??
        const {};
    Intl.defaultLocale = locale.toString();
    if (_locale != null && locale != _locale) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        context.visitChildElements(_refresh);
      });
    }
    _locale = locale;
  }

  void _refresh(Element element) {
    element.markNeedsBuild();
    element.visitChildren(_refresh);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
