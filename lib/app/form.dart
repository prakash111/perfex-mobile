import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../core/session.dart';
import '../data/repository.dart';
import '../shared/widgets.dart';
import '../shared/surfaces.dart';
import '../shared/motion.dart';

bool visible(Json field, Map values) {
  final rules = field['visible_when'] as Map? ?? {};
  return rules.entries.every(
    (e) =>
        (e.value as List).any((x) => x.toString() == values[e.key]?.toString()),
  );
}

List<Json> childrenOf(Json f) => (f['properties'] as List? ?? []).cast<Json>();
dynamic inputValue(Json f, dynamic v) {
  if (v == null) return null;
  if (f['type'] == 'object' && v is Map && childrenOf(f).isNotEmpty) {
    return schemaValues(childrenOf(f), v);
  }
  if (f['type'] == 'list' && v is List) {
    return [for (final item in v) inputValue(f['items'] ?? {}, item)];
  }
  if (['reference', 'select'].contains(f['type']) && v is Map) {
    return v['value'] ?? v['id'];
  }
  return v;
}

Json schemaValues(List<Json> fields, Map values) => {
  for (final f in fields)
    if (f['read_only'] != true &&
        visible(f, values) &&
        values.containsKey(f['attribute']))
      f['attribute'] as String: inputValue(f, values[f['attribute']]),
};

class RecordForm extends StatefulWidget {
  const RecordForm(
    this.repo,
    this.fields,
    this.row, {
    this.resourceLabel,
    super.key,
  });
  final String? resourceLabel;
  final GenericResourceRepository repo;
  final List<Json> fields;
  final Json? row;
  @override
  State<RecordForm> createState() => _FormState();
}

class _FormState extends State<RecordForm> {
  late final original = schemaValues(widget.fields, widget.row ?? {});
  late final Json values = jsonDecode(jsonEncode(original));
  final form = GlobalKey<FormState>();
  Json errors = {};
  bool busy = false;
  int revision = 0;
  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    setState(() {
      busy = true;
      errors = {};
    });
    try {
      final body = schemaValues(widget.fields, values);
      if (widget.row != null) {
        body.removeWhere((k, v) => jsonEncode(original[k]) == jsonEncode(v));
      }
      if (body.isNotEmpty || widget.row == null) {
        await widget.repo.save(body, id: widget.row?['id']?.toString());
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        if (e is DioException && e.response?.data is Map) {
          errors = Map.from(e.response?.data['errors'] ?? {});
        }
        toast(context, errorText(e));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget field(
    Json f,
    dynamic value,
    ValueChanged<dynamic> change,
    String path,
    Map siblings,
    List<Json> schema,
  ) {
    final title = (f['label'] ?? pretty(f['attribute'] ?? 'Value')).toString();
    final dep = f['depends_on'], parent = siblings[dep];
    final choices = (f['options'] as List? ?? [])
        .where((o) => dep == null || o[dep]?.toString() == parent?.toString())
        .toList();
    final error = (errors[path] as List?)?.join('\n');
    final decoration = InputDecoration(labelText: title, errorText: error);
    String? requiredValue(dynamic v) =>
        f['required'] == true && (v == null || v == '') ? 'Required' : null;
    Widget result;
    if (f['type'] == 'boolean') {
      result = CheckboxListTile(
        title: Text(title),
        subtitle: error == null ? null : Text(error),
        value: value == true,
        onChanged: change,
      );
    } else if (f['type'] == 'select' &&
        f['attribute'] == 'status' &&
        choices.length <= 8 &&
        choices.isNotEmpty) {
      result = FormField<dynamic>(
        initialValue: value,
        validator: requiredValue,
        builder: (state) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 5,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
            Wrap(
              spacing: 8,
              children: [
                for (final option in choices)
                  ChoiceChip(
                    label: Text(option['label'].toString()),
                    selected: value == option['value'],
                    onSelected: (_) {
                      state.didChange(option['value']);
                      change(option['value']);
                    },
                  ),
              ],
            ),
            if (error != null || state.hasError)
              Text(error ?? state.errorText!),
          ],
        ),
      );
    } else if (f['options'] is List) {
      result = DropdownButtonFormField<dynamic>(
        isExpanded: true,
        decoration: decoration,
        initialValue: choices.any((o) => o['value'] == value) ? value : null,
        items: [
          for (final o in choices)
            DropdownMenuItem(
              value: o['value'],
              child: Text(o['label'].toString()),
            ),
        ],
        validator: requiredValue,
        onChanged: change,
      );
    } else if (f['type'] == 'reference') {
      var resource = f['related_resource'];
      if (dep != null) {
        for (final sibling in schema.where((x) => x['attribute'] == dep)) {
          for (final o in sibling['options'] ?? []) {
            if (o['value'] == parent) resource = o['related_resource'];
          }
        }
      }
      result = FormField<dynamic>(
        initialValue: value,
        validator: requiredValue,
        builder: (state) => InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: resource == null
              ? null
              : () async {
                  final choice = await showDialog<Json>(
                    context: context,
                    builder: (c) => RelationSearch(widget.repo.api, resource),
                  );
                  if (choice != null && state.mounted) {
                    state.didChange(choice['id']);
                    change(choice['id']);
                  }
                },
          child: InputDecorator(
            decoration: decoration.copyWith(
              errorText: error ?? state.errorText,
              suffixIcon: const Icon(Icons.expand_more),
            ),
            child: Text(value?.toString() ?? 'Select a record'),
          ),
        ),
      );
    } else if (f['type'] == 'object' && childrenOf(f).isNotEmpty) {
      final map = Map<String, dynamic>.from(value as Map? ?? {});
      result = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title),
          ...group(childrenOf(f), map, () => change(map), path),
        ],
      );
    } else if (f['type'] == 'list') {
      final items = List<dynamic>.of(value as List? ?? []),
          min = f['min_items'] ?? 0,
          max = f['max_items'];
      result = FormField<int>(
        validator: (_) =>
            items.length < min ? 'At least $min items required' : null,
        builder: (state) => Surface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: max != null && items.length >= max
                        ? null
                        : () {
                            items.add(null);
                            change(items);
                          },
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Add'),
                  ),
                ],
              ),
              if (error != null || state.hasError)
                Text(error ?? state.errorText!),
              for (int i = 0; i < items.length; i++) ...[
                if (i > 0) const Divider(height: 1),
                Row(
                  children: [
                    const Expanded(child: SizedBox.shrink()),
                    IconButton(
                      tooltip: 'Remove item ${i + 1}',
                      icon: const Icon(Icons.remove_circle_outline),
                      onPressed: items.length <= min
                          ? null
                          : () {
                              items.removeAt(i);
                              revision++;
                              change(items);
                            },
                    ),
                  ],
                ),
                field(
                  f['items'],
                  items[i],
                  (value) {
                    items[i] = value;
                    change(items);
                  },
                  '$path.$i',
                  {},
                  [],
                ),
              ],
            ],
          ),
        ),
      );
    } else {
      final type = f['type'], numeric = ['number', 'integer'].contains(type);
      result = TextFormField(
        initialValue: value is Map ? jsonEncode(value) : value?.toString(),
        decoration: decoration,
        maxLines: type == 'text' ? 3 : 1,
        keyboardType: numeric
            ? const TextInputType.numberWithOptions(decimal: true, signed: true)
            : ['date', 'datetime'].contains(type)
            ? TextInputType.datetime
            : TextInputType.text,
        validator: (v) {
          final req = requiredValue(v);
          if (req != null || v == null || v.isEmpty) return req;
          if (numeric) {
            final n = type == 'integer' ? int.tryParse(v) : num.tryParse(v);
            if (n == null || !n.isFinite) return 'Enter a valid $type';
            if (f['min'] != null && n < f['min'] ||
                f['max'] != null && n > f['max']) {
              return 'Outside allowed range';
            }
          }
          if (['date', 'datetime'].contains(type) &&
              DateTime.tryParse(v) == null) {
            return 'Enter an ISO date';
          }
          if (type == 'object') {
            try {
              if (jsonDecode(v) is Map) return null;
            } catch (_) {}
            return 'Enter a JSON object';
          }
          return null;
        },
        onChanged: (v) {
          dynamic val = v;
          if (numeric) val = num.tryParse(v);
          if (type == 'object') {
            try {
              val = jsonDecode(v);
            } catch (_) {}
          }
          change(val);
        },
      );
    }
    return Padding(
      key: ValueKey('$path/$parent/$revision'),
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: result,
    );
  }

  List<Widget> group(
    List<Json> schema,
    Json map,
    VoidCallback changed,
    String prefix,
  ) => [
    for (final f in schema)
      if (visible(f, map) && f['read_only'] != true)
        field(
          f,
          map[f['attribute']],
          (v) {
            map[f['attribute']] = v;
            for (final sibling in schema) {
              if (sibling['depends_on'] == f['attribute']) {
                map.remove(sibling['attribute']);
              }
            }
            changed();
          },
          prefix.isEmpty ? f['attribute'] : '$prefix.${f['attribute']}',
          map,
          schema,
        ),
  ];
  List<Widget> formLayout() {
    final visibleFields = widget.fields
        .where((field) => field['read_only'] != true && visible(field, values))
        .toList();
    final widgets = group(widget.fields, values, () => setState(() {}), '');
    final result = <Widget>[];
    for (var index = 0; index < widgets.length; index++) {
      final canPair =
          index + 1 < widgets.length &&
          visibleFields[index]['type'] == 'date' &&
          visibleFields[index + 1]['type'] == 'date';
      if (canPair) {
        result.add(
          Reveal(
            order: index,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Expanded(child: widgets[index]),
                Expanded(child: widgets[index + 1]),
              ],
            ),
          ),
        );
        index++;
      } else {
        result.add(Reveal(order: index, child: widgets[index]));
      }
    }
    return result;
  }

  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.row == null
            ? 'New ${widget.resourceLabel ?? 'record'}'
            : 'Edit ${widget.resourceLabel ?? 'record'}',
      ),
    ),
    body: Form(
      key: form,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ...formLayout(),
          const SizedBox(height: 10),
          GradientButton('Save', save, busy: busy),
        ],
      ),
    ),
  );
}

class RelationSearch extends StatefulWidget {
  const RelationSearch(this.api, this.resource, {super.key});
  final CrmRepository api;
  final String resource;
  @override
  State<RelationSearch> createState() => _RelationState();
}

class _RelationState extends State<RelationSearch> {
  String term = '';
  @override
  Widget build(BuildContext c) => AlertDialog(
    title: const Text('Find record'),
    content: SizedBox(
      width: 360,
      height: 350,
      child: Column(
        children: [
          TextField(
            decoration: const InputDecoration(
              labelText: 'Search',
              hintText: 'Enter a name and press search',
            ),
            textInputAction: TextInputAction.search,
            onSubmitted: (s) => setState(() => term = s.trim()),
          ),
          if (term.isNotEmpty)
            Expanded(
              child: ReadPanel(
                identity: term,
                load: () => widget.api.watch(
                  widget.resource == 'users'
                      ? 'users'
                      : 'resources/${Uri.encodeComponent(widget.resource)}/search',
                  query: {'search': term},
                ),
                render: (v, _) => ListView(
                  children: [
                    for (final row in v is List ? v : v['data'])
                      ListTile(
                        title: Text(recordTitle(row)),
                        onTap: () => Navigator.pop(c, row),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
