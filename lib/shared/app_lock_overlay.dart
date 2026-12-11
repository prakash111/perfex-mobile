import 'package:flutter/material.dart';

import '../app/theme.dart';
import '../core/biometric_service.dart';
import '../core/session.dart';
import 'workspace_brand_mark.dart';
import '../shared/surfaces.dart';
import '../i18n/app_strings.dart';

/// Full-screen security cover rendered whenever the app is locked by the
/// "Require unlock" preference. Hides all underlying CRM data until unlocked.
class AppLockOverlay extends StatefulWidget {
  const AppLockOverlay({required this.session, super.key});

  final Session session;

  @override
  State<AppLockOverlay> createState() => _AppLockOverlayState();
}

class _AppLockOverlayState extends State<AppLockOverlay> {
  bool _busy = false;
  String? _error;

  Future<void> _unlock() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final ok = await widget.session.unlockAppLock();
      if (!ok && mounted) {
        setState(
          () => _error = tr(
            'Authentication did not succeed. Try again or sign out.',
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = errorText(e));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final kind = widget.session.biometricCapabilities.kind;
    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Surface(
                padding: const EdgeInsets.all(22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 14,
                  children: [
                    WorkspaceBrandMark(widget.session, size: 56),
                    Text(
                      widget.session.name,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      tr(
                        'This workspace is locked. Verify with {0} or your device passcode to continue.',
                        [kind == BiometricKind.face ? 'face ID' : 'biometrics'],
                      ),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (_error != null)
                      Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: zoomCoral),
                      ),
                    GradientButton(
                      tr('Unlock workspace'),
                      _busy ? null : _unlock,
                      busy: _busy,
                    ),
                    TextButton(
                      onPressed: _busy ? null : () => widget.session.logout(),
                      child: Text(tr('Sign out & use password')),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
