import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import '../core/session.dart';
import '../i18n/app_strings.dart';
part 'repository.g.dart';

@Riverpod(keepAlive: true)
Session mobileSession(Ref ref) => Session();

abstract interface class AppRepository {
  Stream<dynamic> watch(String path, {Json? query});
}

class CrmRepository implements AppRepository {
  CrmRepository(this.session);
  final Session session;
  String key(String path, Json? query) =>
      session.localizedCacheKey('$path?${jsonEncode(query ?? {})}');
  Future<dynamic> overlay(dynamic cache, String path, dynamic value) async {
    if (value is! Map || !path.startsWith('resources/')) return value;
    final jobs = (await cache?.read('outbox') as List?) ?? [];
    if (value['data'] is List) {
      return {
        ...Json.from(value),
        'data': <Json>[
          for (final row in value['data'])
            if (row is Map)
              {
                ...Json.from(row),
                for (final job in jobs)
                  if (job['path'] == '$path/${row['id']}')
                    ...Json.from(job['data'] as Map),
              },
        ],
      };
    }
    return {
      ...Json.from(value),
      for (final job in jobs)
        if (job['path'] == path) ...Json.from(job['data'] as Map),
    };
  }

  @override
  Stream<dynamic> watch(
    String path, {
    Json? query,
    bool refresh = false,
    bool background = false,
  }) async* {
    final cache = session.cache,
        epoch = session.epoch,
        address = key(path, query),
        language = session.languageCode;
    final saved = await cache?.read(address);
    if (session.epoch != epoch || session.languageCode != language) return;
    if (!refresh && saved != null) yield await overlay(cache, path, saved);
    try {
      final fresh = background
          ? await session.callBackground(path, query: query)
          : await session.call(path, query: query);
      if (session.epoch != epoch || session.languageCode != language) return;
      await cache?.put(address, fresh);
      if (session.offline) {
        session.offline = false;
        session.notifyNetwork();
      }
      yield await overlay(cache, path, fresh);
    } catch (e) {
      if (!isOffline(e)) {
        await cache?.put(address, null);
        rethrow;
      }
      session.offline = true;
      session.notifyNetwork();
      if (saved == null) rethrow;
      if (refresh) yield await overlay(cache, path, saved);
    }
  }
}

class GenericResourceRepository {
  GenericResourceRepository(this.api, this.name);
  final CrmRepository api;
  final String name;
  String get path => 'resources/${Uri.encodeComponent(name)}';
  Stream<dynamic> list(int page, String search) => api.watch(
    path,
    query: {
      'page': page,
      'per_page': 25,
      if (search.isNotEmpty) 'search': search,
    },
  );
  Stream<dynamic> detail(String id) =>
      api.watch('$path/${Uri.encodeComponent(id)}');
  Future<List<Json>> fields(bool edit, {bool refresh = false}) async {
    final view = edit ? 'update' : 'create';
    final query = {'view': view};
    final cache = api.session.cache;
    final address = api.key('$path/fields', query);
    if (!refresh && cache != null) {
      final cached = await cache.read(address);
      if (cached is List) {
        unawaited(
          api
              .watch(
                '$path/fields',
                query: query,
                refresh: true,
                background: true,
              )
              .drain<void>()
              .catchError((Object _) {}),
        );
        return cached.whereType<Map>().map(Json.from).toList();
      }
    }
    final fresh = await api.watch('$path/fields', query: query).last;
    return (fresh as List).whereType<Map>().map(Json.from).toList();
  }

  static Future<void> prefetchCreateSchemas(
    CrmRepository api,
    Iterable<String> resources,
  ) async {
    final session = api.session;
    if (session.isDisposed ||
        session.cache == null ||
        session.stage != Stage.ready ||
        session.offline) {
      return;
    }
    final epoch = session.epoch;
    await Future.wait([
      for (final res in resources)
        Future<void>(() async {
          if (session.epoch != epoch) return;
          final repo = GenericResourceRepository(api, res);
          final addr = api.key('${repo.path}/fields', const {'view': 'create'});
          final existing = await session.cache?.read(addr);
          if (existing is List && existing.isNotEmpty) return;
          await api
              .watch(
                '${repo.path}/fields',
                query: const {'view': 'create'},
                background: true,
              )
              .drain<void>();
        }).catchError((Object _) {}),
    ]);
  }

  Future<String?> save(Json data, {String? id, bool force = false}) {
    final s = api.session, cache = s.cache, epoch = s.epoch;
    return serialized(s, () async {
      if (epoch != s.epoch) throw StateError('Session changed');
      if (id == null) {
        final created = await guardedWrite(s, path, data, force: force);
        if (const {'invoices', 'deals', 'tasks'}.contains(name)) {
          s.invalidateReports();
        }
        s.invalidateResources(name);
        return created is Map ? created['id']?.toString() : null;
      }
      final target = '$path/${Uri.encodeComponent(id)}';
      if (cache == null) {
        await s.call(target, method: 'PATCH', data: data);
        if (const {'invoices', 'deals', 'tasks'}.contains(name)) {
          s.invalidateReports();
        }
        s.invalidateResources(name);
        return id;
      }
      final jobs = List<Json>.from(
        (await cache.read('outbox') as List? ?? []).cast<Json>(),
      );
      if (jobs.isEmpty) {
        try {
          final updated = await s.call(target, method: 'PATCH', data: data);
          await cache.put(api.key(target, null), updated);
          if (const {'invoices', 'deals', 'tasks'}.contains(name)) {
            s.invalidateReports();
          }
          s.invalidateResources(name);
          return id;
        } on DioException catch (e) {
          if (!isOffline(e)) rethrow;
        }
      }
      jobs.add({'path': target, 'data': data});
      await cache.put('outbox', jobs);
      s.offline = true;
      s.notifyNetwork();
      return id;
    });
  }
}

final _tails = Expando<Future<void>>();
Future<T> serialized<T>(Session s, Future<T> Function() work) {
  final result = (_tails[s] ?? Future<void>.value()).then((_) => work());
  _tails[s] = result.then<void>((_) {}, onError: (Object e, StackTrace st) {});
  return result;
}

// Keep the receipt through a process restart when the server outcome is unknown.
Future<dynamic> guardedWrite(
  Session session,
  String path,
  Json body, {
  bool force = false,
}) async {
  final cache = session.cache;
  if (cache == null) {
    return session.call(path, method: 'POST', data: body);
  }
  final key = 'reconcile/$path';
  if (!force && await cache.read(key) != null) {
    throw FormatException(tr('Check the server record before trying again.'));
  }
  await cache.put(key, true);
  final dynamic result;
  try {
    result = await session.call(path, method: 'POST', data: body);
  } on DioException catch (e) {
    final status = e.response?.statusCode;
    if (e.type == DioExceptionType.connectionError ||
        e.type == DioExceptionType.connectionTimeout ||
        (status != null && (status < 500 || status == 500))) {
      await cache.put(key, null);
      rethrow;
    }
    throw FormatException(
      tr(
        'The server outcome is unknown. Check the record before trying again.',
      ),
    );
  }
  await cache.put(key, null);
  return result;
}

Future<List<String>> syncEdits(CrmRepository api) {
  final s = api.session, cache = s.cache!, epoch = s.epoch;
  return serialized(s, () async {
    final failures = <String>[];
    final jobs = List<Json>.from(
      (await cache.read('outbox') as List? ?? []).cast<Json>(),
    );
    while (jobs.isNotEmpty) {
      if (epoch != s.epoch || s.stage != Stage.ready) {
        throw StateError('Session changed');
      }
      final job = jobs.first, path = job['path'] as String;
      try {
        final updated = await s.call(
          path,
          method: 'PATCH',
          data: job['data'] as Json,
        );
        await cache.put(api.key(path, null), updated);
      } on DioException catch (e) {
        if (![403, 404, 409, 422].contains(e.response?.statusCode) ||
            s.stage != Stage.ready) {
          rethrow;
        }
        if (job.containsKey('before')) {
          await cache.put(api.key(path, null), job['before']);
        }
        failures.add(path);
      }
      jobs.removeAt(0);
      await cache.put('outbox', jobs);
    }
    return failures;
  });
}
