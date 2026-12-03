import 'package:flutter/material.dart';
import '../core/session.dart';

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
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 42),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          if (message != null)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(message!, textAlign: TextAlign.center),
            ),
          if (action != null)
            FilledButton(onPressed: action, child: Text(label)),
        ],
      ),
    ),
  );
}

class SkeletonList extends StatelessWidget {
  const SkeletonList({super.key});
  @override
  Widget build(BuildContext context) => ListView.builder(
    itemCount: 6,
    itemBuilder: (c, i) => Card(
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: Theme.of(c).colorScheme.surfaceContainerHighest,
        ),
        title: FractionallySizedBox(
          alignment: Alignment.centerLeft,
          widthFactor: .5,
          child: Container(
            height: 10,
            color: Theme.of(c).colorScheme.surfaceContainerHighest,
          ),
        ),
        subtitle: const SizedBox(height: 16),
      ),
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
  final Widget Function(dynamic, VoidCallback) render;
  @override
  State<ReadPanel> createState() => _ReadPanelState();
}

class _ReadPanelState extends State<ReadPanel> {
  late Stream<dynamic> stream = widget.load();
  @override
  void didUpdateWidget(ReadPanel old) {
    super.didUpdateWidget(old);
    if (widget.identity != old.identity) stream = widget.load();
  }

  void retry() => setState(() => stream = widget.load());
  @override
  Widget build(BuildContext context) => StreamBuilder<dynamic>(
    key: ValueKey(widget.identity),
    stream: stream,
    builder: (c, s) {
      if (s.hasError) {
        return StatePanel(
          'Unable to load',
          message: errorText(s.error!),
          action: retry,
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
String display(dynamic v) {
  if (v == null) return '—';
  if (v is Map) {
    return (v['label'] ??
            v['name'] ??
            v['title'] ??
            v['display_name'] ??
            v['formatted'] ??
            v['value'] ??
            v['id'] ??
            '')
        .toString();
  }
  if (v is List) return v.map(display).join(', ');
  return v.toString();
}

String recordTitle(Json row) => display(
  row['display_name'] ??
      row['name'] ??
      row['title'] ??
      row['formatted_number'] ??
      row['subject'] ??
      row['email'] ??
      row['id'],
);
void toast(BuildContext c, String message) =>
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(message)));
