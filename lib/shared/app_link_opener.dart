import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart' as launcher;

import '../core/session.dart';
import '../core/module_visibility.dart';
import 'in_app_web_screen.dart';
import '../i18n/app_strings.dart';

typedef ExternalLauncherDelegate =
    Future<bool> Function(Uri uri, launcher.LaunchMode mode);

/// Central router for EVERY web URL and allowed OS scheme across the app.
/// Direct external HTTP(S) launches outside this class are forbidden by lint test.
abstract final class AppLinkOpener {
  @visibleForTesting
  static ExternalLauncherDelegate? debugLauncher;

  static Future<bool> _launchOs(Uri uri, launcher.LaunchMode mode) {
    final override = debugLauncher;
    if (override != null) return override(uri, mode);
    return launcher.launchUrl(uri, mode: mode);
  }

  /// Opens an authenticated CRM path (`/admin/...` or same-origin URL) inside
  /// the embedded [InAppWebScreen]. Returns true if closed by the user.
  static Future<bool> openCrmPath(
    BuildContext context,
    Session session,
    String pathOrUrl, {
    String? title,
  }) async {
    final target = Uri.tryParse(pathOrUrl);
    if (target != null &&
        !session.moduleVisibility.settingsVisible &&
        ModuleVisibility.isSettingsLocation(target)) {
      return false;
    }
    final result = await Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => InAppWebScreen(
          session: session,
          targetPathOrUrl: pathOrUrl,
          title: title,
          authenticated: true,
        ),
      ),
    );
    return result == true;
  }

  /// Opens a CRM page that does not require a logged-in session (for example
  /// Forgot Password), host-locked to the active CRM server.
  static Future<void> openUnauthenticatedCrmUrl(
    BuildContext context,
    Session session,
    Uri url, {
    String? title,
  }) async {
    final serverHost = Uri.tryParse(session.server)?.host.toLowerCase();
    if (url.scheme.toLowerCase() != 'https' ||
        (serverHost != null && url.host.toLowerCase() != serverHost)) {
      return;
    }
    await Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => InAppWebScreen(
          session: session,
          targetPathOrUrl: url.toString(),
          title: title,
          authenticated: false,
          allowedHost: serverHost,
        ),
      ),
    );
  }

  /// Opens an HTTPS URL in-app: CRM URLs open authenticated; third-party URLs
  /// prompt confirmation and open in a clean unauthenticated [InAppWebScreen].
  static Future<void> openUrl(
    BuildContext context,
    Session session,
    Uri url, {
    String? title,
  }) async {
    final scheme = url.scheme.toLowerCase();
    if (const {'tel', 'mailto', 'sms'}.contains(scheme)) {
      await openOsScheme(context, url);
      return;
    }
    if (scheme != 'https') {
      return;
    }
    final serverOrigin = Uri.tryParse(session.server)?.origin;
    if (serverOrigin != null && url.origin == serverOrigin) {
      await openCrmPath(context, session, url.toString(), title: title);
      return;
    }
    await openExternalUrl(context, url, session: session, title: title);
  }

  /// Confirms destination host and opens external HTTPS links inside [InAppWebScreen]
  /// with CRM authentication disabled.
  static Future<void> openExternalUrl(
    BuildContext context,
    Uri url, {
    Session? session,
    String? title,
  }) async {
    if (url.scheme.toLowerCase() != 'https') return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Open external page?')),
        content: Text(
          tr(
            'This link goes to {0}, outside your CRM workspace. It will open in the in-app browser.',
            [url.host],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(tr('Open')),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final effectiveSession = session ?? Session();
    await Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => InAppWebScreen(
          session: effectiveSession,
          targetPathOrUrl: url.toString(),
          title: title ?? url.host,
          authenticated: false,
          allowedHost: url.host.toLowerCase(),
        ),
      ),
    );
  }

  /// Allowed OS handoff: Maps / Directions only.
  static Future<bool> openMaps(BuildContext context, String address) async {
    final clean = address.trim();
    if (clean.isEmpty) return false;
    final uri = Uri.https('www.google.com', '/maps/search/', {
      'api': '1',
      'query': clean,
    });
    return _launchOs(uri, launcher.LaunchMode.externalApplication);
  }

  /// Allowed OS handoff ONLY for native communication schemes: `tel:`, `mailto:`, `sms:`.
  static Future<bool> openOsScheme(BuildContext context, Uri uri) async {
    final scheme = uri.scheme.toLowerCase();
    if (!const {'tel', 'mailto', 'sms', 'geo'}.contains(scheme)) {
      return false;
    }
    final ok = await _launchOs(uri, launcher.LaunchMode.externalApplication);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('No compatible app found on this device.'))),
      );
    }
    return ok;
  }
}
