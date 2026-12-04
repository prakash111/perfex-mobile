import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/session.dart';
import '../data/repository.dart';
import '../shared/record_inputs.dart';
import '../shared/surfaces.dart';
import '../shared/widgets.dart';
import 'dashboard.dart';

typedef ContactCreate = Future<void> Function(String resource, Json prefill);

class ContactDetail extends StatefulWidget {
  const ContactDetail({
    required this.id,
    required this.api,
    required this.edit,
    required this.create,
    required this.open,
    required this.deleted,
    super.key,
  });
  final String id;
  final CrmRepository api;
  final Future<void> Function(Json row) edit;
  final ContactCreate create;
  final void Function(String resource, Object? id) open;
  final VoidCallback deleted;

  @override
  State<ContactDetail> createState() => _ContactDetailState();
}

class _ContactDetailState extends State<ContactDetail> {
  static const _tabs = [
    'Overview',
    'Tasks',
    'Sales',
    'Billing',
    'Support',
    'Files',
    'Conversations',
  ];
  static const _documents = MethodChannel('zoomcrm/documents');
  final Set<String> hiddenCompanies = {};
  final Map<String, Json> addedCompanies = {};
  Session get session => widget.api.session;
  String get id => widget.id;
  String get path => 'flutter/v1/contacts/${Uri.encodeComponent(id)}';
  String get bookmarkKey => 'contact/bookmark/$id';
  String tab = 'Overview';
  String selection = '';
  int revision = 0;
  bool bookmarked = false;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(restoreBookmark());
  }

  Future<void> restoreBookmark() async {
    try {
      final saved = await session.cache?.read(bookmarkKey);
      if (mounted && saved == true) setState(() => bookmarked = true);
    } catch (error) {
      if (mounted) toast(context, errorText(error));
    }
  }

  Future<void> mutate(
    String message,
    Future<void> Function() action, {
    VoidCallback? undo,
    bool reload = true,
  }) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
      if (!mounted) return;
      if (reload) setState(() => revision++);
      if (message.isNotEmpty) toast(context, message);
    } catch (error) {
      if (!mounted) return;
      if (undo != null) setState(undo);
      toast(
        context,
        error is PlatformException
            ? error.message ?? 'Document operation failed.'
            : errorText(error),
      );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> openLink(String path) async {
    final origin = Uri.parse(session.server);
    final url = origin.resolve(path);
    if (url.origin != origin.origin ||
        !await launchUrl(url, mode: LaunchMode.externalApplication)) {
      throw const FormatException('Couldn’t open the CRM page.');
    }
  }

  Future<bool> confirm(String title, String button) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(button),
            ),
          ],
        ),
      ) ??
      false;

  void changeTab(String value) => setState(() {
    tab = value;
    selection = '';
  });

  Future<void> bookmark() async {
    final previous = bookmarked;
    setState(() => bookmarked = !previous);
    await mutate(
      bookmarked ? 'Contact bookmarked' : 'Bookmark removed',
      () async {
        final cache = session.cache;
        if (cache == null) throw StateError('Bookmark storage is unavailable.');
        await cache.put(bookmarkKey, bookmarked);
      },
      undo: () => bookmarked = previous,
      reload: false,
    );
  }

  Future<void> email(String email) async {
    await mutate('', () async {
      if (!await launchUrl(Uri(scheme: 'mailto', path: email))) {
        throw const FormatException('No email app is available.');
      }
    }, reload: false);
  }

  Future<void> delete() async {
    if (!await confirm('Delete this contact?', 'Delete') || !mounted) return;
    await mutate('Contact deleted', () async {
      await session.call(
        'resources/contacts/${Uri.encodeComponent(id)}',
        method: 'DELETE',
      );
      if (mounted) widget.deleted();
    });
  }

  Future<void> linkCompany() async {
    final choice = await pickRecord(
      context,
      title: 'Link a company',
      load: (term) => searchRecords(widget.api, 'companies', term),
      allowClear: false,
    );
    if (!mounted || choice == null) return;
    final key = optionValue(choice).toString();
    final previous = addedCompanies[key];
    final wasHidden = hiddenCompanies.contains(key);
    setState(() {
      addedCompanies[key] = choice;
      hiddenCompanies.remove(key);
    });
    await mutate(
      'Company linked',
      () async {
        await session.call(
          '$path/companies/${Uri.encodeComponent(key)}',
          method: 'PUT',
        );
      },
      undo: () {
        if (previous == null) {
          addedCompanies.remove(key);
        } else {
          addedCompanies[key] = previous;
        }
        if (wasHidden) hiddenCompanies.add(key);
      },
    );
  }

  Future<void> unlinkCompany(Json row) async {
    if (!await confirm('Unlink ${optionLabel(row)}?', 'Unlink') || !mounted)
      return;
    final key = optionValue(row).toString();
    setState(() => hiddenCompanies.add(key));
    await mutate('Company unlinked', () async {
      await session.call(
        '$path/companies/${Uri.encodeComponent(key)}',
        method: 'DELETE',
      );
      addedCompanies.remove(key);
    }, undo: () => hiddenCompanies.remove(key));
  }

  Future<void> activity({Json? row}) async {
    final form = await showDialog<Json>(
      context: context,
      builder: (_) => _ActivityEditor(row: row),
    );
    if (!mounted || form == null) return;
    final endpoint = row == null
        ? '$path/activity'
        : '$path/notes/${row['id']}';
    await mutate(row == null ? 'Activity saved' : 'Note updated', () async {
      await session.call(
        endpoint,
        method: row == null ? 'POST' : 'PATCH',
        data: form,
      );
    });
  }

  Future<void> noteAction(String action, Json row) async {
    if (action == 'edit') {
      await activity(row: row);
      return;
    }
    if (!await confirm('Delete this note?', 'Delete') || !mounted) return;
    await mutate('Note deleted', () async {
      await session.call('$path/notes/${row['id']}', method: 'DELETE');
    });
  }

  Future<void> upload() => mutate('', () async {
    final document = await _documents.invokeMapMethod<String, dynamic>('pick');
    if (document == null || !mounted) return;
    await session.call(
      '$path/attachments',
      method: 'POST',
      data: {
        'uploads[]': MultipartFile.fromBytes(
          document['bytes'] as Uint8List,
          filename: document['name'] as String,
        ),
      },
      options: Options(contentType: 'multipart/form-data'),
    );
    if (mounted) toast(context, 'File uploaded');
  });

  Future<void> download(Json row) => mutate('', () async {
    if ((row['size'] as num? ?? 0) > 25000000) {
      throw const FormatException(
        'Files over 25 MB can be downloaded in the web CRM.',
      );
    }
    final bytes = await session.call(
      'flutter/v1/files/${row['id']}',
      options: Options(responseType: ResponseType.bytes),
    );
    final saved = await _documents.invokeMethod<bool>('save', {
      'name': row['title'],
      'mime': row['mime'],
      'bytes': Uint8List.fromList((bytes as List).cast<int>()),
    });
    if (saved == true && mounted) toast(context, 'File saved');
  }, reload: false);

  Future<void> fileAction(String action, Json row) async {
    if (action == 'delete' &&
        (!await confirm('Delete this file?', 'Delete') || !mounted))
      return;
    await mutate(
      action == 'delete' ? 'File deleted' : 'File visibility updated',
      () async {
        await session.call(
          '$path/attachments/${row['id']}',
          method: action == 'delete' ? 'DELETE' : 'PATCH',
          data: action == 'delete' ? null : {'visible': row['visible'] != true},
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => ReadPanel(
    identity: (id, revision),
    load: () => widget.api.watch(path),
    render: (data, reload) {
      final model = data as Json;
      final row = Json.from(model['record'] as Map);
      final available = (model['tabs'] as List? ?? const [])
          .map((name) => name.toString().toLowerCase())
          .toSet();
      final shown = available.contains(tab.toLowerCase()) ? tab : 'Overview';
      final update = model['can_update'] == true;
      final web = model['web_url']?.toString() ?? '/admin/contacts/$id';
      return RefreshIndicator(
        onRefresh: () async {
          await reload();
          if (mounted) setState(() => revision++);
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
          children: [
            header(model, row, web),
            const SizedBox(height: 10),
            ...stats(model),
            const SizedBox(height: 10),
            choiceRow(
              [
                for (final item in _tabs)
                  if (available.contains(item.toLowerCase())) item,
              ],
              shown,
              changeTab,
            ),
            if (busy) const LinearProgressIndicator(),
            const SizedBox(height: 10),
            ...switch (shown) {
              'Tasks' => tasks(row),
              'Sales' => sales(row),
              'Billing' => billing(row, web),
              'Support' => support(row),
              'Files' => files(update, web),
              'Conversations' => conversations(web),
              _ => overview(model, row, web),
            },
          ],
        ),
      );
    },
  );

  Widget header(Json model, Json row, String web) {
    final emailAddress = labelOf(row['email']);
    final permissions = model['can_update'] == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          model['name']?.toString() ?? recordTitle(row),
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        if (emailAddress != null) SelectableText(emailAddress),
        const SizedBox(height: 6),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 6,
          children: [
            OutlinedButton.icon(
              onPressed: busy ? null : bookmark,
              icon: Icon(bookmarked ? Icons.bookmark : Icons.bookmark_outline),
              label: Text(bookmarked ? 'Bookmarked' : 'Bookmark'),
            ),
            OutlinedButton.icon(
              onPressed: emailAddress == null
                  ? null
                  : () => email(emailAddress),
              icon: const Icon(Icons.mail_outline),
              label: const Text('Email'),
            ),
            PopupMenuButton<String>(
              tooltip: 'Contact actions',
              enabled: !busy,
              onSelected: (action) async {
                switch (action) {
                  case 'edit':
                    await widget.edit(row);
                    if (mounted) setState(() => revision++);
                  case 'deal':
                    await widget.create('deals', {
                      'contact_id': {'id': id, 'name': model['name']},
                    });
                    if (mounted) setState(() => revision++);
                  case 'portal':
                    await showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      showDragHandle: true,
                      useSafeArea: true,
                      builder: (_) =>
                          _PortalAccess(api: widget.api, path: '$path/portal'),
                    );
                    if (mounted) setState(() => revision++);
                  case 'web':
                    await mutate('', () => openLink(web), reload: false);
                  case 'delete':
                    await delete();
                }
              },
              itemBuilder: (_) => [
                if (permissions)
                  const PopupMenuItem(
                    value: 'edit',
                    child: Text('Edit contact'),
                  ),
                if (canCreate('deals'))
                  const PopupMenuItem(
                    value: 'deal',
                    child: Text('Create deal'),
                  ),
                if (permissions && model['portal'] != null)
                  const PopupMenuItem(
                    value: 'portal',
                    child: Text('Portal access'),
                  ),
                if (model['can_customize'] == true)
                  const PopupMenuItem(
                    value: 'web',
                    child: Text('Customize page in web CRM'),
                  ),
                if (model['can_delete'] == true)
                  const PopupMenuItem(
                    value: 'delete',
                    child: Text('Delete contact'),
                  ),
              ],
              icon: const Icon(Icons.more_horiz),
            ),
          ],
        ),
      ],
    );
  }

  List<Widget> stats(Json model) {
    final currency =
        model['currency']?.toString() ??
        session.bootstrap['currency']?.toString();
    final metrics = model['stats'] as Map? ?? const {};
    return [
      for (final group in [
        [('Outstanding', 'outstanding'), ('Paid this year', 'paid')],
        [('Open deals', 'deals'), ('Open tickets', 'tickets')],
      ])
        if (group.any((entry) => metrics.containsKey(entry.$2)))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              spacing: 8,
              children: [
                for (final (label, key) in group)
                  Expanded(
                    child: metrics.containsKey(key)
                        ? MetricCard(
                            currency != null && key != 'tickets'
                                ? '$label ($currency)'
                                : label,
                            display(metrics[key]),
                          )
                        : const SizedBox.shrink(),
                  ),
              ],
            ),
          ),
    ];
  }

  Widget choiceRow(
    List<String> choices,
    String active,
    ValueChanged<String> select,
  ) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      spacing: 6,
      children: [
        for (final choice in choices)
          ChoiceChip(
            label: Text(choice),
            selected: choice == active,
            onSelected: (_) => select(choice),
          ),
      ],
    ),
  );

  bool canCreate(String resource) =>
      session.bootstrap['permissions']?[resource]?['create'] == true;

  Widget heading(String title, {String? label, VoidCallback? action}) => Row(
    children: [
      Expanded(
        child: Text(title, style: Theme.of(context).textTheme.titleMedium),
      ),
      if (label != null && action != null)
        TextButton.icon(
          onPressed: busy ? null : action,
          icon: const Icon(Icons.add, size: 18),
          label: Text(label),
        ),
    ],
  );

  Widget cell(String key, Object? value, {bool copy = false}) => ListTile(
    dense: true,
    contentPadding: EdgeInsets.zero,
    title: Text(key),
    subtitle: Text(display(value)),
    trailing: copy && labelOf(value) != null
        ? IconButton(
            tooltip: 'Copy ${key.toLowerCase()}',
            icon: const Icon(Icons.copy_outlined, size: 17),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: display(value)));
              if (mounted) toast(context, '$key copied');
            },
          )
        : null,
  );

  List<Widget> overview(Json model, Json row, String web) {
    final update = model['can_update'] == true;
    final address = [
      for (final key in ['street', 'city', 'state', 'postal_code'])
        ?labelOf(row[key]),
      ?labelOf(model['country'] ?? row['country']),
    ].join(', ');
    return [
      if (model['companies'] == true) ...[
        heading(
          'Companies',
          label: 'Link company',
          action: update ? linkCompany : null,
        ),
        if (canCreate('companies'))
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () async {
                await widget.create('companies', {
                  'contacts': [
                    {'id': id, 'name': model['name']},
                  ],
                });
                if (mounted) setState(() => revision++);
              },
              child: const Text('Create company'),
            ),
          ),
        rows(
          'companies',
          'No linked companies',
          (items) => [
            for (final company in {
              ...{for (final item in items) optionValue(item).toString(): item},
              ...addedCompanies,
            }.values)
              if (!hiddenCompanies.contains(optionValue(company).toString()))
                RecordTile(
                  title: optionLabel(company),
                  subtitle: labelOf(company['email']),
                  onTap: () => widget.open('companies', optionValue(company)),
                  trailing: update
                      ? PopupMenuButton<String>(
                          tooltip: 'Company actions',
                          enabled: !busy,
                          onSelected: (_) => unawaited(unlinkCompany(company)),
                          itemBuilder: (_) => const [
                            PopupMenuItem(
                              value: 'unlink',
                              child: Text('Unlink company'),
                            ),
                          ],
                        )
                      : null,
                ),
          ],
        ),
      ],
      heading(
        'Activity',
        label: 'Log activity',
        action: update || model['can_create_note'] == true
            ? () => activity()
            : null,
      ),
      rows(
        'activity',
        'No calls, meetings or activity yet',
        (items) => [
          for (final item in items)
            RecordTile(
              title: recordTitle(item),
              subtitle: labelOf(item['subtitle']),
              icon: Icons.history,
            ),
        ],
      ),
      heading('Notes'),
      rows(
        'notes',
        'No notes yet',
        (items) => [
          for (final note in items)
            RecordTile(
              title: recordTitle(note),
              subtitle: labelOf(note['subtitle']),
              icon: Icons.note_outlined,
              trailing: note['can_update'] == true || note['can_delete'] == true
                  ? PopupMenuButton<String>(
                      tooltip: 'Note actions',
                      onSelected: (action) =>
                          unawaited(noteAction(action, note)),
                      itemBuilder: (_) => [
                        if (note['can_update'] == true)
                          const PopupMenuItem(
                            value: 'edit',
                            child: Text('Edit note'),
                          ),
                        if (note['can_delete'] == true)
                          const PopupMenuItem(
                            value: 'delete',
                            child: Text('Delete note'),
                          ),
                      ],
                    )
                  : null,
            ),
        ],
      ),
      if ((model['tabs'] as List? ?? const []).contains('conversations'))
        ...conversations(web),
      heading(
        'Details',
        label: 'Edit',
        action: update
            ? () async {
                await widget.edit(row);
                if (mounted) setState(() => revision++);
              }
            : null,
      ),
      Surface(
        child: Column(
          children: [
            cell('Name', model['name']),
            cell('Email', row['email'], copy: true),
            cell('Owner', model['owner'] ?? row['user']),
            cell('Phone', row['phone'], copy: true),
            cell('Job title', row['job_title']),
            cell('Tags', row['tags']),
            cell('Address', address.isEmpty ? null : address),
            if (address.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => launchUrl(
                    Uri.https('www.google.com', '/maps/search/', {
                      'api': '1',
                      'query': address,
                    }),
                    mode: LaunchMode.externalApplication,
                  ),
                  child: const Text('Open in maps'),
                ),
              ),
            cell('Locale', model['locale'] ?? 'Workspace default'),
            for (final field in rowsOf(model['detail_fields']))
              cell(field['label'].toString(), field['value']),
            if (model['portal'] != null)
              cell('Customer portal', model['portal']),
          ],
        ),
      ),
    ];
  }

  List<Widget> tasks(Json contact) {
    final choice = selection.isEmpty ? 'All' : selection;
    return [
      heading(
        'Tasks',
        label: 'Add task',
        action: canCreate('tasks')
            ? () => createRelated('tasks', {
                'taskable_type': 'contacts',
                'taskable_id': {'id': id, 'name': recordTitle(contact)},
              })
            : null,
      ),
      choiceRow(
        ['All', 'Open', 'Due today', 'Done'],
        choice,
        (value) => setState(() => selection = value),
      ),
      rows(
        'tasks',
        'No linked tasks',
        (items) => related('tasks', items),
        filter: choice,
      ),
    ];
  }

  Future<void> createRelated(String resource, Json prefill) async {
    await widget.create(resource, prefill);
    if (mounted) setState(() => revision++);
  }

  List<Widget> sales(Json contact) => [
    heading(
      'Sales',
      label: 'Create deal',
      action: canCreate('deals')
          ? () => createRelated('deals', {
              'contact_id': {'id': id, 'name': recordTitle(contact)},
            })
          : null,
    ),
    rows('deals', 'No linked deals', (items) => related('deals', items)),
  ];

  List<Widget> billing(Json contact, String web) {
    final choice = selection.isEmpty ? 'Invoices' : selection;
    final resource = switch (choice) {
      'Payments' => 'payments',
      'Credit notes' => 'credit-notes',
      'Recurring invoices' => 'recurring-invoices',
      _ => 'invoices',
    };
    return [
      heading(
        'Billing',
        label: 'New invoice',
        action: canCreate('invoices')
            ? () => createRelated('invoices', {
                'bill_to_party': {'type': 'contact', 'id': id},
              })
            : null,
      ),
      choiceRow(
        [
          'Invoices',
          'Payments',
          if (session.menu.any((row) => row.name == 'credit_notes'))
            'Credit notes',
          if (session.menu.any((row) => row.name == 'recurring_invoices'))
            'Recurring invoices',
        ],
        choice,
        (value) => setState(() => selection = value),
      ),
      rows(
        resource,
        'No ${choice.toLowerCase()} linked to this contact',
        (items) => related(
          resource.replaceAll('-', '_'),
          items,
          onOpen: resource == 'payments' || resource == 'recurring-invoices'
              ? (_) => openLink('$web?tab=billing')
              : null,
        ),
      ),
    ];
  }

  List<Widget> support(Json contact) {
    final choice = selection.isEmpty ? 'All' : selection;
    return [
      heading(
        'Support',
        label: 'New ticket',
        action: canCreate('tickets')
            ? () => createRelated('tickets', {
                'contact_id': {'id': id, 'name': recordTitle(contact)},
              })
            : null,
      ),
      choiceRow(
        ['All', 'Open', 'Pending', 'Closed'],
        choice,
        (value) => setState(() => selection = value),
      ),
      rows(
        'tickets',
        'No linked tickets',
        (items) => related('tickets', items),
        filter: choice,
      ),
    ];
  }

  List<Widget> files(bool update, String web) => [
    heading('Files', label: 'Upload', action: update ? upload : null),
    rows(
      'files',
      'No attachments',
      (items) => [
        for (final file in items)
          RecordTile(
            title: recordTitle(file),
            subtitle: [
              labelOf(file['size']) == null ? null : '${file['size']} bytes',
              labelOf(file['subtitle']),
            ].nonNulls.join(' · '),
            icon: Icons.insert_drive_file_outlined,
            onTap: busy ? null : () => download(file),
            trailing: PopupMenuButton<String>(
              tooltip: 'File actions',
              enabled: !busy,
              onSelected: (action) => unawaited(
                action == 'download'
                    ? download(file)
                    : fileAction(action, file),
              ),
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'download', child: Text('Download')),
                if (update)
                  PopupMenuItem(
                    value: 'visibility',
                    child: Text(
                      file['visible'] == true
                          ? 'Hide from customer'
                          : 'Share with customer',
                    ),
                  ),
                if (update)
                  const PopupMenuItem(
                    value: 'delete',
                    child: Text('Delete file'),
                  ),
              ],
            ),
          ),
      ],
    ),
  ];

  List<Widget> conversations(String web) => [
    heading('Conversations'),
    rows(
      'conversations',
      'No linked conversations',
      (items) => related(
        'conversations',
        items,
        onOpen: (_) =>
            mutate('', () => openLink('$web?tab=conversations'), reload: false),
      ),
    ),
    Align(
      alignment: Alignment.centerLeft,
      child: TextButton(
        onPressed: () =>
            mutate('', () => openLink('/admin/inbox/channels'), reload: false),
        child: const Text('Connect an account'),
      ),
    ),
  ];

  List<Widget> related(
    String resource,
    List<Json> items, {
    ValueChanged<Json>? onOpen,
  }) => [
    for (final item in items)
      RecordTile(
        title: recordTitle(item),
        subtitle: labelOf(
          item['subtitle'] ?? item['due_date'] ?? item['email'],
        ),
        trailing: labelOf(item['status']) == null
            ? null
            : Pill(display(item['status'])),
        onTap: () =>
            onOpen == null ? widget.open(resource, item['id']) : onOpen(item),
      ),
  ];

  Widget rows(
    String section,
    String empty,
    List<Widget> Function(List<Json>) render, {
    String? filter,
  }) => _ContactRows(
    key: ValueKey((id, section, filter, revision)),
    api: widget.api,
    path: '$path/tabs/$section',
    empty: empty,
    render: render,
    filter: filter,
  );
}

class _ContactRows extends StatefulWidget {
  const _ContactRows({
    required this.api,
    required this.path,
    required this.empty,
    required this.render,
    this.filter,
    super.key,
  });
  final CrmRepository api;
  final String path;
  final String empty;
  final List<Widget> Function(List<Json>) render;
  final String? filter;

  @override
  State<_ContactRows> createState() => _ContactRowsState();
}

class _ContactRowsState extends State<_ContactRows> {
  final List<Json> items = [];
  bool busy = true;
  bool more = false;
  Object? error;
  int page = 1;

  @override
  void initState() {
    super.initState();
    unawaited(fetch());
  }

  Future<void> fetch() async {
    if (!busy) setState(() => busy = true);
    try {
      final stream = widget.api.watch(
        widget.path,
        query: {'page': page, 'filter': ?widget.filter},
      );
      final snapshot = await stream.last as Map;
      if (!mounted) return;
      setState(() {
        items.addAll(rowsOf(snapshot['data']));
        more = snapshot['has_more'] == true;
        page++;
        busy = false;
        error = null;
      });
    } catch (exception) {
      if (mounted)
        setState(() {
          busy = false;
          error = exception;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tiles = widget.render(items);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...tiles,
        if (busy)
          const LinearProgressIndicator()
        else if (error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Surface(
              child: ListTile(
                title: const Text('Couldn’t load records'),
                subtitle: Text(errorText(error!)),
                trailing: IconButton(
                  onPressed: fetch,
                  icon: const Icon(Icons.refresh),
                  tooltip: 'Retry',
                ),
              ),
            ),
          )
        else if (tiles.isEmpty)
          Surface(child: Text(widget.empty)),
        if (more && !busy && error == null)
          TextButton(onPressed: fetch, child: const Text('Load more')),
      ],
    );
  }
}

class _ActivityEditor extends StatefulWidget {
  const _ActivityEditor({this.row});
  final Json? row;

  @override
  State<_ActivityEditor> createState() => _ActivityEditorState();
}

class _ActivityEditorState extends State<_ActivityEditor> {
  late final input = TextEditingController(
    text: widget.row?['title']?.toString(),
  );
  String kind = 'note';
  late bool private = widget.row?['private'] == true;

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.row == null ? 'Log activity' : 'Edit note'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.row == null)
            DropdownButtonFormField<String>(
              initialValue: kind,
              decoration: const InputDecoration(labelText: 'Type'),
              items: [
                for (final type in ['note', 'call', 'meeting', 'activity'])
                  DropdownMenuItem(value: type, child: Text(pretty(type))),
              ],
              onChanged: (value) => setState(() => kind = value ?? 'note'),
            ),
          TextField(
            controller: input,
            maxLines: 4,
            maxLength: kind == 'note' ? 10000 : 5000,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Description'),
          ),
          if (kind == 'note' &&
              (widget.row == null || widget.row?['private'] == true))
            SwitchListTile(
              title: const Text('Private note'),
              value: private,
              onChanged: (value) => setState(() => private = value),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: input.text.trim().isEmpty
            ? null
            : () => Navigator.pop(context, {
                'kind': kind,
                'body': input.text.trim(),
                if (kind == 'note') 'private': private,
              }),
        child: const Text('Save'),
      ),
    ],
  );
}

class _PortalAccess extends StatefulWidget {
  const _PortalAccess({required this.api, required this.path});
  final CrmRepository api;
  final String path;

  @override
  State<_PortalAccess> createState() => _PortalState();
}

class _PortalState extends State<_PortalAccess> {
  final password = TextEditingController();
  final confirmation = TextEditingController();
  Json? state;
  Set<String> selected = {};
  bool busy = true;
  Object? error;

  @override
  void initState() {
    super.initState();
    unawaited(update());
  }

  @override
  void dispose() {
    password.dispose();
    confirmation.dispose();
    super.dispose();
  }

  Future<void> update([String? action]) async {
    if (!busy)
      setState(() {
        busy = true;
        error = null;
      });
    try {
      final result =
          await widget.api.session.call(
                widget.path,
                method: action == null ? 'GET' : 'POST',
                data: action == null
                    ? null
                    : {
                        'action': action,
                        if (action == 'permissions')
                          'permissions': selected.toList(),
                        if (action == 'password') ...{
                          'password': password.text,
                          'password_confirmation': confirmation.text,
                        },
                      },
              )
              as Json;
      if (!mounted) return;
      setState(() {
        state = result;
        selected = (result['selected'] as List)
            .map((item) => item.toString())
            .toSet();
        busy = false;
        error = null;
      });
      if (action == 'password') {
        password.clear();
        confirmation.clear();
      }
      if (action != null)
        toast(
          context,
          action == 'invite'
              ? 'Portal invitation sent'
              : 'Portal access updated',
        );
    } catch (exception) {
      if (!mounted) return;
      setState(() {
        busy = false;
        error = exception;
      });
      toast(context, errorText(exception));
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: FractionallySizedBox(
      heightFactor: .84,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        children: [
          Text('Portal access', style: Theme.of(context).textTheme.titleLarge),
          if (busy) const LinearProgressIndicator(),
          if (error != null)
            Text(
              errorText(error!),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (state == null && !busy)
            TextButton(onPressed: update, child: const Text('Retry')),
          if (state case final Json model) ...[
            ListTile(
              title: Text(display(model['status'])),
              trailing: Switch(
                value: model['approved'] == true,
                onChanged: busy
                    ? null
                    : (value) => update(value ? 'approve' : 'revoke'),
              ),
            ),
            OutlinedButton(
              onPressed: busy ? null : () => update('invite'),
              child: const Text('Send invitation or reset link'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: password,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'New password'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: confirmation,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Confirm password'),
            ),
            TextButton(
              onPressed: busy ? null : () => update('password'),
              child: const Text('Set password'),
            ),
            Text(
              model['customized'] == true
                  ? 'Custom permissions'
                  : 'Default permissions',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            for (final permission
                in (model['available'] as List).cast<String>())
              CheckboxListTile(
                title: Text(permission),
                value: selected.contains(permission),
                onChanged: busy
                    ? null
                    : (enabled) {
                        setState(
                          () => enabled == true
                              ? selected.add(permission)
                              : selected.remove(permission),
                        );
                      },
              ),
            FilledButton(
              onPressed: busy ? null : () => update('permissions'),
              child: const Text('Save custom permissions'),
            ),
            TextButton(
              onPressed: busy ? null : () => update('defaults'),
              child: const Text('Restore defaults'),
            ),
          ],
        ],
      ),
    ),
  );
}
