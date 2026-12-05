import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import '../data/cache.dart';
import '../data/models.dart';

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
    throw const FormatException('Enter an HTTPS CRM address.');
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
      return 'Cannot reach the server. Check your connection.';
    }
    if (body is Map && body['message'] is String) {
      return body['message'] as String;
    }
    return 'Request failed (${error.response?.statusCode ?? 'network'}).';
  }
  if (error is FormatException) return error.message;
  return 'The request could not be completed.';
}

class Session extends ChangeNotifier {
  Session({
    FlutterSecureStorage? storage,
    this.authenticate,
    Future<DeviceCache> Function(String)? openCache,
  }) : vault = storage ?? const FlutterSecureStorage(),
       openCache = openCache ?? DeviceCache.open;
  final FlutterSecureStorage vault;
  final Future<bool> Function(String)? authenticate;
  final Future<DeviceCache> Function(String) openCache;
  Future<bool> biometricCheck(String reason) =>
      authenticate?.call(reason) ??
      LocalAuthentication().authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(biometricOnly: true),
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
  bool remember = true, biometric = false, offline = false, askPush = false;
  String _cacheKey = '';
  DeviceCache? cache;
  Future<void>? _refresh;
  Future<void>? _inventoryRefresh;
  bool _inventorySuppressed = false;
  int epoch = 0;
  List<MenuEntry> get menu => (bootstrap['menu'] as List? ?? [])
      .map((x) => MenuEntry.fromJson(x as Json))
      .where((entry) => entry.name != 'inventory' || inventoryAvailable)
      .toList();
  Json? taskTimer;
  void trackTask(Json? timer) {
    taskTimer = timer;
    notifyListeners();
  }

  Brightness? brightness;
  String? accentOverride;

  void appearance({Brightness? mode, String? accent}) {
    if (mode != null) brightness = mode;
    if (accent != null) accentOverride = accent.isEmpty ? null : accent;
    notifyListeners();
  }

  void showPushPrompt() {
    askPush = true;
    notifyListeners();
  }

  void dismissPushPrompt() {
    askPush = false;
    notifyListeners();
  }

  bool feature(String key) => bootstrap['features']?[key] == true;
  bool get inventoryAvailable =>
      !offline && !_inventorySuppressed && feature('inventory');

  void hideInventory() {
    if (!inventoryAvailable) return;
    _inventorySuppressed = true;
    notifyListeners();
  }

  Future<void> refreshInventoryAvailability() {
    return _inventoryRefresh ??= _loadInventoryAvailability().whenComplete(() {
      _inventoryRefresh = null;
    });
  }

  Future<void> _loadInventoryAvailability() async {
    if (stage != Stage.ready) return;
    final previous = epoch;
    final visible = inventoryAvailable;
    try {
      final fresh = await call('flutter/v1/bootstrap') as Json;
      if (epoch != previous || stage != Stage.ready) return;
      bootstrap = fresh;
      offline = false;
      _inventorySuppressed = false;
      if (visible != inventoryAvailable) notifyListeners();
    } catch (_) {
      if (epoch == previous) hideInventory();
    }
  }

  String get name =>
      (brand['app_name'] as String?) ??
      (brand['name'] as String?) ??
      'Workspace';
  String get tagline =>
      (brand['tagline'] as String?)?.trim() ?? 'Connect to your workspace';
  Uri? get logo {
    final value = brand['logo_url'];
    if (value is! String || value.isEmpty || server.isEmpty) return null;
    final parsed = Uri.parse('$server/').resolve(value);
    return parsed.scheme == 'https' && parsed.host.isNotEmpty ? parsed : null;
  }

  String _brandKey(String base) => 'mobile_brand:$base';

  bool hasCachedBrand = false;

  Future<void> _loadCachedBrand(String base) async {
    try {
      final raw = await vault.read(key: _brandKey(base));
      if (raw != null && server == base) {
        brand = jsonDecode(raw) as Json;
        hasCachedBrand = brand['app_name'] is String || brand['name'] is String;
        notifyListeners();
      }
    } catch (_) {
      // An invalid or inaccessible cache can be replaced by the fresh config.
    }
  }

  Future<void> _saveBrand(String base, Json config) async {
    if (server != base) return;
    brand = config;
    notifyListeners();
    try {
      await vault.write(key: _brandKey(base), value: jsonEncode(config));
    } catch (_) {
      // Keep the current session usable when secure storage is unavailable.
    }
  }

  Future<void> _refreshBrand(String base) async {
    try {
      final result = await dio.get<Json>(
        _apiUrl(base, 'flutter/v1/mobile/config'),
      );
      final data = result.data;
      if (data != null && data['app_name'] is String) {
        await _saveBrand(base, {
          ...brand,
          ...data,
          'accent': data['primary_color'],
        });
      }
    } on DioException catch (error) {
      if (error.response?.statusCode == 404) {
        try {
          await _saveBrand(base, await discover(base));
        } catch (_) {
          // Older servers use the legacy public discovery endpoint.
        }
      }
    }
  }

  void notifyNetwork() => notifyListeners();
  void move(Stage next) {
    stage = next;
    notifyListeners();
  }

  int taskAttention = 0;

  void updateTaskAttention(int value) {
    if (taskAttention == value) return;
    taskAttention = value;
    notifyListeners();
  }

  bool startupVisible = true;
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
    startupVisible = false;
    notifyListeners();
  }

  Future<void> changeStartupServer() async {
    _startupAttempt++;
    await clear();
    move(Stage.connect);
    finishStartup();
  }

  Future<void> restartStartup() async {
    _startupAttempt++;
    startupDone = false;
    startupConfigChecked = false;
    startupSessionChecked = false;
    startupDashboardChecked = false;
    await clear();
    move(Stage.splash);
    await restore();
  }

  Future<void> _checkStartupConfig(String origin, int attempt) async {
    await _refreshBrand(
      origin,
    ).timeout(const Duration(milliseconds: 1500), onTimeout: () {});
    if (server == origin && startupVisible && attempt == _startupAttempt) {
      startupConfigChecked = true;
      notifyListeners();
    }
  }

  Future<void> _prefetchStartupDashboard(int current) async {
    startupSessionChecked = true;
    notifyListeners();
    try {
      if (!offline && feature('dashboard')) {
        const query = {'section': 'revenue', 'period': 'month'};
        final data = await call('flutter/v1/dashboard', query: query);
        if (epoch == current) {
          await cache?.put('flutter/v1/dashboard?${jsonEncode(query)}', data);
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
    final current = epoch;
    Future<void>? configCheck;
    try {
      server =
          await vault.read(key: 'server') ??
          const String.fromEnvironment('SERVER_URL');
      if (server.isEmpty) {
        move(Stage.connect);
        return;
      }
      server = serverUri(server).toString();
      final origin = server;
      await _loadCachedBrand(origin);
      if (attempt != _startupAttempt ||
          server != origin ||
          stage != Stage.splash) {
        return;
      }
      configCheck = _checkStartupConfig(origin, attempt);
      final raw = await vault.read(key: 'session');
      if (attempt != _startupAttempt ||
          server != origin ||
          stage != Stage.splash) {
        return;
      }
      if (raw != null) {
        final data = jsonDecode(raw) as Json;
        if (data['server'] == server) {
          _tokens = data['tokens'] as Json;
          _cacheKey = data['cache_key'] as String;
          biometric = data['biometric'] == true;
          remember = true;
          if (biometric) {
            move(Stage.locked);
            return;
          }
          notifyListeners();
          await resume();
          if (epoch == current && stage == Stage.ready) {
            await _prefetchStartupDashboard(current);
          }
          return;
        }
      }
      move(Stage.login);
    } catch (e) {
      issue = errorText(e);
      if (attempt == _startupAttempt && stage == Stage.splash) {
        move(Stage.failure);
      }
    } finally {
      await configCheck;
      if (attempt == _startupAttempt && startupVisible) {
        startupConfigChecked = true;
        startupSessionChecked = true;
        startupDashboardChecked = true;
        startupDone = true;
        notifyListeners();
      }
    }
  }

  Future<void> unlock() async {
    if (await biometricCheck('Unlock your CRM workspace')) await resume();
  }

  Future<void> enableBiometric(bool value) async {
    if (value && !await biometricCheck('Enable biometric unlock')) return;
    biometric = value;
    await _persist();
    notifyListeners();
  }

  Future<Json> discover(String address) async {
    final base = serverUri(address).toString();
    final Response<Json> response;
    try {
      response = await dio.get<Json>(
        _apiUrl(base, 'flutter/v1/bootstrap/public'),
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        throw const FormatException(
          'Mobile connector unavailable. Check the CRM address and ask your '
          'administrator to enable FlutterAppConnector.',
        );
      }
      rethrow;
    }
    if (response.data?['api_version'] != 1) {
      throw const FormatException(
        'This server does not provide the mobile connector.',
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
    await _saveBrand(base, branding);
    await vault.write(key: 'server', value: server);
    await providers();
    unawaited(_refreshBrand(base));
  }

  Future<void> providers() async {
    await call('flutter/v1/auth/providers', auth: false);
    move(Stage.login);
  }

  Future<dynamic> call(
    String path, {
    String method = 'GET',
    Json? data,
    Json? query,
    bool auth = true,
    Options? options,
    CancelToken? cancelToken,
  }) async {
    if (path.startsWith('/') || path.contains('..') || path.contains('://')) {
      throw const FormatException('Invalid API path.');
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
      if (status == 403 && body is Map && body['code'] == 'license_inactive') {
        move(Stage.inactive);
        rethrow;
      }
      if (status == 403 &&
          (path == 'flutter/v1/bootstrap' ||
              path.startsWith('flutter/v1/auth/'))) {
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
      if (epoch == current && e.response?.statusCode == 401) {
        await clear();
        move(Stage.login);
      }
      rethrow;
    }
  }

  Future<void> login(
    String email,
    String password, {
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
              },
            )
            as Json;
    await onAccepted?.call();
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
        throw const FormatException('Verification expired. Sign in again.');
      }
      rethrow;
    }
  }

  Future<void> _accept(Json pair) async {
    epoch++;
    _tokens = pair;
    challenge = '';
    _cacheKey = await DeviceCache.newKey();
    cache = await openCache(_cacheKey);
    await cache!.clear();
    await _persist();
    await resume();
  }

  Future<void> _persist() async {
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

  Future<void> resume() async {
    cache ??= await openCache(_cacheKey);
    try {
      bootstrap = await call('flutter/v1/bootstrap') as Json;
      _inventorySuppressed = false;
      offline = false;
      await cache!.put('bootstrap', bootstrap);
    } catch (e) {
      if (!isOffline(e)) rethrow;
      final previous = await cache!.read('bootstrap');
      if (previous == null) rethrow;
      bootstrap = previous as Json;
      offline = true;
    }
    brand = {...bootstrap, ...brand};
    move(Stage.ready);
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
    try {
      if (_tokens.isNotEmpty) {
        await call('flutter/v1/auth/logout', method: 'POST');
      }
    } finally {
      await clear();
      move(Stage.login);
    }
  }

  Future<void> clear() async {
    epoch++;
    _tokens = {};
    bootstrap = {};
    _inventorySuppressed = false;
    taskTimer = null;
    taskAttention = 0;
    challenge = '';
    askPush = false;
    biometric = false;
    offline = false;
    await vault.delete(key: 'session');
    await cache?.clear();
    cache = null;
    _cacheKey = '';
  }
}
