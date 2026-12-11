import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import '../data/cache.dart';
import '../data/models.dart';
import '../shared/formatters.dart';
import 'biometric_service.dart';
import 'bootstrap_navigation.dart';
import 'core_settings_repository.dart';
import 'module_visibility.dart';
import '../i18n/app_strings.dart';

typedef Json = Map<String, dynamic>;

enum Stage {
  splash,
  connect,
  login,
  challenge,
  locked,
  inactive,
  denied,
  failure,
  ready,
}

Uri serverUri(String input) {
  var value = input.trim();
  if (!value.contains('://')) value = 'https://$value';
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    throw FormatException(tr('Enter an HTTPS CRM address.'));
  }
  final base = uri.toString().replaceFirst(RegExp(r'/+$'), '');
  return Uri.parse(
    base.replaceFirst(
      RegExp(
        r'/api(?:/flutter/v1(?:/bootstrap(?:/public)?|/mobile/config)?)?$',
      ),
      '',
    ),
  );
}

String _apiUrl(String base, String path) => '$base/api/$path';

bool isOffline(Object? error) =>
    error is DioException &&
    [
      DioExceptionType.connectionError,
      DioExceptionType.connectionTimeout,
      DioExceptionType.receiveTimeout,
      DioExceptionType.sendTimeout,
    ].contains(error.type);

String errorText(Object error) {
  if (error is DioException) {
    final body = error.response?.data;
    if (isOffline(error)) {
      return tr('Cannot reach the server. Check your connection.');
    }
    if (body is Map && body['message'] is String) {
      return body['message'] as String;
    }
    return tr('Request failed ({0}).', [
      error.response?.statusCode ?? tr('network'),
    ]);
  }
  if (error is FormatException) return error.message;
  return tr('The request could not be completed.');
}

class Session extends ChangeNotifier {
  Session({
    FlutterSecureStorage? storage,
    this.authenticate,
    Future<DeviceCache> Function(String)? openCache,
    BiometricService? biometricService,
  }) : vault = storage ?? const FlutterSecureStorage(),
       openCache = openCache ?? DeviceCache.open,
       biometricService = biometricService ?? BiometricService();
  final FlutterSecureStorage vault;
  final Future<bool> Function(String)? authenticate;
  final Future<DeviceCache> Function(String) openCache;
  final BiometricService biometricService;
  Future<bool> biometricCheck(String reason, {bool biometricOnly = true}) =>
      authenticate?.call(reason) ??
      LocalAuthentication().authenticate(
        localizedReason: reason,
        options: AuthenticationOptions(biometricOnly: biometricOnly),
      );
  final dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 12),
      receiveTimeout: const Duration(seconds: 25),
      followRedirects: false,
      headers: {
        'Accept': 'application/json',
        'X-Perfex-Mobile-Capabilities': 'inventory-read-v1',
      },
    ),
  );
  Stage stage = Stage.splash;
  String server = '', challenge = '', issue = '';
  Json brand = {}, bootstrap = {}, _tokens = {};
  Json? _navManifest;
  ModuleVisibility? _cachedVisibility;

  ModuleVisibility get moduleVisibility =>
      _cachedVisibility ??= ModuleVisibility.fromSessionData(
        bootstrap: bootstrap,
        navManifest: _navManifest,
      );

  void _invalidateVisibility() {
    _cachedVisibility = null;
  }

  void updateNavManifest(Json? manifest) {
    _navManifest = manifest;
    _invalidateVisibility();
    notifyListeners();
  }

  bool remember = true, biometric = false, offline = false, askPush = false;
  AppLockTimeout appLockTimeout = AppLockTimeout.off;
  bool appLocked = false;
  DateTime? _backgroundedAt;
  bool _hasStoredBiometricEnrolment = false;
  String? _biometricAccountEmail;
  BiometricCapabilities biometricCapabilities = const BiometricCapabilities(
    hardwareSupported: false,
    enrolledOnDevice: false,
    kind: BiometricKind.biometric,
  );
  bool get canUseBiometricSignIn =>
      biometricCapabilities.ready &&
      _hasStoredBiometricEnrolment &&
      !biometricService.isLockedOut(server, _biometricAccountEmail);
  String? get biometricAccountEmail => _biometricAccountEmail;
  String get currentUserEmail =>
      (bootstrap['staff'] is Map ? bootstrap['staff']['email'] : null)
          ?.toString()
          .trim() ??
      '';
  String _cacheKey = '';
  DeviceCache? cache;
  Future<void>? _refresh;
  Future<void>? _inventoryRefresh;
  bool _inventorySuppressed = false;
  int epoch = 0;
  final ValueNotifier<int> reportRevision = ValueNotifier<int>(0);
  final ValueNotifier<int> resourceRevision = ValueNotifier<int>(0);
  String? lastChangedResource;

  void invalidateReports() {
    reportRevision.value++;
  }

  void invalidateResources([String? resource]) {
    lastChangedResource = resource;
    resourceRevision.value++;
  }

  String get dateFormat =>
      bootstrap['date_format']?.toString().trim().isNotEmpty == true
      ? bootstrap['date_format'].toString().trim()
      : AppDateTimeFormatter.dateToken;

  String get timeFormat =>
      bootstrap['time_format']?.toString().trim().isNotEmpty == true
      ? bootstrap['time_format'].toString().trim()
      : AppDateTimeFormatter.timeToken;

  String get startPage =>
      bootstrap['start_page']?.toString().trim().isNotEmpty == true
      ? bootstrap['start_page'].toString().trim()
      : 'dashboard';

  List<String> get staffRoles {
    final staff = bootstrap['staff'];
    if (staff is Map && staff['roles'] is List) {
      return [
        for (final r in staff['roles'] as List)
          if (r != null && r.toString().trim().isNotEmpty) r.toString().trim(),
      ];
    }
    return const [];
  }

  String? _workspaceLanguage;
  String? get languageCode =>
      bootstrap['locale']?.toString() ?? _workspaceLanguage;

  String localizedCacheKey(String key) {
    final locale = AppStrings.localeFor(languageCode);
    return locale == null || locale.languageCode == 'en' ? key : '$locale|$key';
  }

  void applyLanguage(String language) {
    if (language == languageCode) return;
    bootstrap['locale'] = language;
    _workspaceLanguage = language;
    _navManifest = null;
    _inventoryRefresh = null;
    _invalidateVisibility();
    CoreSettingsRepository.instance.clear();
    if (server.isNotEmpty) {
      unawaited(
        vault
            .write(key: 'mobile_locale:$server', value: language)
            .catchError((Object _) {}),
      );
    }
    invalidateResources();
    invalidateReports();
    notifyListeners();
  }

  void updateLocaleFormats({
    String? nextDateFormat,
    String? nextTimeFormat,
    String? nextStartPage,
  }) {
    if (nextDateFormat != null && nextDateFormat.isNotEmpty) {
      bootstrap['date_format'] = nextDateFormat;
    }
    if (nextTimeFormat != null && nextTimeFormat.isNotEmpty) {
      bootstrap['time_format'] = nextTimeFormat;
    }
    if (nextStartPage != null && nextStartPage.isNotEmpty) {
      bootstrap['start_page'] = nextStartPage;
    }
    AppDateTimeFormatter.configure(
      dateFormat: bootstrap['date_format']?.toString(),
      timeFormat: bootstrap['time_format']?.toString(),
    );
    notifyListeners();
  }

  List<MenuEntry> get menu {
    final visibility = moduleVisibility;
    return (bootstrap['menu'] as List? ?? [])
        .map((x) => MenuEntry.fromJson(x as Json))
        .where(
          (entry) =>
              (entry.name != 'inventory' || inventoryAvailable) &&
              visibility.isVisible(entry.name, ModuleSection.any),
        )
        .toList();
  }

  Json? taskTimer;
  void trackTask(Json? timer) {
    taskTimer = timer;
    notifyListeners();
  }

  Brightness? brightness;
  String? accentOverride;

  void appearance({Brightness? mode, String? accent, bool clearMode = false}) {
    if (clearMode) {
      brightness = null;
    } else if (mode != null) {
      brightness = mode;
    }
    if (accent != null) accentOverride = accent.isEmpty ? null : accent;
    notifyListeners();
    unawaited(
      vault
          .write(
            key: 'appearance',
            value: jsonEncode({
              'mode': brightness == Brightness.dark
                  ? 'dark'
                  : brightness == Brightness.light
                  ? 'light'
                  : 'system',
              'accent': accentOverride ?? '',
            }),
          )
          .catchError((Object _) {}),
    );
  }

  Future<void> _restoreAppearance() async {
    try {
      final raw = await vault.read(key: 'appearance');
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final mode = decoded['mode']?.toString();
      brightness = switch (mode) {
        'dark' => Brightness.dark,
        'light' => Brightness.light,
        _ => null,
      };
      final accent = decoded['accent']?.toString() ?? '';
      accentOverride = accent.isEmpty ? null : accent;
    } catch (_) {}
  }

  Future<void> switchWorkspace({
    required String nextServer,
    Json? nextTokens,
    Json? nextBrand,
    String? nextCacheKey,
  }) async {
    epoch++;
    server = serverUri(nextServer).toString();
    bootstrap = {};
    _workspaceLanguage = await vault.read(key: 'mobile_locale:$server');
    await vault.write(key: 'server', value: server);
    if (nextBrand != null) {
      brand = _validBrand(nextBrand);
      await vault
          .write(key: _brandKey(server), value: jsonEncode(brand))
          .catchError((Object _) {});
    }
    if (nextTokens != null && nextTokens.isNotEmpty) {
      _tokens = Map<String, dynamic>.from(nextTokens);
      _cacheKey = nextCacheKey ?? _cacheKey;
      remember = true;
      await _persist();
      await resume();
      return;
    }
    _tokens = {};
    bootstrap = {};
    cache = null;
    await vault.delete(key: 'session');
    await connect(server);
  }

  void showPushPrompt() {
    askPush = true;
    notifyListeners();
  }

  void dismissPushPrompt() {
    askPush = false;
    notifyListeners();
  }

  bool feature(String key) {
    final features = bootstrap['features'];
    return features is Map && features[key] == true;
  }

  bool get inventoryAvailable =>
      !offline && !_inventorySuppressed && feature('inventory');

  void hideInventory() {
    if (!inventoryAvailable) return;
    _inventorySuppressed = true;
    notifyListeners();
  }

  Future<void> refreshInventoryAvailability() {
    final active = _inventoryRefresh;
    if (active != null) return active;
    late final Future<void> refresh;
    refresh = _loadInventoryAvailability().whenComplete(() {
      if (identical(_inventoryRefresh, refresh)) _inventoryRefresh = null;
    });
    return _inventoryRefresh = refresh;
  }

  Future<void> _loadInventoryAvailability() async {
    if (stage != Stage.ready) return;
    final previous = epoch;
    final language = languageCode;
    final visible = inventoryAvailable;
    final prevVersion =
        (bootstrap['manifest_version'] ?? bootstrap['version'])?.toString() ??
        '';
    final prevModules = jsonEncode(bootstrap['modules']);
    final prevBottomBar = jsonEncode(bootstrap['bottom_bar']);
    try {
      final fresh = await callBackground('flutter/v1/bootstrap') as Json;
      if (epoch != previous ||
          languageCode != language ||
          stage != Stage.ready) {
        return;
      }
      bootstrap = fresh;
      _invalidateVisibility();
      offline = false;
      _inventorySuppressed = false;
      unawaited(cache?.put('bootstrap', fresh).catchError((Object _) {}));
      final nextVersion =
          (fresh['manifest_version'] ?? fresh['version'])?.toString() ?? '';
      final changed =
          visible != inventoryAvailable ||
          prevVersion != nextVersion ||
          prevModules != jsonEncode(fresh['modules']) ||
          prevBottomBar != jsonEncode(fresh['bottom_bar']);
      if (changed) notifyListeners();
    } catch (_) {
      if (epoch == previous && languageCode == language) hideInventory();
    }
  }

  String get name =>
      (brand['app_name'] as String?) ??
      (brand['name'] as String?) ??
      const String.fromEnvironment('APP_NAME', defaultValue: 'Workspace');
  String get tagline =>
      (brand['tagline'] as String?)?.trim() ?? 'Connect to your workspace';
  Uri? get logo => logoFor(dark: false);
  bool get brandKnown => brand.containsKey('logo_url');

  Uri? logoFor({required bool dark}) {
    for (final key in [
      dark ? 'logo_dark_url' : 'logo_light_url',
      'logo_url',
      dark ? 'logo_light_url' : 'logo_dark_url',
      'app_icon_url',
    ]) {
      final value = brand[key];
      if (value is! String || value.isEmpty || server.isEmpty) continue;
      final parsed = Uri.tryParse('$server/')?.resolve(value);
      if (parsed != null &&
          parsed.scheme == 'https' &&
          parsed.host.isNotEmpty &&
          parsed.userInfo.isEmpty) {
        return parsed;
      }
    }
    return null;
  }

  Json get registration => brand['auth'] is Json ? brand['auth'] as Json : {};
  bool get registrationEnabled =>
      customerLoginEnabled && registration['registration_enabled'] == true;
  bool get customerLoginEnabled =>
      registration['customer_login_enabled'] == true;
  bool get customer => _tokens['account_type'] == 'customer';

  Future<void> refreshMobileConfig() async {
    final base = server;
    if (base.isNotEmpty) await _refreshBrand(base);
  }

  Future<bool> refreshLoginConfig({CancelToken? cancelToken}) async {
    final base = server;
    return base.isNotEmpty &&
        await _refreshBrand(
          base,
          requireAuthConfig: true,
          cancelToken: cancelToken,
        );
  }

  Future<Json> registerContact(Json fields) async =>
      await call(
            'flutter/v1/auth/register',
            method: 'POST',
            data: fields,
            auth: false,
          )
          as Json;

  String _brandKey(String base) => 'mobile_brand:$base';

  bool hasCachedBrand = false;

  Json _validBrand(Object? input) {
    if (input is! Map) return {};
    return {
      for (final key in [
        'app_name',
        'name',
        'tagline',
        'primary_color',
        'accent',
        'forgot_password_url',
      ])
        if (input[key] case final String value) key: value,
      for (final key in [
        'logo_url',
        'logo_light_url',
        'logo_dark_url',
        'app_icon_url',
      ])
        if (input.containsKey(key) &&
            (input[key] == null || input[key] is String))
          key: input[key],
      if (input['auth'] case final Json config) 'auth': config,
    };
  }

  Future<void> _loadCachedBrand(String base, int attempt) async {
    try {
      final raw = await vault.read(key: _brandKey(base));
      if (raw == null || server != base || attempt != _startupAttempt) return;
      try {
        brand = _validBrand(jsonDecode(raw));
      } on FormatException {
        brand = {};
      }
      hasCachedBrand =
          brand.containsKey('app_name') || brand.containsKey('name');
      if (brand.isEmpty) await vault.delete(key: _brandKey(base));
      notifyListeners();
    } catch (_) {
      // Cache failures must not prevent sign-in.
    }
  }

  Future<void> _saveBrand(String base, Json config) async {
    if (_disposed || server != base) return;
    brand = {...brand, ..._validBrand(config)};
    notifyListeners();
    try {
      await vault.write(key: _brandKey(base), value: jsonEncode(brand));
    } catch (_) {
      // Keep the current session usable when secure storage is unavailable.
    }
  }

  int _brandRequest = 0;
  int _appliedBrandRequest = 0;

  Future<bool> _refreshBrand(
    String base, {
    bool requireAuthConfig = false,
    CancelToken? cancelToken,
  }) async {
    final current = epoch;
    final request = ++_brandRequest;
    try {
      final result = await dio.get<Json>(
        _apiUrl(base, 'flutter/v1/mobile/config'),
        options: Options(
          headers: {
            'Cache-Control': 'no-cache',
            if (languageCode case final String language)
              'Accept-Language': language.replaceAll('_', '-'),
          },
        ),
        cancelToken: cancelToken,
      );
      final data = result.data;
      if (current != epoch ||
          server != base ||
          cancelToken?.isCancelled == true) {
        return !requireAuthConfig;
      }
      if (data != null && data['app_name'] is String) {
        final config = data['auth'];
        final hasAuthConfig =
            config is Json &&
            config['customer_login_enabled'] is bool &&
            config['registration_enabled'] is bool;
        final latest = request == _brandRequest;
        if (request > _appliedBrandRequest) {
          _appliedBrandRequest = request;
          final updated = {...data, 'accent': data['primary_color']};
          if (latest) {
            updated['auth'] = hasAuthConfig ? config : <String, dynamic>{};
          } else {
            updated.remove('auth');
          }
          unawaited(_saveBrand(base, updated));
        }
        return !requireAuthConfig || (latest && hasAuthConfig);
      }
      return !requireAuthConfig;
    } on DioException catch (error) {
      if (error.response?.statusCode == 404 && !requireAuthConfig) {
        unawaited(_refreshLegacyBrand(base, current, request));
      }
      return !requireAuthConfig && error.response != null;
    } catch (_) {
      return !requireAuthConfig;
    }
  }

  Future<void> _refreshLegacyBrand(
    String base,
    int current,
    int request,
  ) async {
    try {
      final branding = await discover(base);
      if (current == epoch && request == _brandRequest) {
        await _saveBrand(base, branding);
      }
    } catch (_) {
      // Default or cached branding is sufficient on older servers.
    }
  }

  void notifyNetwork() => notifyListeners();
  void move(Stage next) {
    stage = next;
    notifyListeners();
  }

  final navigation = ValueNotifier<AppBootstrapState>((
    phase: BootstrapPhase.initializing,
    splashAnimationDone: false,
    inventoryAvailable: false,
    pushPrompt: false,
  ));
  bool _disposed = false;
  bool get isDisposed => _disposed;

  @override
  void notifyListeners() {
    if (_disposed) return;
    navigation.value = (
      phase: !startupDone && startupVisible
          ? BootstrapPhase.initializing
          : switch (stage) {
              Stage.connect => BootstrapPhase.needsServer,
              Stage.ready => BootstrapPhase.authenticated,
              Stage.failure => BootstrapPhase.offlineError,
              _ => BootstrapPhase.unauthenticated,
            },
      splashAnimationDone: !startupVisible,
      inventoryAvailable: inventoryAvailable,
      pushPrompt:
          askPush &&
          feature('push') &&
          !kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS),
    );
    super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _startupAttempt++;
    epoch++;
    navigation.dispose();
    reportRevision.dispose();
    resourceRevision.dispose();
    dio.close(force: true);
    super.dispose();
  }

  int taskAttention = 0;

  void updateTaskAttention(int value) {
    if (taskAttention == value) return;
    taskAttention = value;
    notifyListeners();
  }

  bool _splashAnimationDone = false;
  bool get startupVisible => !_splashAnimationDone;
  bool startupDone = false;
  int _startupAttempt = 0;
  bool startupConfigChecked = false;
  bool startupSessionChecked = false;
  bool startupDashboardChecked = false;
  bool get warmStartup => hasCachedBrand && _tokens.isNotEmpty && !biometric;
  double get startupProgress =>
      ((startupConfigChecked ? 1 : 0) +
          (startupSessionChecked ? 1 : 0) +
          (startupDashboardChecked ? 1 : 0)) /
      3;

  void finishStartup() {
    if (_splashAnimationDone) return;
    _splashAnimationDone = true;
    notifyListeners();
    debugPrint('CRM startup completed: ${navigation.value.phase.name}');
  }

  Future<void> changeStartupServer() async {
    _startupAttempt++;
    final clearing = clear();
    startupDone = true;
    stage = Stage.connect;
    finishStartup();
    notifyListeners();
    try {
      await clearing.timeout(const Duration(seconds: 1));
    } catch (_) {
      // The change-server form remains available with in-memory state cleared.
    }
  }

  Future<void> restartStartup() async {
    epoch++;
    startupDone = false;
    _splashAnimationDone = false;
    startupConfigChecked = false;
    startupSessionChecked = false;
    startupDashboardChecked = false;
    issue = '';
    move(Stage.splash);
    await restore();
  }

  // A config response is optional. Only a confirmed connection failure
  // changes the first-launch route; a slow or absent endpoint is non-fatal.
  Future<bool> _checkStartupConfig(String origin, int attempt) async {
    final reachable = await _refreshBrand(
      origin,
    ).timeout(const Duration(milliseconds: 1500), onTimeout: () => true);
    if (attempt == _startupAttempt) {
      startupConfigChecked = true;
      notifyListeners();
    }
    return reachable;
  }

  Future<void> _prefetchStartupDashboard(int current) async {
    startupSessionChecked = true;
    notifyListeners();
    try {
      if (!offline && feature('dashboard')) {
        const query = {'section': 'revenue', 'period': 'month'};
        final cancellation = CancelToken();
        try {
          final data = await call(
            'flutter/v1/dashboard',
            query: query,
            cancelToken: cancellation,
          ).timeout(const Duration(milliseconds: 950));
          if (epoch == current) {
            unawaited(
              cache
                  ?.put('flutter/v1/dashboard?${jsonEncode(query)}', data)
                  .catchError((Object _) {}),
            );
          }
        } on TimeoutException {
          cancellation.cancel();
        }
      }
    } catch (_) {
      // The dashboard owns retries and can render its last good response.
    } finally {
      if (epoch == current) {
        startupDashboardChecked = true;
        notifyListeners();
      }
    }
  }

  Future<void> restore() async {
    final attempt = ++_startupAttempt;
    try {
      await _restoreStartup(attempt).timeout(const Duration(seconds: 6));
    } on TimeoutException {
      if (attempt != _startupAttempt) return;
      epoch++;
      issue = tr('The workspace did not respond. Try again or change server.');
      if (stage == Stage.splash) stage = Stage.failure;
    } catch (error) {
      if (attempt != _startupAttempt) return;
      issue = errorText(error);
      if (stage == Stage.splash) stage = Stage.failure;
    } finally {
      if (attempt == _startupAttempt) {
        _startupAttempt++;
        startupConfigChecked = true;
        startupSessionChecked = true;
        startupDashboardChecked = true;
        startupDone = true;
        notifyListeners();
      }
    }
  }

  Json? _storedSession(String raw, String origin) {
    try {
      final data = jsonDecode(raw);
      if (data is! Json ||
          data['server'] is! String ||
          serverUri(data['server'] as String).toString() != origin ||
          data['tokens'] is! Json ||
          data['cache_key'] is! String ||
          base64Decode(data['cache_key'] as String).length != 32) {
        return null;
      }
      final tokens = data['tokens'] as Json;
      final access = tokens['access_token'];
      final refresh = tokens['refresh_token'];
      if (access is! String ||
          access.trim().isEmpty ||
          refresh is! String ||
          refresh.trim().isEmpty) {
        return null;
      }
      return data;
    } on FormatException {
      return null;
    }
  }

  Future<void> _restoreStartup(int attempt) async {
    await _restoreAppearance();
    if (attempt != _startupAttempt) return;
    final storedServer = await vault.read(key: 'server');
    if (attempt != _startupAttempt) return;
    final address = storedServer ?? const String.fromEnvironment('SERVER_URL');
    try {
      server = address.trim().isEmpty ? '' : serverUri(address).toString();
    } on FormatException {
      server = '';
    }
    if (server.isEmpty) {
      await clear();
      if (storedServer != null) await vault.delete(key: 'server');
      if (attempt == _startupAttempt) stage = Stage.connect;
      return;
    }
    final origin = server;
    _workspaceLanguage = await vault.read(key: 'mobile_locale:$origin');
    await _loadCachedBrand(origin, attempt);
    if (attempt != _startupAttempt) return;
    final configCheck = _checkStartupConfig(origin, attempt);
    final raw = await vault.read(key: 'session');
    if (attempt != _startupAttempt) return;
    final data = raw == null ? null : _storedSession(raw, origin);
    if (data == null) {
      if (raw != null || _tokens.isNotEmpty) await clear();
      await refreshBiometricState();
      final reachable = await configCheck;
      if (attempt == _startupAttempt) {
        if (!reachable) issue = tr('The workspace could not be reached.');
        stage = reachable ? Stage.login : Stage.connect;
      }
      return;
    }

    _tokens = data['tokens'] as Json;
    _cacheKey = data['cache_key'] as String;
    biometric = data['biometric'] == true;
    await refreshBiometricState();
    remember = true;
    if (biometric || appLockTimeout != AppLockTimeout.off) {
      stage = Stage.locked;
    } else {
      final current = epoch;
      notifyListeners();
      try {
        await resume(starting: true);
        if (attempt == _startupAttempt && stage == Stage.ready) {
          await _prefetchStartupDashboard(current);
        }
      } on DioException catch (error) {
        if (attempt != _startupAttempt) return;
        if (error.response?.statusCode != 401) rethrow;
        if (stage != Stage.login) {
          await clear(preserveBiometricState: biometric);
          await refreshBiometricState();
          if (attempt == _startupAttempt) stage = Stage.login;
        }
      }
    }
    await configCheck;
  }

  Future<void> unlock() async {
    if (_tokens.isEmpty) {
      await biometricService.signInWithBiometrics(
        this,
        accountEmail: _biometricAccountEmail,
      );
      return;
    }
    final usePasscodeFallback = appLockTimeout != AppLockTimeout.off;
    if (await biometricCheck(
      'Unlock your CRM workspace',
      biometricOnly: !usePasscodeFallback,
    )) {
      appLocked = false;
      await resume();
    }
  }

  Future<void> enableBiometric(bool value) async {
    if (value && !await biometricCheck('Enable biometric unlock')) return;
    biometric = value;
    await _persist();
    notifyListeners();
  }

  void setBiometricState({required bool enabled}) {
    biometric = enabled;
    _hasStoredBiometricEnrolment = enabled;
    unawaited(_persist());
    notifyListeners();
  }

  Future<void> refreshBiometricState() async {
    biometricCapabilities = await biometricService.detectCapabilities();
    if (server.isNotEmpty) {
      final beforeTimeout = appLockTimeout;
      final storedTimeout = await biometricService.readAppLockTimeout(
        vault,
        server,
      );
      if (appLockTimeout == beforeTimeout) {
        appLockTimeout = storedTimeout;
      }
      final targetEmail = currentUserEmail.isNotEmpty
          ? currentUserEmail
          : await biometricService.lastEnrolledEmail(vault, server);
      _biometricAccountEmail = targetEmail;
      _hasStoredBiometricEnrolment = await biometricService.hasStoredEnrolment(
        vault,
        server,
        targetEmail,
      );
      if (!biometric && _hasStoredBiometricEnrolment) {
        biometric = true;
      }
      unawaited(
        biometricService.setPrivacyScreen(appLockTimeout != AppLockTimeout.off),
      );
    } else {
      _biometricAccountEmail = null;
      _hasStoredBiometricEnrolment = false;
    }
    notifyListeners();
  }

  Future<void> enableBiometricWithPassword(
    String password, {
    String? accountEmail,
  }) async {
    final email = (accountEmail ?? currentUserEmail).trim();
    if (email.isEmpty) {
      throw FormatException(tr('Account email is unavailable.'));
    }
    await biometricService.enrol(this, password: password, accountEmail: email);
    _biometricAccountEmail = email;
    _hasStoredBiometricEnrolment = true;
    await _persist();
    notifyListeners();
  }

  Future<void> disableBiometricDevice() async {
    await biometricService.disableCurrentDevice(
      this,
      accountEmail: currentUserEmail.isNotEmpty
          ? currentUserEmail
          : _biometricAccountEmail,
    );
    if (appLockTimeout != AppLockTimeout.off) {
      await setAppLockTimeout(AppLockTimeout.off);
    }
    _hasStoredBiometricEnrolment = false;
    biometric = false;
    await _persist();
    notifyListeners();
  }

  Future<void> revokeAllBiometricDevices() async {
    await biometricService.revokeAllDevices(
      this,
      accountEmail: currentUserEmail.isNotEmpty
          ? currentUserEmail
          : _biometricAccountEmail,
    );
    if (appLockTimeout != AppLockTimeout.off) {
      await setAppLockTimeout(AppLockTimeout.off);
    }
    _hasStoredBiometricEnrolment = false;
    biometric = false;
    await _persist();
    notifyListeners();
  }

  Future<void> setAppLockTimeout(AppLockTimeout timeout) async {
    appLockTimeout = timeout;
    await biometricService.saveAppLockTimeout(vault, server, timeout);
    await biometricService.setPrivacyScreen(timeout != AppLockTimeout.off);
    if (timeout == AppLockTimeout.off) appLocked = false;
    notifyListeners();
  }

  void onAppBackgrounded() {
    if (stage != Stage.ready || appLockTimeout == AppLockTimeout.off) return;
    _backgroundedAt ??= DateTime.now();
  }

  void onAppResumed() {
    final bg = _backgroundedAt;
    _backgroundedAt = null;
    if (stage != Stage.ready || bg == null) return;
    final threshold = appLockTimeout.duration;
    if (threshold == null) return;
    if (DateTime.now().difference(bg) >= threshold) {
      appLocked = true;
      notifyListeners();
    }
  }

  Future<bool> unlockAppLock() async {
    final ok = await biometricCheck('Unlock $name', biometricOnly: false);
    if (ok) {
      appLocked = false;
      notifyListeners();
    }
    return ok;
  }

  Future<void> signInWithBiometrics({String? email}) async {
    final target = (email != null && email.trim().isNotEmpty)
        ? email.trim()
        : _biometricAccountEmail;
    try {
      await biometricService.signInWithBiometrics(this, accountEmail: target);
    } finally {
      await refreshBiometricState();
    }
  }

  Future<String> issueWebViewUrl(String redirectTo) async {
    final info = await biometricService.deviceInfo();
    final res = await call(
      'flutter/v1/webview/session',
      method: 'POST',
      data: {
        'redirect_to': redirectTo.startsWith('/') ? redirectTo : '/admin',
        'device_id': info['device_id'],
      },
    );
    final url = res is Map ? res['url']?.toString() : null;
    if (url == null || url.isEmpty) {
      throw FormatException(tr('Could not initialize in-app web session.'));
    }
    return url;
  }

  Future<void> acceptExternalTokens(Json pair) => _accept(pair);

  Future<Json> discover(String address) async {
    final base = serverUri(address).toString();
    final Response<Json> response;
    try {
      response = await dio.get<Json>(
        _apiUrl(base, 'flutter/v1/bootstrap/public'),
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        throw FormatException(
          tr(
            'Mobile connector unavailable. Check the CRM address and ask your administrator to enable FlutterAppConnector.',
          ),
        );
      }
      rethrow;
    }
    if (response.data?['api_version'] != 1) {
      throw FormatException(
        tr('This server does not provide the mobile connector.'),
      );
    }
    return response.data!;
  }

  Future<void> connect(String address) async {
    final base = serverUri(address).toString();
    final branding = await discover(base);
    if (base != server) {
      brand = {};
      hasCachedBrand = false;
    }
    if (base != server || _tokens.isNotEmpty) await clear();
    server = base;
    _workspaceLanguage = await vault.read(key: 'mobile_locale:$base');
    await _saveBrand(base, branding);
    await vault.write(key: 'server', value: server);
    await providers();
    unawaited(_refreshBrand(base).then<void>((_) {}));
  }

  Future<void> providers() async {
    await call('flutter/v1/auth/providers', auth: false);
    await refreshBiometricState();
    move(Stage.login);
  }

  static final Object _backgroundZoneKey = Object();
  bool get _isBackgroundCall => Zone.current[_backgroundZoneKey] == true;

  /// Runs [call] inside a background zone so transient 401/403/5xx failures
  /// never log out or navigate away from active foreground screens.
  Future<dynamic> callBackground(
    String path, {
    String method = 'GET',
    Json? data,
    Json? query,
    bool auth = true,
    Options? options,
    CancelToken? cancelToken,
  }) => runZoned(
    () => call(
      path,
      method: method,
      data: data,
      query: query,
      auth: auth,
      options: options,
      cancelToken: cancelToken,
    ),
    zoneValues: {_backgroundZoneKey: true},
  );

  Future<dynamic> call(
    String path, {
    String method = 'GET',
    Json? data,
    Json? query,
    bool auth = true,
    Options? options,
    CancelToken? cancelToken,
  }) async {
    final background = _isBackgroundCall;
    if (path.startsWith('/') || path.contains('..') || path.contains('://')) {
      throw FormatException(tr('Invalid API path.'));
    }
    if (auth && customer && !path.startsWith('flutter/v1/customer/')) {
      throw FormatException(tr('This action is only available to staff.'));
    }
    final current = epoch, origin = server, bearer = _tokens['access_token'];
    Future<Response<dynamic>> send() => dio.request<dynamic>(
      _apiUrl(origin, path),
      data: options?.contentType == 'multipart/form-data' && data != null
          ? FormData.fromMap({
              for (final entry in data.entries)
                entry.key: entry.value is MultipartFile
                    ? (entry.value as MultipartFile).clone()
                    : entry.value,
            })
          : data,
      queryParameters: query,
      cancelToken: cancelToken,
      options: (options ?? Options()).copyWith(
        method: method,
        headers: {
          ...?options?.headers,
          if (languageCode case final String language)
            'Accept-Language': language.replaceAll('_', '-'),
          if (auth) 'Authorization': 'Bearer ${_tokens['access_token']}',
        },
      ),
    );
    try {
      final result = await send();
      if (current != epoch) throw StateError('Session changed');
      return result.data;
    } on DioException catch (e) {
      if (current != epoch) rethrow;
      final status = e.response?.statusCode, body = e.response?.data;
      if (!background &&
          status == 403 &&
          body is Map &&
          body['code'] == 'license_inactive') {
        move(Stage.inactive);
        rethrow;
      }
      if (!background &&
          status == 403 &&
          !customer &&
          (path == 'flutter/v1/bootstrap' ||
              path.startsWith('flutter/v1/auth/')) &&
          !(path == 'flutter/v1/auth/login' &&
              data?['account_type'] == 'customer') &&
          !(path == 'flutter/v1/auth/two-factor' && _customerChallenge)) {
        move(Stage.denied);
        rethrow;
      }
      if (status != 401 || !auth) rethrow;
      if (bearer == _tokens['access_token']) {
        _refresh ??= _rotate(current).whenComplete(() => _refresh = null);
        await _refresh;
      }
      if (current != epoch) throw StateError('Session changed');
      final result = await send();
      if (current != epoch) throw StateError('Session changed');
      return result.data;
    }
  }

  Future<void> _rotate(int current) async {
    final background = _isBackgroundCall;
    try {
      final pair = await call(
        'flutter/v1/auth/refresh',
        auth: false,
        method: 'POST',
        data: {'refresh_token': _tokens['refresh_token']},
      );
      if (epoch != current) return;
      _tokens = pair as Json;
      await _persist();
    } on DioException catch (e) {
      if (!background && epoch == current && e.response?.statusCode == 401) {
        await clear();
        move(Stage.login);
      }
      rethrow;
    }
  }

  bool _customerChallenge = false;

  Future<void> login(
    String email,
    String password, {
    bool asCustomer = false,
    Future<void> Function()? onAccepted,
  }) async {
    final result =
        await call(
              'flutter/v1/auth/login',
              method: 'POST',
              auth: false,
              data: {
                'email': email.trim(),
                'password': password,
                'device': defaultTargetPlatform.name,
                if (asCustomer) 'account_type': 'customer',
              },
            )
            as Json;
    await onAccepted?.call();
    _customerChallenge = asCustomer && result['two_factor_required'] == true;
    if (result['two_factor_required'] == true) {
      challenge = result['challenge'] as String;
      move(Stage.challenge);
      return;
    }
    await _accept(result);
  }

  Future<void> verify(String value, bool recovery) async {
    try {
      final result = await call(
        'flutter/v1/auth/two-factor',
        method: 'POST',
        auth: false,
        data: {
          'challenge': challenge,
          (recovery ? 'recovery_code' : 'code'): value.trim(),
        },
      );
      await _accept(result as Json);
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) {
        challenge = '';
        move(Stage.login);
        throw FormatException(tr('Verification expired. Sign in again.'));
      }
      rethrow;
    }
  }

  Future<void> _accept(Json pair) async {
    epoch++;
    _tokens = pair;
    if (customer) biometric = false;
    challenge = '';
    _cacheKey = await DeviceCache.newKey();
    cache = await openCache(_cacheKey);
    await cache!.clear();
    await _persist();
    await resume();
  }

  Future<void> _persist() async {
    final ttl = _tokens['expires_in'];
    if (ttl is int && ttl > 0 && !_tokens.containsKey('access_expires_at')) {
      _tokens['access_expires_at'] =
          DateTime.now().millisecondsSinceEpoch + ttl * 1000;
    }
    if (remember) {
      await vault.write(
        key: 'session',
        value: jsonEncode({
          'server': server,
          'tokens': _tokens,
          'cache_key': _cacheKey,
          'biometric': biometric,
        }),
      );
    } else {
      await vault.delete(key: 'session');
    }
  }

  int? _accessExpiry() {
    final stored = _tokens['access_expires_at'];
    if (stored is int) return stored;
    final token = _tokens['access_token'];
    if (token is! String) return null;
    final parts = token.split('.');
    if (parts.length != 3) return null;
    try {
      // Older installs did not persist expires_in. Read the JWT timestamp
      // only to rule out an expired token during offline restore.
      final payload = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      );
      final expires = payload is Map ? payload['exp'] : null;
      return expires is int ? expires * 1000 : null;
    } on FormatException {
      return null;
    }
  }

  Future<void> resume({bool starting = false}) async {
    final current = epoch;
    final activeCache = cache ?? await openCache(_cacheKey);
    if (current != epoch) return;
    cache = activeCache;
    final cancel = starting ? CancelToken() : null;
    Json? fresh;
    try {
      final request = call(
        customer ? 'flutter/v1/customer/bootstrap' : 'flutter/v1/bootstrap',
        cancelToken: cancel,
      );
      fresh =
          (starting
                  ? await request.timeout(const Duration(seconds: 4))
                  : await request)
              as Json;
    } catch (e) {
      if (e is TimeoutException) cancel?.cancel();
      if (current != epoch) return;
      if (!isOffline(e) && e is! TimeoutException) rethrow;
      final expiresAt = _accessExpiry();
      if (expiresAt != null &&
          DateTime.now().millisecondsSinceEpoch >= expiresAt) {
        await clear();
        move(Stage.login);
        return;
      }
      final previous = await activeCache.read('bootstrap');
      if (current != epoch) return;
      if (previous is! Json) rethrow;
      bootstrap = previous;
      final cachedNav = await activeCache.read(
        localizedCacheKey('mobile_parity_nav'),
      );
      if (current != epoch) return;
      if (cachedNav is Map) {
        _navManifest = Map<String, dynamic>.from(cachedNav);
      }
      _invalidateVisibility();
      offline = true;
    }
    if (current != epoch) return;
    if (fresh != null) {
      bootstrap = fresh;
      _invalidateVisibility();
      _inventorySuppressed = false;
      offline = false;
      unawaited(activeCache.put('bootstrap', fresh).catchError((Object _) {}));
    }
    final locale = bootstrap['locale']?.toString();
    if (locale != null && locale != _workspaceLanguage) {
      _workspaceLanguage = locale;
      unawaited(
        vault
            .write(key: 'mobile_locale:$server', value: locale)
            .catchError((Object _) {}),
      );
    }
    brand = {..._validBrand(bootstrap), ...brand};
    AppDateTimeFormatter.configure(
      dateFormat: bootstrap['date_format']?.toString(),
      timeFormat: bootstrap['time_format']?.toString(),
    );
    if (brightness == null && accentOverride == null) {
      final serverAppearance = bootstrap['appearance'];
      if (serverAppearance is Map) {
        final mode = serverAppearance['theme_mode']?.toString();
        if (mode == 'dark') brightness = Brightness.dark;
        if (mode == 'light') brightness = Brightness.light;
        final accent = serverAppearance['accent']?.toString() ?? '';
        if (accent.isNotEmpty) accentOverride = accent;
      }
    }
    if (feature('task_timers') && !offline && taskTimer == null) {
      unawaited(hydrateRunningTimer(current));
    }
    if (!customer) {
      unawaited(refreshBiometricState());
      unawaited(CoreSettingsRepository.instance.refresh(this));
    }
    move(Stage.ready);
  }

  Future<void> hydrateRunningTimer([int? expectedEpoch]) async {
    final targetEpoch = expectedEpoch ?? epoch;
    try {
      final res = await callBackground('mobile/tasks/running-timer');
      if (targetEpoch != epoch || stage != Stage.ready) return;
      if (res is Map && res['running'] == true && res['timer'] is Map) {
        final timer = Map<String, dynamic>.from(res['timer'] as Map);
        taskTimer = {
          ...timer,
          'title': timer['task_name'] ?? timer['title'] ?? tr('Task'),
        };
        notifyListeners();
      }
    } catch (_) {
      // Running timer hydration is best-effort.
    }
  }

  Future<void> retry() async {
    if (_tokens.isEmpty) {
      await connect(server);
      return;
    }
    if (biometric && stage != Stage.ready) {
      move(Stage.locked);
      return;
    }
    await resume();
  }

  Future<void> logout() async {
    final preservedBiometric = biometric;
    try {
      if (_tokens.isNotEmpty) {
        if (!customer) {
          await call(
            'flutter/v1/devices',
            method: 'DELETE',
          ).catchError((Object _) {});
        }
        await call(
          customer ? 'flutter/v1/customer/logout' : 'flutter/v1/auth/logout',
          method: 'POST',
        );
      }
    } finally {
      CoreSettingsRepository.instance.clear();
      unawaited(biometricService.clearWebViewCookies());
      await clear(preserveBiometricState: preservedBiometric);
      await refreshBiometricState();
      move(Stage.login);
    }
  }

  Future<void> clear({bool preserveBiometricState = false}) async {
    epoch++;
    _tokens = {};
    bootstrap = {};
    _navManifest = null;
    _invalidateVisibility();
    _inventorySuppressed = false;
    taskTimer = null;
    taskAttention = 0;
    challenge = '';
    askPush = false;
    appLocked = false;
    _backgroundedAt = null;
    if (!preserveBiometricState) biometric = false;
    offline = false;
    final previousCache = cache;
    cache = null;
    _cacheKey = '';
    AppDateTimeFormatter.configure(dateFormat: 'd MMM yyyy', timeFormat: 'H:i');
    await vault.delete(key: 'session');
    await previousCache?.clear();
  }
}
