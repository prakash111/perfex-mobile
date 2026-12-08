import 'package:flutter/material.dart';

import '../app/theme.dart';
import '../core/biometric_service.dart';
import '../core/session.dart';
import '../shared/orbit.dart';
import '../shared/surfaces.dart';
import '../shared/widgets.dart';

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
          () =>
              _error = 'Authentication did not succeed. Try again or sign out.',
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
                    const ZoomMonogram(size: 56),
                    Text(
                      widget.session.name,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      'This workspace is locked. Verify with ${kind == BiometricKind.face ? 'face ID' : 'biometrics'} or your device passcode to continue.',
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
                      'Unlock workspace',
                      _busy ? null : _unlock,
                      busy: _busy,
                    ),
                    TextButton(
                      onPressed: _busy ? null : () => widget.session.logout(),
                      child: const Text('Sign out & use password'),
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
