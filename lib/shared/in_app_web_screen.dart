import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/navigation.dart';
import '../core/session.dart';
import 'app_link_opener.dart';
import 'widgets.dart';
import '../i18n/app_strings.dart';

/// Abstraction over the embedded native WebView controller so widget tests can
/// inspect navigations and simulate events without real Android/iOS views.
abstract class InAppWebController {
  Future<void> loadUrl(String url, {Map<String, String>? headers});
  Future<void> reload();
  Future<bool> goBack();
  Future<bool> canGoBack();
  Future<void> setAllowedHost(String host, {required bool authenticated});
  void dispose();
}

typedef InAppWebViewWidgetBuilder =
    Widget Function({
      required String initialUrl,
      required String allowedHost,
      required bool authenticated,
      required void Function(InAppWebController controller) onCreated,
      required void Function(double progress) onProgress,
      required void Function(String title) onTitleChanged,
      required void Function(String url) onPageStarted,
      required void Function(String url) onPageFinished,
      required void Function(String description) onError,
      required void Function() onSessionExpired,
      required void Function(String url) onBlockedHost,
      required void Function(String url) onOsScheme,
    });

class _PlatformWebController implements InAppWebController {
  _PlatformWebController(
    int viewId, {
    required this.onProgress,
    required this.onTitleChanged,
    required this.onPageStarted,
    required this.onPageFinished,
    required this.onError,
    required this.onSessionExpired,
    required this.onBlockedHost,
    required this.onOsScheme,
  }) : _channel = MethodChannel('zoomcrm/webview_$viewId') {
    _channel.setMethodCallHandler(_handle);
  }

  final MethodChannel _channel;
  final void Function(double) onProgress;
  final void Function(String) onTitleChanged;
  final void Function(String) onPageStarted;
  final void Function(String) onPageFinished;
  final void Function(String) onError;
  final void Function() onSessionExpired;
  final void Function(String) onBlockedHost;
  final void Function(String) onOsScheme;

  Future<dynamic> _handle(MethodCall call) async {
    final args = call.arguments is Map ? call.arguments as Map : const {};
    switch (call.method) {
      case 'onProgress':
        final p = (args['progress'] as num?)?.toDouble() ?? 0.0;
        onProgress(p.clamp(0.0, 1.0));
      case 'onTitleChanged':
        final t = args['title']?.toString().trim() ?? '';
        if (t.isNotEmpty) onTitleChanged(t);
      case 'onPageStarted':
        onPageStarted(args['url']?.toString() ?? '');
      case 'onPageFinished':
        onPageFinished(args['url']?.toString() ?? '');
      case 'onWebError':
        onError(args['description']?.toString() ?? 'Could not load page.');
      case 'onSessionExpired':
        onSessionExpired();
      case 'onBlockedNavigation':
        final u = args['url']?.toString() ?? '';
        if (u.isNotEmpty) onBlockedHost(u);
      case 'onOsScheme':
        final u = args['url']?.toString() ?? '';
        if (u.isNotEmpty) onOsScheme(u);
    }
  }

  @override
  Future<void> loadUrl(String url, {Map<String, String>? headers}) =>
      _channel.invokeMethod<void>('loadUrl', {'url': url, 'headers': ?headers});

  @override
  Future<void> reload() => _channel.invokeMethod<void>('reload');

  @override
  Future<bool> goBack() async =>
      await _channel.invokeMethod<bool>('goBack') ?? false;

  @override
  Future<bool> canGoBack() async =>
      await _channel.invokeMethod<bool>('canGoBack') ?? false;

  @override
  Future<void> setAllowedHost(String host, {required bool authenticated}) =>
      _channel.invokeMethod<void>('setAllowedHost', {
        'host': host,
        'authenticated': authenticated,
      });

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
  }
}

/// Embedded in-app WebView screen used for all CRM web pages and external links.
class InAppWebScreen extends StatefulWidget {
  const InAppWebScreen({
    required this.session,
    required this.targetPathOrUrl,
    this.title,
    this.authenticated = true,
    this.allowedHost,
    super.key,
  });

  final Session session;
  final String targetPathOrUrl;
  final String? title;
  final bool authenticated;
  final String? allowedHost;

  @visibleForTesting
  static InAppWebViewWidgetBuilder? debugViewBuilder;

  @override
  State<InAppWebScreen> createState() => _InAppWebScreenState();
}

class _InAppWebScreenState extends State<InAppWebScreen> {
  InAppWebController? _controller;
  VoidCallback? _releaseBottomNav;
  String? _resolvedInitialUrl;
  String _title = '';
  double _progress = 0;
  bool _loading = true;
  bool _issuingSession = false;
  bool _retriedExpiredSession = false;
  String? _error;

  String get _effectiveAllowedHost {
    if (widget.allowedHost != null && widget.allowedHost!.trim().isNotEmpty) {
      return widget.allowedHost!.trim().toLowerCase();
    }
    if (widget.authenticated) {
      return Uri.tryParse(widget.session.server)?.host.toLowerCase() ?? '';
    }
    return Uri.tryParse(widget.targetPathOrUrl)?.host.toLowerCase() ?? '';
  }

  @override
  void initState() {
    super.initState();
    _title = widget.title?.trim().isNotEmpty == true
        ? widget.title!.trim()
        : (widget.authenticated ? widget.session.name : 'Web Browser');
    _releaseBottomNav = bottomNavVisibility.acquire();
    unawaited(_prepareInitialUrl());
  }

  @override
  void dispose() {
    _releaseBottomNav?.call();
    _controller?.dispose();
    super.dispose();
  }

  String _relativeTargetPath() {
    final trimmed = widget.targetPathOrUrl.trim();
    if (trimmed.startsWith('/')) return trimmed;
    final parsed = Uri.tryParse(trimmed);
    final server = Uri.tryParse(widget.session.server);
    if (parsed != null && server != null && parsed.host == server.host) {
      return parsed.hasQuery ? '${parsed.path}?${parsed.query}' : parsed.path;
    }
    return '/admin';
  }

  Future<void> _prepareInitialUrl({bool forceReissue = false}) async {
    setState(() {
      _loading = true;
      _error = null;
      if (forceReissue) _issuingSession = true;
    });
    try {
      String url;
      if (widget.authenticated) {
        final ssoUrl = await widget.session.issueWebViewUrl(
          _relativeTargetPath(),
        );
        url = ssoUrl;
      } else {
        final parsed = Uri.tryParse(widget.targetPathOrUrl.trim());
        if (parsed != null &&
            !parsed.hasScheme &&
            widget.session.server.isNotEmpty) {
          url = Uri.parse(widget.session.server).resolveUri(parsed).toString();
        } else {
          url = widget.targetPathOrUrl.trim();
        }
      }
      final uri = Uri.tryParse(url);
      if (uri == null || uri.scheme.toLowerCase() != 'https') {
        throw FormatException(tr('Only HTTPS web pages can open in-app.'));
      }
      if (!mounted) return;
      setState(() {
        _resolvedInitialUrl = url;
        _issuingSession = false;
      });
      if (forceReissue && _controller != null) {
        await _controller!.loadUrl(url);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _issuingSession = false;
        _error = errorText(e);
      });
    }
  }

  Future<void> _handleSessionExpired() async {
    if (!widget.authenticated) return;
    if (_retriedExpiredSession) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = tr('Your web session expired. Tap Retry to sign in again.');
        });
      }
      return;
    }
    _retriedExpiredSession = true;
    await _prepareInitialUrl(forceReissue: true);
  }

  Future<void> _handleBlockedHost(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || !mounted) return;
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'https') {
      return;
    }
    await AppLinkOpener.openExternalUrl(context, uri);
  }

  Future<void> _handleOsScheme(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || !mounted) return;
    await AppLinkOpener.openOsScheme(context, uri);
  }

  Future<void> _handleBackNavigation() async {
    if (_controller != null && await _controller!.canGoBack()) {
      final navigated = await _controller!.goBack();
      if (navigated) return;
    }
    if (mounted) Navigator.of(context).pop(true);
  }

  Widget _buildWebView() {
    final initialUrl = _resolvedInitialUrl!;
    final host = _effectiveAllowedHost;
    final debugBuilder = InAppWebScreen.debugViewBuilder;
    if (debugBuilder != null) {
      return debugBuilder(
        initialUrl: initialUrl,
        allowedHost: host,
        authenticated: widget.authenticated,
        onCreated: (c) => _controller = c,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
        onTitleChanged: (t) {
          if (mounted &&
              (widget.title == null || widget.title!.trim().isEmpty)) {
            setState(() => _title = t);
          }
        },
        onPageStarted: (_) {
          if (mounted) {
            setState(() {
              _loading = true;
              _error = null;
            });
          }
        },
        onPageFinished: (_) {
          if (mounted) {
            setState(() {
              _loading = false;
              _progress = 1;
            });
          }
        },
        onError: (msg) {
          if (mounted) {
            setState(() {
              _loading = false;
              _error = msg;
            });
          }
        },
        onSessionExpired: _handleSessionExpired,
        onBlockedHost: _handleBlockedHost,
        onOsScheme: _handleOsScheme,
      );
    }

    final creationParams = <String, dynamic>{
      'initialUrl': initialUrl,
      'allowedHost': host,
      'authenticated': widget.authenticated,
    };

    void onViewCreated(int viewId) {
      _controller = _PlatformWebController(
        viewId,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
        onTitleChanged: (t) {
          if (mounted &&
              (widget.title == null || widget.title!.trim().isEmpty)) {
            setState(() => _title = t);
          }
        },
        onPageStarted: (_) {
          if (mounted) {
            setState(() {
              _loading = true;
              _error = null;
            });
          }
        },
        onPageFinished: (_) {
          if (mounted) {
            setState(() {
              _loading = false;
              _progress = 1;
            });
          }
        },
        onError: (msg) {
          if (mounted) {
            setState(() {
              _loading = false;
              _error = msg;
            });
          }
        },
        onSessionExpired: _handleSessionExpired,
        onBlockedHost: _handleBlockedHost,
        onOsScheme: _handleOsScheme,
      );
    }

    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return UiKitView(
        viewType: 'zoomcrm/webview',
        creationParams: creationParams,
        creationParamsCodec: const StandardMessageCodec(),
        onPlatformViewCreated: onViewCreated,
      );
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      return AndroidView(
        viewType: 'zoomcrm/webview',
        creationParams: creationParams,
        creationParamsCodec: const StandardMessageCodec(),
        onPlatformViewCreated: onViewCreated,
      );
    }
    return StatePanel(
      tr('Web view unavailable'),
      message: tr(
        'Embedded web views are supported on Android and iOS devices.',
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) unawaited(_handleBackNavigation());
    },
    child: Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: tr('Back'),
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: _handleBackNavigation,
        ),
        title: Text(_title, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: tr('Reload'),
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _issuingSession
                ? null
                : () {
                    if (_error != null || _resolvedInitialUrl == null) {
                      _retriedExpiredSession = false;
                      unawaited(_prepareInitialUrl(forceReissue: true));
                    } else {
                      unawaited(_controller?.reload());
                    }
                  },
          ),
          IconButton(
            tooltip: tr('Close'),
            icon: const Icon(Icons.close_rounded),
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
        bottom: _loading
            ? PreferredSize(
                preferredSize: const Size.fromHeight(3),
                child: LinearProgressIndicator(
                  value: _progress > 0 && _progress < 1 ? _progress : null,
                ),
              )
            : null,
      ),
      body: SafeArea(
        child: _error != null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 12,
                    children: [
                      const Icon(Icons.wifi_off_rounded, size: 42),
                      Text(
                        tr('Could not open page'),
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      Text(_error!, textAlign: TextAlign.center),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        spacing: 10,
                        children: [
                          FilledButton.icon(
                            onPressed: () {
                              _retriedExpiredSession = false;
                              unawaited(_prepareInitialUrl(forceReissue: true));
                            },
                            icon: const Icon(Icons.refresh_rounded),
                            label: Text(tr('Retry')),
                          ),
                          OutlinedButton(
                            onPressed: () => Navigator.of(context).pop(false),
                            child: Text(tr('Go back')),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              )
            : _resolvedInitialUrl == null
            ? const Center(child: CircularProgressIndicator())
            : _buildWebView(),
      ),
    ),
  );
}
