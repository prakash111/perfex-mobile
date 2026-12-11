import 'module_visibility.dart';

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
  '/register',
  '/push',
};

final _unsafePath = RegExp(r'^/(?:/|%2f)|\\|%5c', caseSensitive: false);

bool isWizardLocationPath(String path) =>
    path == '/wizard' || path.startsWith('/wizard/');

String startPageRoute(String? startPageId) {
  final id = (startPageId ?? '').trim().toLowerCase();
  if (id.isEmpty || id == 'dashboard' || id == 'home') return '/';
  if (id == 'leads' || id.startsWith('leads-')) return '/leads';
  if (id == 'tasks' || id.startsWith('tasks-')) return '/tasks';
  if (id == 'invoices' || id.startsWith('invoices-')) return '/invoices';
  if (id == 'deals' || id.startsWith('deals-')) return '/more/deals';
  if (id == 'contacts' || id.startsWith('contacts-')) return '/more/contacts';
  if (id == 'companies' || id.startsWith('companies-')) {
    return '/more/companies';
  }
  if (id == 'expenses' || id.startsWith('expenses-')) return '/more/expenses';
  if (id == 'tickets' || id.startsWith('tickets-')) return '/more/tickets';
  if (id == 'projects' || id.startsWith('projects-')) return '/more/projects';
  if (id == 'calendar') return '/more/calendar';
  return '/';
}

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
  bool customer = false,
  String? startPage,
  ModuleVisibility? visibility,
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
      return path == '/auth' ||
              path == '/forgot-password' ||
              path == '/register'
          ? null
          : _entry('/auth', destination);
    case BootstrapPhase.offlineError:
      return path == '/auth' ? null : _entry('/auth', destination);
    case BootstrapPhase.authenticated:
      if (customer) return path == '/customer' ? null : '/customer';
      if (path == '/customer' || destination?.path == '/customer') return '/';
      if (state.pushPrompt && !wizardActive && !isWizardLocationPath(path)) {
        return path == '/push' ? null : _entry('/push', destination);
      }
      if (_entryPaths.contains(path) && destination == null) {
        if (visibility != null && visibility.hasManifest) {
          return ModuleVisibility.fallbackStartRoute(startPage, visibility);
        }
        return startPageRoute(startPage);
      }
      final target = _entryPaths.contains(path) ? destination : location;
      final targetPath = target?.path;
      if (path == '/unavailable') return null;
      if (target != null &&
          visibility?.isVisible('settings', ModuleSection.any) == false &&
          ModuleVisibility.isSettingsLocation(target)) {
        return '/unavailable';
      }
      if (visibility != null && visibility.hasManifest && target != null) {
        final moduleKey = ModuleVisibility.moduleKeyForLocation(target);
        if (moduleKey != null &&
            !visibility.isVisible(moduleKey, ModuleSection.any)) {
          return '/unavailable';
        }
      }
      if (targetPath == '/inventory' ||
          (targetPath?.startsWith('/resources/inventory/') ?? false)) {
        final safe = state.inventoryAvailable
            ? '/inventory'
            : (visibility != null && visibility.hasManifest
                  ? '/unavailable'
                  : '/more');
        return path == safe ? null : safe;
      }
      if (targetPath == '/home' || target == null) {
        return path == '/' ? null : '/';
      }
      if (target == location) return null;
      return target.toString();
  }
}
