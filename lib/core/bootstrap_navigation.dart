enum BootstrapPhase {
  initializing,
  needsServer,
  unauthenticated,
  authenticated,
  offlineError,
}

/// A completed startup and a completed splash are independent facts. The
/// router reads only this snapshot, never an intermediate auth screen state.
typedef AppBootstrapState = ({
  BootstrapPhase phase,
  bool splashAnimationDone,
  bool inventoryAvailable,
  bool pushPrompt,
});

const _entryPaths = {
  '/splash',
  '/server',
  '/auth',
  '/forgot-password',
  '/push',
};

final _unsafePath = RegExp(r'^/(?:/|%2f)|\\|%5c', caseSensitive: false);

bool isWizardLocationPath(String path) =>
    path == '/wizard' || path.startsWith('/wizard/');

Uri? _destination(Uri location) {
  final next = _entryPaths.contains(location.path)
      ? location.queryParameters['next']
      : null;
  final candidate = next == null ? location : Uri.tryParse(next);
  if (candidate == null ||
      candidate.hasScheme ||
      candidate.hasAuthority ||
      !candidate.path.startsWith('/') ||
      _unsafePath.hasMatch(candidate.path) ||
      _entryPaths.contains(candidate.path) ||
      candidate.path == '/' ||
      candidate.path == '/home') {
    return null;
  }
  return candidate;
}

String _entry(String path, Uri? destination) => destination == null
    ? path
    : Uri(
        path: path,
        queryParameters: {'next': destination.toString()},
      ).toString();

String? bootstrapRedirect(
  Uri location,
  AppBootstrapState state, {
  bool wizardActive = false,
}) {
  final path = location.path;
  final destination = _destination(location);
  if (state.phase == BootstrapPhase.initializing ||
      !state.splashAnimationDone) {
    return path == '/splash' ? null : _entry('/splash', destination);
  }
  switch (state.phase) {
    case BootstrapPhase.initializing:
      return null;
    case BootstrapPhase.needsServer:
      return path == '/server' ? null : _entry('/server', destination);
    case BootstrapPhase.unauthenticated:
      return path == '/auth' || path == '/forgot-password'
          ? null
          : _entry('/auth', destination);
    case BootstrapPhase.offlineError:
      return path == '/auth' ? null : _entry('/auth', destination);
    case BootstrapPhase.authenticated:
      if (state.pushPrompt && !wizardActive && !isWizardLocationPath(path)) {
        return path == '/push' ? null : _entry('/push', destination);
      }
      final target = _entryPaths.contains(path) ? destination : location;
      final targetPath = target?.path;
      if (targetPath == '/inventory' ||
          (targetPath?.startsWith('/resources/inventory/') ?? false)) {
        final safe = state.inventoryAvailable ? '/inventory' : '/more';
        return path == safe ? null : safe;
      }
      if (targetPath == '/home' || target == null) {
        return path == '/' ? null : '/';
      }
      if (target == location) return null;
      return target.toString();
  }
}
