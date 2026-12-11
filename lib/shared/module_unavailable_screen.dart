import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/module_visibility.dart';
import '../core/session.dart';
import 'widgets.dart';
import '../i18n/app_strings.dart';

/// Neutral placeholder shown whenever a deep link, push notification, or route
/// targets a module disabled in Mobile Menu settings (distinct from role-based
/// "Access restricted" permission errors).
class ModuleUnavailableView extends StatelessWidget {
  const ModuleUnavailableView({super.key, this.onHome});

  final VoidCallback? onHome;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.visibility_off_outlined,
                size: 48,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(height: 16),
              Text(
                tr("This section isn't available in the mobile app"),
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                tr(
                  'Your workspace administrator has hidden this section from mobile access.',
                ),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed:
                    onHome ??
                    () {
                      final router = GoRouter.maybeOf(context);
                      if (router != null) router.go('/');
                    },
                icon: const Icon(Icons.home_outlined),
                label: Text(tr('Home')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ModuleUnavailableScreen extends StatelessWidget {
  const ModuleUnavailableScreen({super.key, this.onHome});

  final VoidCallback? onHome;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Not available'))),
      body: ModuleUnavailableView(onHome: onHome),
    );
  }
}

Widget buildMobileErrorOrUnavailablePanel(
  BuildContext context,
  Object error, {
  VoidCallback? onRetry,
}) {
  if (isModuleHiddenInMobileError(error)) {
    return const ModuleUnavailableView();
  }

  final denied = error is DioException && error.response?.statusCode == 403;
  return StatePanel(
    denied ? tr('Access restricted') : tr('Couldn’t load data'),
    message: denied
        ? tr('Ask your administrator for access.')
        : errorText(error),
    icon: denied ? Icons.lock_outline : Icons.warning_amber_outlined,
    action: denied ? null : onRetry,
  );
}
