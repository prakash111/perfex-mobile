import 'dart:async';
import 'package:flutter/material.dart';
import '../core/session.dart';
import 'formatters.dart';
import 'label_resolver.dart';
import 'module_unavailable_screen.dart';
import 'motion.dart';
import 'orbit.dart';
import 'rich_text_field.dart';
import 'surfaces.dart';
import '../i18n/app_strings.dart';

export 'search_field.dart';

class StatePanel extends StatelessWidget {
  const StatePanel(
    this.title, {
    this.message,
    this.action,
    this.label = 'Retry',
    this.icon = Icons.info_outline,
    super.key,
  });
  final String title, label;
  final String? message;
  final VoidCallback? action;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(18, 38, 18, 26),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 390),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            Center(
              child: OrbitArtwork(
                child: SizedBox.square(
                  dimension: 110,
                  child: Center(child: ScreenSymbol(icon)),
                ),
              ),
            ),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
            ),
            if (message != null)
              Text(
                message!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            if (action != null) GradientButton(tr(label), action),
          ],
        ),
      ),
    ),
  );
}

class SkeletonList extends StatelessWidget {
  const SkeletonList({this.shrinkWrap = false, this.count = 6, super.key});

  final bool shrinkWrap;
  final int count;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final items = [
      if (!shrinkWrap) ...[
        const _Placeholder(width: double.infinity, height: 43, radius: 14),
        const SizedBox(height: 10),
      ],
      for (var i = 0; i < count; i++)
        const Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Surface(
            padding: EdgeInsets.all(10),
            child: Row(
              spacing: 10,
              children: [
                _Placeholder(width: 38, height: 38, radius: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 7,
                    children: [
                      FractionallySizedBox(
                        widthFactor: .65,
                        child: _Placeholder(width: double.infinity, height: 11),
                      ),
                      FractionallySizedBox(
                        widthFactor: .42,
                        child: _Placeholder(width: double.infinity, height: 9),
                      ),
                    ],
                  ),
                ),
                _Placeholder(width: 52, height: 18, radius: 18),
              ],
            ),
          ),
        ),
    ];
    return Semantics(
      label: tr('Loading records'),
      child: ExcludeSemantics(
        child: MotionLoop(
          duration: const Duration(milliseconds: 1400),
          child: shrinkWrap
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: items,
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  children: items,
                ),
          builder: (context, value, child) => ShaderMask(
            blendMode: BlendMode.srcATop,
            shaderCallback: (bounds) => LinearGradient(
              begin: Alignment(-3 + 5 * value, -1),
              end: Alignment(-1 + 5 * value, 1),
              colors: [
                Colors.transparent,
                colors.primary.withValues(alpha: .13),
                Colors.transparent,
              ],
            ).createShader(bounds),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({
    required this.width,
    required this.height,
    this.radius = 5,
  });
  final double width, height, radius;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(radius),
    ),
  );
}

class ReadPanel extends StatefulWidget {
  const ReadPanel({
    required this.load,
    required this.render,
    required this.identity,
    super.key,
  });
  final Object identity;
  final Stream<dynamic> Function() load;
  final Widget Function(dynamic, Future<void> Function()) render;
  @override
  State<ReadPanel> createState() => _ReadPanelState();
}

class _ReadPanelState extends State<ReadPanel> {
  late Stream<dynamic> stream = widget.load();
  Locale? _locale;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final locale = Localizations.maybeLocaleOf(context);
    if (_locale != null && _locale != locale) stream = widget.load();
    _locale = locale;
  }

  @override
  void didUpdateWidget(ReadPanel old) {
    super.didUpdateWidget(old);
    if (widget.identity != old.identity) stream = widget.load();
  }

  Future<void> retry() {
    final finished = Completer<void>();
    Stream<dynamic> refresh() async* {
      try {
        yield* widget.load();
      } finally {
        finished.complete();
      }
    }

    setState(() => stream = refresh());
    return finished.future;
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<dynamic>(
    key: ValueKey(widget.identity),
    stream: stream,
    builder: (c, s) {
      if (s.hasError) {
        return buildMobileErrorOrUnavailablePanel(
          context,
          s.error!,
          onRetry: retry,
        );
      }
      if (!s.hasData) return const SkeletonList();
      return widget.render(s.data, retry);
    },
  );
}

class PrimaryButton extends StatelessWidget {
  const PrimaryButton(
    this.text,
    this.onPressed, {
    this.loading = false,
    super.key,
  });
  final String text;
  final VoidCallback? onPressed;
  final bool loading;
  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: loading ? null : onPressed,
    child: loading
        ? const SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Text(text),
  );
}

class StatusBadge extends StatelessWidget {
  const StatusBadge(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Chip(
    visualDensity: VisualDensity.compact,
    label: Text(text, style: Theme.of(context).textTheme.labelSmall),
  );
}

String pretty(String key) => key
    .replaceAll('_', ' ')
    .replaceFirstMapped(RegExp(r'^.'), (m) => m[0]!.toUpperCase());
final _isoDisplayDate = RegExp(r'^\d{4}-\d{2}-\d{2}(?:[T ]\d{2}:\d{2}[^ ]*)?$');

String display(dynamic v) {
  if (v == null) return '—';
  if (RichTextDocument.isDocumentValue(v)) {
    final text = RichTextDocument.toPlainText(v);
    return text.isEmpty ? '—' : text;
  }
  if (v is Enum) return LabelResolver.humanizeKey(v.name);
  if (v is Map) {
    return LabelResolver.safeText(v);
  }
  if (v is List) {
    final items = [
      for (final item in v)
        if (display(item) != '—') display(item),
    ];
    return items.isEmpty ? '—' : items.join(', ');
  }
  if (v is String && _isoDisplayDate.hasMatch(v)) {
    final date = DateTime.tryParse(v);
    if (date != null) {
      return v.contains('T') || v.contains(' ')
          ? AppDateTimeFormatter.formatDateTime(date.toLocal())
          : AppDateTimeFormatter.formatDate(date);
    }
  }
  return LabelResolver.safeText(v);
}

String recordTitle(Json row) {
  final fullName = row['full_name']?.toString().trim();
  if (fullName != null && fullName.isNotEmpty) return fullName;

  final first = row['first_name']?.toString().trim() ?? '';
  final last = row['last_name']?.toString().trim() ?? '';
  final combined = '$first $last'.trim();
  if (combined.isNotEmpty) return combined;

  final doc = DocumentNumberFormatter.format(row, idPrefix: null);
  final idStr = row['id']?.toString().trim();
  if (doc.isNotEmpty && doc != idStr) return doc;

  final email = row['email']?.toString().trim();
  if (email != null && email.isNotEmpty) return email;

  if (idStr != null && idStr.isNotEmpty) return 'Record #$idStr';
  return '';
}

class FloatingSnackBarClearance extends InheritedWidget {
  const FloatingSnackBarClearance({
    required this.bottomMargin,
    required super.child,
    super.key,
  });

  final double bottomMargin;

  static double? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<FloatingSnackBarClearance>()
      ?.bottomMargin;

  @override
  bool updateShouldNotify(FloatingSnackBarClearance oldWidget) =>
      oldWidget.bottomMargin != bottomMargin;
}

void toast(
  BuildContext c,
  String message, {
  double? bottomMargin,
  SnackBarAction? action,
}) {
  final effectiveMargin = bottomMargin ?? FloatingSnackBarClearance.maybeOf(c);
  final keyboardOpen = MediaQuery.viewInsetsOf(c).bottom > 0;
  ScaffoldMessenger.of(c)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        action: action,
        behavior: effectiveMargin != null
            ? SnackBarBehavior.floating
            : SnackBarBehavior.fixed,
        margin: effectiveMargin == null
            ? null
            : EdgeInsets.fromLTRB(
                16,
                0,
                16,
                keyboardOpen ? 12 : effectiveMargin,
              ),
      ),
    );
}

class OfflineNotice extends StatelessWidget {
  const OfflineNotice({required this.pending, required this.onSync, super.key});
  final int pending;
  final VoidCallback onSync;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xfff59e0b),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              spacing: 7,
              children: [
                const Icon(
                  Icons.cloud_off_outlined,
                  size: 19,
                  color: Color(0xff2b1700),
                ),
                Expanded(
                  child: Text(
                    tr('You’re offline · showing cached data'),
                    style: const TextStyle(
                      color: Color(0xff2b1700),
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Surface(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  pending == 0
                      ? tr('Check for a connection')
                      : trCount(
                          pending,
                          '{0} change waiting to sync',
                          '{0} changes waiting to sync',
                        ),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              TextButton(onPressed: onSync, child: Text(tr('Sync now'))),
            ],
          ),
        ),
      ],
    ),
  );
}
