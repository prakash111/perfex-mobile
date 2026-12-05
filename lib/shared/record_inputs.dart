import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import '../core/session.dart';
import '../data/repository.dart';
import 'widgets.dart';

Object? optionValue(Object? item) =>
    item is Map ? item['value'] ?? item['id'] ?? item['code'] : item;

String optionLabel(Object? item) {
  if (item is Map) {
    return display(
      item['label'] ??
          item['display_name'] ??
          item['name'] ??
          item['title'] ??
          optionValue(item),
    );
  }
  return display(item);
}

List<Object> tagPayload(Object? input) {
  final items = input is List
      ? input
      : input is String
      ? input.split(',')
      : const [];
  final result = <Object>{};
  for (final item in items) {
    final value = optionValue(item);
    if (value is int && value > 0) {
      result.add(value);
    } else if (value is String && value.trim().isNotEmpty) {
      final name = value.trim();
      final id = int.tryParse(name);
      if (id == null || id > 0) result.add(id ?? name);
    }
  }
  return result.toList();
}

bool matchesOption(Json option, String query) {
  final needle = query.trim().toLowerCase();
  final dial = option['dial_code']?.toString() ?? '';
  return [
    optionLabel(option),
    optionValue(option),
    option['email'],
    dial,
    dial.replaceFirst('+', ''),
  ].any((value) => value?.toString().toLowerCase().contains(needle) ?? false);
}

Future<List<Json>> searchRecords(
  CrmRepository api,
  String resource,
  String term,
) async {
  final segment = Uri.encodeComponent(resource);
  final path = resource == 'users'
      ? 'users'
      : term.isEmpty
      ? 'resources/$segment'
      : 'resources/$segment/search';
  final response = await api
      .watch(path, query: {if (term.isNotEmpty) 'search': term, 'per_page': 25})
      .last;
  final rows = response is Map ? response['data'] : response;
  return rows is List ? rows.whereType<Json>().toList() : [];
}

Future<Json?> pickRecord(
  BuildContext context, {
  required String title,
  required Future<List<Json>> Function(String query) load,
  Object? selected,
  bool allowClear = true,
  String? accountCurrency,
  List<Json> currencyOptions = const [],
}) => showModalBottomSheet<Json>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => SearchRecordSheet(
    title: title,
    load: load,
    selected: selected,
    allowClear: allowClear,
    accountCurrency: accountCurrency,
    currencyOptions: currencyOptions,
  ),
);

class SearchRecordSheet extends StatefulWidget {
  const SearchRecordSheet({
    required this.title,
    required this.load,
    this.selected,
    this.allowClear = true,
    this.accountCurrency,
    this.currencyOptions = const [],
    super.key,
  });
  final String title;
  final Future<List<Json>> Function(String) load;
  final Object? selected;
  final bool allowClear;
  final String? accountCurrency;
  final List<Json> currencyOptions;

  @override
  State<SearchRecordSheet> createState() => _SearchRecordState();
}

class _SearchRecordState extends State<SearchRecordSheet> {
  Timer? timer;
  int generation = 0;
  String query = '';
  Object? error;
  List<Json> rows = [];
  bool loading = true;
  Json? selection;

  @override
  void initState() {
    super.initState();
    unawaited(search(++generation));
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> search(int request) async {
    try {
      final items = await widget.load(query.trim());
      final currency = widget.accountCurrency;
      final ordered = currency == null
          ? items
          : [
              ...items.where((row) => optionValue(row) == currency),
              ...items.where((row) => optionValue(row) != currency),
            ];
      if (!mounted || request != generation) return;
      setState(() {
        rows = ordered;
        loading = false;
      });
    } catch (exception) {
      if (!mounted || request != generation) return;
      setState(() {
        error = exception;
        loading = false;
      });
    }
  }

  void changeQuery(String value, {bool debounce = true}) {
    final request = ++generation;
    timer?.cancel();
    setState(() {
      query = value;
      error = null;
      loading = true;
    });
    if (debounce) {
      timer = Timer(
        const Duration(milliseconds: 300),
        () => unawaited(search(request)),
      );
    } else {
      unawaited(search(request));
    }
  }

  @override
  Widget build(BuildContext context) {
    final currency = widget.accountCurrency;
    final selected = optionValue(selection ?? widget.selected)?.toString();
    return _PickerSheet(
      limitHeight: true,
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                widget.title,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
          ),
          PinnedHeaderSliver(
            child: ColoredBox(
              color:
                  Theme.of(context).bottomSheetTheme.modalBackgroundColor ??
                  Theme.of(context).colorScheme.surfaceContainerLow,
              child: TextField(
                onChanged: changeQuery,
                decoration: const InputDecoration(
                  labelText: 'Search',
                  prefixIcon: Icon(Icons.search),
                ),
              ),
            ),
          ),
          if (currency != null && query.trim().isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Wrap(
                  spacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text('Popular'),
                    for (final row in widget.currencyOptions.where(
                      (row) => const {
                        'USD',
                        'EUR',
                        'GBP',
                        'INR',
                      }.contains(optionValue(row)),
                    ))
                      ChoiceChip(
                        label: Text(optionValue(row).toString()),
                        selected: selected == optionValue(row)?.toString(),
                        onSelected: (_) => setState(() => selection = row),
                      ),
                  ],
                ),
              ),
            ),
          if (loading || error != null || rows.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: loading
                  ? const Center(child: CircularProgressIndicator())
                  : error != null
                  ? StatePanel(
                      'Couldn’t load options',
                      message: errorText(error!),
                      action: () => changeQuery(query, debounce: false),
                    )
                  : const Center(child: Text('No matching records')),
            )
          else
            SliverList.builder(
              itemCount: rows.length,
              itemBuilder: (context, index) {
                final row = rows[index];
                final code = optionValue(row).toString();
                final checked = selected == code;
                final description = currency != null
                    ? '${NumberFormat.simpleCurrency(name: code).currencySymbol}${code == currency ? ' · Account currency' : ''}'
                    : row['dial_code'] == null
                    ? row['email']?.toString()
                    : '$code · ${row['dial_code']}';
                return ListTile(
                  title: Text(optionLabel(row)),
                  subtitle: description == null ? null : Text(description),
                  selected: checked,
                  trailing: checked
                      ? const Icon(Icons.check, semanticLabel: 'Selected')
                      : null,
                  onTap: () => setState(() => selection = row),
                );
              },
            ),
        ],
      ),
      footer: Row(
        spacing: 10,
        children: [
          if (widget.allowClear)
            OutlinedButton(
              onPressed: () => Navigator.pop(context, <String, dynamic>{}),
              child: const Text('Clear'),
            ),
          Expanded(
            child: FilledButton(
              onPressed: selection == null
                  ? null
                  : () => Navigator.pop(context, selection),
              child: Text(currency == null ? 'Select' : 'Done'),
            ),
          ),
        ],
      ),
    );
  }
}

// Only the picker body scrolls. The footer sits above the keyboard and the
// device's bottom safe area, including when the picker is opened from a sheet.
class _PickerSheet extends StatelessWidget {
  const _PickerSheet({
    required this.body,
    required this.footer,
    this.limitHeight = false,
  });

  final Widget body, footer;
  final bool limitHeight;

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: LayoutBuilder(
          builder: (context, constraints) => ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight:
                  limitHeight && keyboard == 0 && constraints.maxHeight >= 560
                  ? constraints.maxHeight * .72
                  : constraints.maxHeight,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Flexible(child: body),
                const SizedBox(height: 8),
                footer,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class TagInput extends StatefulWidget {
  const TagInput({
    required this.values,
    required this.options,
    required this.onChanged,
    this.label = 'Tags',
    this.error,
    super.key,
  });
  final List<Object> values;
  final List<Json> options;
  final ValueChanged<List<Object>> onChanged;
  final String label;
  final String? error;

  @override
  State<TagInput> createState() => _TagInputState();
}

class _TagInputState extends State<TagInput> {
  final input = TextEditingController();
  String query = '';

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  void add(Object item) {
    final next = tagPayload([...widget.values, item]);
    widget.onChanged(next);
    setState(() => query = '');
    input.clear();
  }

  @override
  Widget build(BuildContext context) {
    final options = {
      for (final option in widget.options)
        optionValue(option)?.toString(): option,
    };
    final matches = widget.options
        .where(
          (option) =>
              matchesOption(option, query) &&
              !widget.values.contains(optionValue(option)),
        )
        .take(8);
    final exact = widget.options
        .where(
          (option) => optionLabel(option).toLowerCase() == query.toLowerCase(),
        )
        .firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        Text(widget.label, style: Theme.of(context).textTheme.titleSmall),
        Wrap(
          spacing: 8,
          children: [
            for (final item in widget.values)
              InputChip(
                label: Text(optionLabel(options[item.toString()] ?? item)),
                deleteButtonTooltipMessage:
                    'Remove ${optionLabel(options[item.toString()] ?? item)}',
                onDeleted: () => widget.onChanged(
                  widget.values.where((value) => value != item).toList(),
                ),
              ),
          ],
        ),
        TextField(
          controller: input,
          decoration: InputDecoration(
            labelText: 'Add tag',
            errorText: widget.error,
          ),
          onChanged: (value) => setState(() => query = value.trim()),
          onSubmitted: (_) {
            if (query.isNotEmpty &&
                (exact != null || int.tryParse(query) == null)) {
              add(optionValue(exact) ?? query);
            }
          },
        ),
        if (query.isNotEmpty)
          Wrap(
            spacing: 6,
            children: [
              for (final item in matches)
                ActionChip(
                  label: Text(optionLabel(item)),
                  onPressed: () => add(optionValue(item)!),
                ),
              if (exact == null && int.tryParse(query) == null)
                ActionChip(
                  label: Text('Create “$query”'),
                  onPressed: () => add(query),
                ),
            ],
          ),
      ],
    );
  }
}

bool _zonesLoaded = false;

tz.Location _location(String? name) {
  if (!_zonesLoaded) {
    tzdata.initializeTimeZones();
    _zonesLoaded = true;
  }
  return tz.timeZoneDatabase.locations[name] ?? tz.UTC;
}

String formatRecordDate(String value, bool withTime, String? zone) {
  final parsed = DateTime.tryParse(value);
  if (parsed == null) return value;
  if (!withTime) return DateFormat('d MMM yyyy').format(parsed);
  final local = tz.TZDateTime.from(parsed, _location(zone));
  return DateFormat('d MMM yyyy HH:mm').format(local);
}

String datePayload(DateTime day, TimeOfDay? time, String? zone) {
  if (time == null) return day.toIso8601String().split('T').first;
  return tz.TZDateTime(
    _location(zone),
    day.year,
    day.month,
    day.day,
    time.hour,
    time.minute,
  ).toUtc().toIso8601String();
}

Future<String?> pickRecordDate(
  BuildContext context, {
  required String title,
  required bool time,
  String? value,
  String? zone,
}) => showModalBottomSheet<String>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  showDragHandle: true,
  useSafeArea: true,
  builder: (_) =>
      RecordDateSheet(title: title, withTime: time, value: value, zone: zone),
);

class RecordDateSheet extends StatefulWidget {
  const RecordDateSheet({
    required this.title,
    required this.withTime,
    this.value,
    this.zone,
    super.key,
  });
  final String title;
  final bool withTime;
  final String? value;
  final String? zone;

  @override
  State<RecordDateSheet> createState() => _RecordDateSheetState();
}

class _RecordDateSheetState extends State<RecordDateSheet> {
  late final today = tz.TZDateTime.now(_location(widget.zone));
  late DateTime day = initialDate();
  late TimeOfDay time = widget.value == null
      ? const TimeOfDay(hour: 9, minute: 0)
      : TimeOfDay.fromDateTime(day);
  int revision = 0;

  DateTime initialDate() {
    final initial = DateTime.tryParse(widget.value ?? '');
    if (initial == null) return today;
    return widget.withTime
        ? tz.TZDateTime.from(initial, _location(widget.zone))
        : initial;
  }

  @override
  Widget build(BuildContext context) => _PickerSheet(
    body: SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
          Wrap(
            spacing: 6,
            children: [
              for (final (label, shift) in [
                ('Today', 0),
                ('Tomorrow', 1),
                ('Next week', 7),
              ])
                ActionChip(
                  label: Text(label),
                  onPressed: () => setState(() {
                    day = DateTime(today.year, today.month, today.day + shift);
                    revision++;
                  }),
                ),
            ],
          ),
          CalendarDatePicker(
            key: ValueKey(revision),
            initialDate: day,
            currentDate: today,
            firstDate: DateTime(1900),
            lastDate: DateTime(2200),
            onDateChanged: (value) => setState(() => day = value),
          ),
          if (widget.withTime)
            ListTile(
              title: const Text('Time'),
              subtitle: Text(widget.zone ?? 'UTC'),
              trailing: Text(time.format(context)),
              onTap: () async {
                final chosen = await showTimePicker(
                  context: context,
                  initialTime: time,
                );
                if (mounted && chosen != null) setState(() => time = chosen);
              },
            ),
        ],
      ),
    ),
    footer: Row(
      spacing: 10,
      children: [
        OutlinedButton(
          onPressed: () => Navigator.pop(context, ''),
          child: const Text('Clear'),
        ),
        Expanded(
          child: FilledButton(
            onPressed: () => Navigator.pop(
              context,
              datePayload(day, widget.withTime ? time : null, widget.zone),
            ),
            child: const Text('Set date'),
          ),
        ),
      ],
    ),
  );
}
