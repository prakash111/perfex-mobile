import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/navigation.dart';
import '../core/session.dart';
import 'surfaces.dart';
import 'widgets.dart';
import '../i18n/app_strings.dart';

const MethodChannel _documentsChannel = MethodChannel('zoomcrm/documents');

enum InAppFileKind { pdf, image, text }

/// Native in-app viewer for PDFs, images, and text documents with Share, Save,
/// and Print actions — never leaves the Flutter app to launch external viewers.
class InAppFileViewerScreen extends StatefulWidget {
  const InAppFileViewerScreen({
    required this.title,
    required this.fileName,
    required this.mimeType,
    required this.bytes,
    super.key,
  });

  final String title;
  final String fileName;
  final String mimeType;
  final Uint8List bytes;

  static InAppFileKind detectKind(String fileName, String mimeType) {
    final mime = mimeType.toLowerCase();
    final name = fileName.toLowerCase();
    if (mime.contains('pdf') || name.endsWith('.pdf')) {
      return InAppFileKind.pdf;
    }
    if (mime.startsWith('image/') ||
        name.endsWith('.png') ||
        name.endsWith('.jpg') ||
        name.endsWith('.jpeg') ||
        name.endsWith('.gif') ||
        name.endsWith('.webp')) {
      return InAppFileKind.image;
    }
    return InAppFileKind.text;
  }

  /// Downloads an authenticated file/PDF from [endpointPath] using [session]
  /// and opens it inside [InAppFileViewerScreen].
  static Future<void> openFromEndpoint(
    BuildContext context,
    Session session, {
    required String endpointPath,
    required String title,
    required String fileName,
    String mimeType = 'application/pdf',
    Map<String, dynamic>? query,
  }) async {
    final navigator = Navigator.of(context, rootNavigator: true);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    try {
      final data = await session.call(
        endpointPath,
        query: query,
        options: Options(responseType: ResponseType.bytes),
      );
      if (navigator.canPop()) navigator.pop();
      final list = (data as List).cast<int>();
      final bytes = Uint8List.fromList(list);
      if (!context.mounted) return;
      await navigator.push<void>(
        MaterialPageRoute<void>(
          builder: (_) => InAppFileViewerScreen(
            title: title,
            fileName: fileName,
            mimeType: mimeType,
            bytes: bytes,
          ),
        ),
      );
    } catch (e) {
      if (navigator.canPop()) navigator.pop();
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(errorText(e))));
      }
    }
  }

  @override
  State<InAppFileViewerScreen> createState() => _InAppFileViewerScreenState();
}

class _InAppFileViewerScreenState extends State<InAppFileViewerScreen> {
  VoidCallback? _releaseBottomNav;
  int _pageCount = 0;
  final Map<int, Uint8List> _renderedPages = {};
  final Set<int> _loadingPages = {};
  bool _loadingInfo = false;
  String? _error;

  InAppFileKind get _kind =>
      InAppFileViewerScreen.detectKind(widget.fileName, widget.mimeType);

  @override
  void initState() {
    super.initState();
    _releaseBottomNav = bottomNavVisibility.acquire();
    if (_kind == InAppFileKind.pdf) {
      unawaited(_loadPdf());
    }
  }

  @override
  void dispose() {
    _releaseBottomNav?.call();
    super.dispose();
  }

  Future<void> _loadPdf() async {
    setState(() {
      _loadingInfo = true;
      _error = null;
    });
    try {
      final info = await _documentsChannel.invokeMapMethod<String, dynamic>(
        'renderPdfInfo',
        {'bytes': widget.bytes},
      );
      final count = (info?['pageCount'] as num?)?.toInt() ?? 0;
      if (!mounted) return;
      if (count <= 0) {
        setState(() {
          _loadingInfo = false;
          _error = tr('The PDF document has no pages.');
        });
        return;
      }
      setState(() {
        _pageCount = count;
        _loadingInfo = false;
      });
      await _renderPage(0);
    } catch (e) {
      if (mounted) {
        setState(() {
          _loadingInfo = false;
          _error = tr('Could not render PDF inside the viewer.');
        });
      }
    }
  }

  Future<void> _renderPage(int index) async {
    if (_renderedPages.containsKey(index) || _loadingPages.contains(index)) {
      return;
    }
    _loadingPages.add(index);
    try {
      final png = await _documentsChannel.invokeMethod<Uint8List>(
        'renderPdfPage',
        {'bytes': widget.bytes, 'pageIndex': index, 'width': 1400},
      );
      if (mounted && png != null) {
        setState(() => _renderedPages[index] = png);
      }
    } catch (_) {
    } finally {
      _loadingPages.remove(index);
    }
  }

  Future<void> _saveFile() async {
    try {
      final saved = await _documentsChannel.invokeMethod<bool>('save', {
        'name': widget.fileName,
        'mime': widget.mimeType,
        'bytes': widget.bytes,
      });
      if (saved == true && mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(tr('File saved.'))));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(errorText(e))));
      }
    }
  }

  Future<void> _shareFile() async {
    try {
      await _documentsChannel.invokeMethod<bool>('share', {
        'name': widget.fileName,
        'mime': widget.mimeType,
        'bytes': widget.bytes,
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(errorText(e))));
      }
    }
  }

  Future<void> _printPdf() async {
    try {
      await _documentsChannel.invokeMethod<bool>('printPdf', {
        'name': widget.fileName,
        'bytes': widget.bytes,
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(errorText(e))));
      }
    }
  }

  Widget _buildBody() {
    switch (_kind) {
      case InAppFileKind.image:
        return InteractiveViewer(
          minScale: 0.5,
          maxScale: 5,
          child: Center(child: Image.memory(widget.bytes, fit: BoxFit.contain)),
        );
      case InAppFileKind.text:
        final decoded = utf8.decode(widget.bytes, allowMalformed: true);
        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Surface(child: SelectableText(decoded)),
        );
      case InAppFileKind.pdf:
        if (_loadingInfo) {
          return const Center(child: CircularProgressIndicator());
        }
        if (_error != null) {
          return StatePanel(
            tr('Unable to display PDF'),
            message: _error,
            action: _loadPdf,
          );
        }
        return InteractiveViewer(
          minScale: 1,
          maxScale: 4,
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
            itemCount: _pageCount,
            itemBuilder: (_, index) {
              if (!_renderedPages.containsKey(index)) {
                unawaited(_renderPage(index));
              }
              final png = _renderedPages[index];
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 4,
                  children: [
                    Text(
                      tr('Page {0} of {1}', [index + 1, _pageCount]),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: png == null
                          ? const SizedBox(
                              height: 360,
                              child: Center(child: CircularProgressIndicator()),
                            )
                          : Image.memory(png, fit: BoxFit.fitWidth),
                    ),
                  ],
                ),
              );
            },
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.title, overflow: TextOverflow.ellipsis),
      actions: [
        if (_kind == InAppFileKind.pdf)
          IconButton(
            tooltip: tr('Print'),
            icon: const Icon(Icons.print_outlined),
            onPressed: _printPdf,
          ),
        IconButton(
          tooltip: tr('Save'),
          icon: const Icon(Icons.download_outlined),
          onPressed: _saveFile,
        ),
        IconButton(
          tooltip: tr('Share'),
          icon: const Icon(Icons.share_outlined),
          onPressed: _shareFile,
        ),
      ],
    ),
    body: SafeArea(child: _buildBody()),
  );
}
