import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/extension_registry.dart';
import '../core/module_visibility.dart';
import '../core/session.dart';
import '../data/repository.dart';
import '../shared/app_link_opener.dart';
import '../shared/formatters.dart';
import '../shared/record_inputs.dart';
import '../shared/surfaces.dart';
import '../shared/widgets.dart';
import 'dashboard.dart';
import 'quote_wizard_screen.dart';
import '../i18n/app_strings.dart';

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
  final Future<void> Function(Json row, List<Json>? fields) edit;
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
            ? error.message ?? tr('Document operation failed.')
            : errorText(error),
      );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> openLink(String path) async {
    final origin = Uri.parse(session.server);
    final url = origin.resolve(path);
    if (url.origin != origin.origin) {
      throw FormatException(tr('Couldn’t open the CRM page.'));
    }
    await AppLinkOpener.openCrmPath(context, session, url.toString());
  }

  Future<bool> confirm(String title, String button) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('Cancel')),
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
      if (!await AppLinkOpener.openOsScheme(
        context,
        Uri(scheme: 'mailto', path: email),
      )) {
        throw FormatException(tr('No email app is available.'));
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
      title: tr('Link a company'),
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
    if (!await confirm('Unlink ${optionLabel(row)}?', 'Unlink') || !mounted) {
      return;
    }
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
    if (action == 'pin') {
      final pinned = row['pinned'] != true;
      await mutate(pinned ? 'Note pinned' : 'Note unpinned', () async {
        await session.call(
          '$path/notes/${row['id']}',
          method: 'PATCH',
          data: {'pinned': pinned},
        );
      });
      return;
    }
    if (!await confirm('Delete this note?', 'Delete') || !mounted) return;
    await mutate('Note deleted', () async {
      await session.call('$path/notes/${row['id']}', method: 'DELETE');
    });
  }

  Future<void> upload(int limit) => mutate('', () async {
    final document = await _documents.invokeMapMethod<String, dynamic>('pick');
    if (document == null || !mounted) return;
    final bytes = document['bytes'] as Uint8List;
    if (bytes.length > limit) {
      throw FormatException(
        tr('The CRM accepts files up to {0} KB.', [(limit / 1024).floor()]),
      );
    }
    await session.call(
      '$path/attachments',
      method: 'POST',
      data: {
        'uploads[]': MultipartFile.fromBytes(
          bytes,
          filename: document['name'] as String,
        ),
      },
      options: Options(contentType: 'multipart/form-data'),
    );
    if (mounted) toast(context, tr('File uploaded'));
  });

  Future<void> download(Json row) => mutate('', () async {
    if ((row['size'] as num? ?? 0) > 25000000) {
      throw FormatException(
        tr('Files over 25 MB can be downloaded in the web CRM.'),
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
    if (saved == true && mounted) toast(context, tr('File saved'));
  }, reload: false);

  Future<void> fileAction(String action, Json row) async {
    if (action == 'delete' &&
        (!await confirm('Delete this file?', 'Delete') || !mounted)) {
      return;
    }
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
      final visibility = session.moduleVisibility;
      final model = data as Json;
      final row = Json.from(model['record'] as Map);
      bool tabAllowed(String title) {
        return switch (title) {
          'Tasks' => visibility.isVisible('tasks', ModuleSection.relatedTabs),
          'Sales' =>
            visibility.isVisible('deals', ModuleSection.relatedTabs) ||
                visibility.isVisible('documents', ModuleSection.relatedTabs),
          'Billing' =>
            visibility.isVisible('invoices', ModuleSection.relatedTabs) ||
                visibility.isVisible('payments', ModuleSection.relatedTabs) ||
                visibility.isVisible(
                  'credit_notes',
                  ModuleSection.relatedTabs,
                ) ||
                visibility.isVisible(
                  'recurring_invoices',
                  ModuleSection.relatedTabs,
                ),
          'Support' => visibility.isVisible(
            'tickets',
            ModuleSection.relatedTabs,
          ),
          'Conversations' => visibility.isVisible(
            'inbox',
            ModuleSection.relatedTabs,
          ),
          _ => true,
        };
      }

      final available = (model['tabs'] as List? ?? const [])
          .map((name) => name.toString().toLowerCase())
          .toSet();
      final extSlots = AppExtensionRegistry.instance.recordSlots(
        session,
        'contacts',
      );
      final extSlotTitles = {
        for (final slot in extSlots)
          if (!slot.id.toLowerCase().contains('ai') ||
              (visibility.isVisible('ai_assistant', ModuleSection.ai) &&
                  visibility.isVisible('contacts', ModuleSection.ai)))
            slot.title: slot,
      };
      final visibleTabs = [
        for (final key in available)
          if (_tabs.where((item) => item.toLowerCase() == key).firstOrNull
              case final String title)
            if (tabAllowed(title)) title,
        ...extSlotTitles.keys,
      ];
      final shown = visibleTabs.contains(tab) ? tab : 'Overview';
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
            header(model, row),
            const SizedBox(height: 10),
            ...stats(model),
            const SizedBox(height: 10),
            choiceRow(visibleTabs, shown, changeTab),
            if (busy) const LinearProgressIndicator(),
            const SizedBox(height: 10),
            if (extSlotTitles[shown] case final ExtensionRecordSlot slot)
              AppExtensionRegistry.instance.buildRecordSlot(
                    slot,
                    context,
                    ExtensionHostContext(
                      session: session,
                      openForm: (res, {prefill = const {}, initialStep = 0}) =>
                          widget.create(res, prefill),
                      openRecord: widget.open,
                    ),
                    'contacts',
                    id,
                    row,
                  ) ??
                  const SizedBox.shrink()
            else
              ...switch (shown) {
                'Tasks' => tasks(row),
                'Sales' => sales(model, row),
                'Billing' => billing(model, web),
                'Support' => support(row),
                'Files' => files(
                  update,
                  (model['max_file_bytes'] as num?)?.toInt() ?? 25000000,
                  web,
                ),
                'Conversations' => conversations(model, web),
                _ => overview(model, row, web),
              },
          ],
        ),
      );
    },
  );

  Widget header(Json model, Json row) {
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
              label: Text(bookmarked ? tr('Bookmarked') : tr('Bookmark')),
            ),
            OutlinedButton.icon(
              onPressed: emailAddress == null
                  ? null
                  : () => email(emailAddress),
              icon: const Icon(Icons.mail_outline),
              label: Text(tr('Email')),
            ),
            for (final action in AppExtensionRegistry.instance.recordActions(
              session,
              'contacts',
            ))
              OutlinedButton.icon(
                onPressed: busy
                    ? null
                    : () => action.onTap(
                        context,
                        ExtensionHostContext(
                          session: session,
                          openForm:
                              (res, {prefill = const {}, initialStep = 0}) =>
                                  widget.create(res, prefill),
                          openRecord: widget.open,
                        ),
                        'contacts',
                        id,
                        row,
                      ),
                icon: Icon(action.icon, size: 18),
                label: Text(action.label),
              ),
            PopupMenuButton<String>(
              tooltip: tr('Contact actions'),
              enabled: !busy,
              onSelected: (action) async {
                switch (action) {
                  case 'edit':
                    await editContact(model, row);
                    if (mounted) setState(() => revision++);
                  case 'deal':
                    await widget.create('deals', {
                      'contact_id': {'id': id, 'name': model['name']},
                    });
                    if (mounted) setState(() => revision++);
                  case 'quote':
                    final saved = await openQuoteWizard(
                      context,
                      session,
                      entityType: 'contact',
                      entityId: int.tryParse(id),
                      lockBillingParty: true,
                    );
                    if (saved != null && mounted) setState(() => revision++);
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
                  case 'layout':
                    await showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      showDragHandle: true,
                      useSafeArea: true,
                      builder: (_) =>
                          _ContactLayout(api: widget.api, path: '$path/layout'),
                    );
                    if (mounted) setState(() => revision++);
                  case 'impersonate':
                    await mutate(
                      '',
                      () => openLink(model['impersonate_url'].toString()),
                      reload: false,
                    );
                  case 'delete':
                    await delete();
                }
              },
              itemBuilder: (_) => [
                if (permissions)
                  PopupMenuItem(value: 'edit', child: Text(tr('Edit contact'))),
                if (canCreate('deals') &&
                    session.moduleVisibility.isVisible(
                      'deals',
                      ModuleSection.relatedTabs,
                    ))
                  PopupMenuItem(value: 'deal', child: Text(tr('Create deal'))),
                if (canCreate('documents') &&
                    session.moduleVisibility.isVisible(
                      'documents',
                      ModuleSection.relatedTabs,
                    ))
                  PopupMenuItem(
                    value: 'quote',
                    child: Text(tr('Create quote')),
                  ),
                if (permissions && model['portal'] != null)
                  PopupMenuItem(
                    value: 'portal',
                    child: Text(tr('Portal access')),
                  ),
                if (model['can_customize'] == true)
                  PopupMenuItem(
                    value: 'layout',
                    child: Text(tr('Customize page')),
                  ),
                if (model['impersonate_url'] != null)
                  PopupMenuItem(
                    value: 'impersonate',
                    child: Text(tr('Login as contact')),
                  ),
                if (model['can_delete'] == true)
                  PopupMenuItem(
                    value: 'delete',
                    child: Text(tr('Delete contact')),
                  ),
              ],
              icon: const Icon(Icons.more_horiz),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> editContact(Json model, Json row) async {
    final fields = model['edit_fields'] == null
        ? null
        : rowsOf(model['edit_fields']);
    await widget.edit(row, fields);
  }

  List<Widget> stats(Json model) {
    final visibility = session.moduleVisibility;
    final currency =
        model['currency']?.toString() ??
        session.bootstrap['currency']?.toString();
    final metrics = (model['stats'] as Map? ?? const {}).entries.where((entry) {
      return switch (entry.key.toString()) {
        'outstanding' || 'paid' =>
          visibility.isVisible('invoices', ModuleSection.relatedTabs) ||
              visibility.isVisible('payments', ModuleSection.relatedTabs),
        'deals' => visibility.isVisible('deals', ModuleSection.relatedTabs),
        'tickets' => visibility.isVisible('tickets', ModuleSection.relatedTabs),
        _ => true,
      };
    }).toList();
    const labels = {
      'outstanding': 'Outstanding',
      'paid': 'Paid this year',
      'deals': 'Open deals',
      'tickets': 'Open tickets',
    };
    return [
      for (var index = 0; index < metrics.length; index += 2)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            spacing: 8,
            children: [
              for (final entry in metrics.skip(index).take(2))
                Expanded(
                  child: MetricCard(
                    tr(labels[entry.key] ?? pretty(entry.key.toString())),
                    (entry.key == 'outstanding' || entry.key == 'paid')
                        ? MoneyFormatter.format(entry.value, currency: currency)
                        : display(entry.value),
                  ),
                ),
              if (index == metrics.length - 1)
                const Expanded(child: SizedBox.shrink()),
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
            label: Text(trLabel(choice)),
            selected: choice == active,
            onSelected: (_) => select(choice),
          ),
      ],
    ),
  );

  bool canCreate(String resource) =>
      session.moduleVisibility.isVisible(resource, ModuleSection.any) &&
      session.moduleVisibility.isVisible(resource, ModuleSection.quickCreate) &&
      session.bootstrap['permissions']?[resource]?['create'] == true;

  Widget heading(String title, {String? label, VoidCallback? action}) => Row(
    children: [
      Expanded(
        child: Text(
          trLabel(title),
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
      if (label != null && action != null)
        TextButton.icon(
          onPressed: busy ? null : action,
          icon: const Icon(Icons.add, size: 18),
          label: Text(trLabel(label)),
        ),
    ],
  );

  bool sendingVerification = false;

  Future<void> sendVerification() async {
    if (sendingVerification) return;
    setState(() => sendingVerification = true);
    try {
      await widget.api.session.call(
        '$path/portal',
        method: 'POST',
        data: {'action': 'verify_email'},
      );
      if (mounted) toast(context, tr('Verification email sent'));
    } catch (error) {
      if (mounted) toast(context, errorText(error));
    } finally {
      if (mounted) setState(() => sendingVerification = false);
    }
  }

  Widget cell(String key, Object? value, {bool copy = false}) => ListTile(
    dense: true,
    contentPadding: EdgeInsets.zero,
    title: Text(trLabel(key)),
    subtitle: Text(display(value)),
    trailing: copy && labelOf(value) != null
        ? IconButton(
            tooltip: tr('Copy {0}', [key.toLowerCase()]),
            icon: const Icon(Icons.copy_outlined, size: 17),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: display(value)));
              if (mounted) toast(context, tr('{0} copied', [key]));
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
    final panels = <String, List<Widget>>{
      if (model['companies'] == true)
        'companies::companies': [
          heading(
            'Companies',
            label: tr('Link company'),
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
                child: Text(tr('Create company')),
              ),
            ),
          rows(
            'companies',
            'No linked companies',
            (items) => [
              for (final company in {
                ...{
                  for (final item in items) optionValue(item).toString(): item,
                },
                ...addedCompanies,
              }.values)
                if (!hiddenCompanies.contains(optionValue(company).toString()))
                  RecordTile(
                    title: optionLabel(company),
                    subtitle: labelOf(company['email']),
                    onTap: () => widget.open('companies', optionValue(company)),
                    trailing: update
                        ? PopupMenuButton<String>(
                            tooltip: tr('Company actions'),
                            enabled: !busy,
                            onSelected: (_) =>
                                unawaited(unlinkCompany(company)),
                            itemBuilder: (_) => [
                              PopupMenuItem(
                                value: 'unlink',
                                child: Text(tr('Unlink company')),
                              ),
                            ],
                          )
                        : null,
                  ),
            ],
          ),
        ],
      'core::activity-log': [
        heading(
          'Activity',
          label: tr('Log activity'),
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
      ],
      'core::pinned-note': [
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
                trailing:
                    note['can_update'] == true ||
                        note['can_delete'] == true ||
                        note['can_pin'] == true
                    ? PopupMenuButton<String>(
                        tooltip: tr('Note actions'),
                        onSelected: (action) =>
                            unawaited(noteAction(action, note)),
                        itemBuilder: (_) => [
                          if (note['can_update'] == true)
                            PopupMenuItem(
                              value: 'edit',
                              child: Text(tr('Edit note')),
                            ),
                          if (note['can_pin'] == true)
                            PopupMenuItem(
                              value: 'pin',
                              child: Text(
                                note['pinned'] == true
                                    ? tr('Unpin note')
                                    : tr('Pin note'),
                              ),
                            ),
                          if (note['can_delete'] == true)
                            PopupMenuItem(
                              value: 'delete',
                              child: Text(tr('Delete note')),
                            ),
                        ],
                      )
                    : null,
              ),
          ],
        ),
      ],
      if ((model['tabs'] as List? ?? const []).contains('conversations'))
        'messaging::conversations': conversations(model, web),
      'core::details': [
        heading(
          'Details',
          label: tr('Edit'),
          action: update
              ? () async {
                  await editContact(model, row);
                  if (mounted) setState(() => revision++);
                }
              : null,
        ),
        Surface(
          child: Column(
            children: [
              cell('Name', model['name']),
              cell('Email', row['email'], copy: true),
              if (labelOf(model['owner'] ?? row['user']) == null && update)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('Owner')),
                  subtitle: Text(tr('Assign owner')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    await editContact(model, row);
                    if (mounted) setState(() => revision++);
                  },
                )
              else
                cell('Owner', model['owner'] ?? row['user']),
              cell('Phone', row['phone'], copy: true),
              cell('Job title', row['job_title']),
              if (row['tags'] is List && (row['tags'] as List).isNotEmpty)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tr('Tags')),
                      Wrap(
                        spacing: 6,
                        children: [
                          for (final tag in row['tags'] as List)
                            Chip(label: Text(optionLabel(tag))),
                        ],
                      ),
                    ],
                  ),
                )
              else
                cell('Tags', row['tags']),
              cell('Address', address.isEmpty ? null : address),
              if (address.isNotEmpty)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () =>
                        unawaited(AppLinkOpener.openMaps(context, address)),
                    child: Text(tr('Open in maps')),
                  ),
                ),
              cell('Locale', model['locale'] ?? 'Workspace default'),
              for (final field in rowsOf(model['detail_fields']))
                cell(field['label'].toString(), field['value']),
            ],
          ),
        ),
      ],
      if (model['portal'] != null)
        'frontend::portal-access': [
          Surface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                cell('Customer portal', model['portal']),
                if (model['portal_email_verified'] == false)
                  Text(tr('Email not verified')),
                if (model['can_send_portal_verification'] == true)
                  TextButton(
                    onPressed: sendingVerification ? null : sendVerification,
                    child: Text(tr('Send verification email')),
                  ),
              ],
            ),
          ),
        ],
    };
    final order = <String>{
      ...(model['section_order'] as List? ?? []).whereType<String>(),
      ...panels.keys,
    };
    final hidden = (model['hidden_sections'] as List? ?? []).toSet();
    return [
      for (final key in order)
        if (!hidden.contains(key)) ...?panels[key],
    ];
  }

  List<Widget> tasks(Json contact) {
    final choice = selection.isEmpty ? 'All' : selection;
    return [
      heading(
        'Tasks',
        label: tr('Add task'),
        action: canCreate('tasks')
            ? () => createRelated('tasks', {
                'taskable': {
                  'type': 'contacts',
                  'id': {'id': id, 'name': recordTitle(contact)},
                },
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

  List<Widget> sales(Json model, Json contact) {
    final visibility = session.moduleVisibility;
    final options = [
      if (model['show_deals'] != false &&
          visibility.isVisible('deals', ModuleSection.relatedTabs))
        'Deals',
      if (model['documents'] == true &&
          visibility.isVisible('documents', ModuleSection.relatedTabs)) ...[
        'Quotes',
        'Estimates',
      ],
    ];
    final choice = options.contains(selection)
        ? selection
        : options.firstOrNull;
    return [
      heading(
        'Sales',
        label: choice == 'Deals' ? tr('Create deal') : tr('Create quote'),
        action: choice == 'Deals' && canCreate('deals')
            ? () => createRelated('deals', {
                'contact_id': {'id': id, 'name': recordTitle(contact)},
              })
            : choice != null && choice != 'Deals' && canCreate('documents')
            ? () async {
                final saved = await openQuoteWizard(
                  context,
                  session,
                  entityType: 'contact',
                  entityId: int.tryParse(id),
                  initialType: choice == 'Estimates' ? 'estimate' : 'quote',
                  lockBillingParty: true,
                );
                if (saved != null && mounted) setState(() => revision++);
              }
            : null,
      ),
      if (options.length > 1)
        choiceRow(
          options,
          choice ?? '',
          (value) => setState(() => selection = value),
        ),
      if (choice != null)
        rows(
          choice.toLowerCase(),
          'No linked ${choice.toLowerCase()}',
          (items) => related(choice == 'Deals' ? 'deals' : 'documents', items),
        ),
    ];
  }

  List<Widget> billing(Json model, String web) {
    final visibility = session.moduleVisibility;
    final options = [
      if (model['show_invoices'] != false) ...[
        if (visibility.isVisible('invoices', ModuleSection.relatedTabs))
          'Invoices',
        if (visibility.isVisible('payments', ModuleSection.relatedTabs))
          'Payments',
      ],
      if (model['show_credit_notes'] == true &&
          visibility.isVisible('credit_notes', ModuleSection.relatedTabs))
        'Credit notes',
      if (model['recurring_invoices'] == true &&
          visibility.isVisible('recurring_invoices', ModuleSection.relatedTabs))
        'Recurring invoices',
    ];
    final choice = options.contains(selection)
        ? selection
        : options.firstOrNull ?? 'Invoices';
    final resource = switch (choice) {
      'Payments' => 'payments',
      'Credit notes' => 'credit-notes',
      'Recurring invoices' => 'recurring-invoices',
      _ => 'invoices',
    };
    return [
      heading(
        'Billing',
        label: tr('New invoice'),
        action:
            canCreate('invoices') &&
                visibility.isVisible('invoices', ModuleSection.relatedTabs)
            ? () => createRelated('invoices', {
                'billing_party': {
                  'type': 'contact',
                  'id': {'id': id, 'name': model['name']},
                },
              })
            : null,
      ),
      if (options.isNotEmpty)
        choiceRow(
          options,
          choice,
          (value) => setState(() => selection = value),
        ),
      if (options.isNotEmpty)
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
        label: tr('New ticket'),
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

  List<Widget> files(bool update, int limit, String web) => [
    heading(
      'Files',
      label: tr('Upload'),
      action: update ? () => upload(limit) : null,
    ),
    rows(
      'files',
      'No attachments',
      (items) => [
        for (final file in items)
          RecordTile(
            title: recordTitle(file),
            subtitle: [
              labelOf(file['size']) == null
                  ? null
                  : tr('{0} bytes', [file['size']]),
              labelOf(file['subtitle']),
            ].nonNulls.join(' · '),
            icon: Icons.insert_drive_file_outlined,
            onTap: busy ? null : () => download(file),
            trailing: PopupMenuButton<String>(
              tooltip: tr('File actions'),
              enabled: !busy,
              onSelected: (action) => unawaited(
                action == 'download'
                    ? download(file)
                    : fileAction(action, file),
              ),
              itemBuilder: (_) => [
                PopupMenuItem(value: 'download', child: Text(tr('Download'))),
                if (update)
                  PopupMenuItem(
                    value: 'visibility',
                    child: Text(
                      file['visible'] == true
                          ? tr('Hide from customer')
                          : tr('Share with customer'),
                    ),
                  ),
                if (update)
                  PopupMenuItem(
                    value: 'delete',
                    child: Text(tr('Delete file')),
                  ),
              ],
            ),
          ),
      ],
    ),
  ];

  List<Widget> conversations(Json model, String web) => [
    heading('Conversations'),
    rows(
      'conversations',
      'No linked conversations',
      (items) => related(
        'conversations',
        items,
        onOpen: (entry) => mutate(
          '',
          () => openLink('/admin/inbox?conversation_id=${entry['id']}'),
          reload: false,
        ),
      ),
    ),
    if (model['noted_schedules'] == true) ...[
      heading('Scheduled messages'),
      rows(
        'scheduled',
        'No scheduled messages',
        (items) => related(
          'scheduled',
          items,
          onOpen: (_) => mutate(
            '',
            () => openLink('$web?tab=conversations'),
            reload: false,
          ),
        ),
      ),
    ],
    if (model['connect_url'] case final String url)
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: () => mutate('', () => openLink(url), reload: false),
          child: Text(tr('Connect an account')),
        ),
      ),
  ];

  List<Widget> related(
    String resource,
    List<Json> items, {
    ValueChanged<Json>? onOpen,
  }) => [
    for (final item in items) ...[
      () {
        final formattedAmount = MoneyFormatter.formattedFromRow(item);
        final statusStr = labelOf(item['status']);
        final numTitle =
            const {
              'invoices',
              'credit_notes',
              'documents',
              'proposals',
              'estimates',
            }.contains(resource)
            ? DocumentNumberFormatter.format(
                item,
                fallbackLabel: recordTitle(item),
              )
            : recordTitle(item);
        final formattedDue = item['due_date'] != null
            ? formatRecordDate(item['due_date'].toString(), false, null)
            : null;
        return RecordTile(
          title: numTitle,
          subtitle: labelOf(
            item['subtitle'] ??
                item['customer_name'] ??
                item['billing_name'] ??
                formattedDue ??
                item['email'],
          ),
          trailing: (formattedAmount == null && statusStr == null)
              ? null
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  spacing: 3,
                  children: [
                    if (formattedAmount != null)
                      Text(
                        formattedAmount,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    if (statusStr != null)
                      Pill(trLabel(display(item['status']))),
                  ],
                ),
          onTap: () =>
              onOpen == null ? widget.open(resource, item['id']) : onOpen(item),
        );
      }(),
    ],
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
      if (mounted) {
        setState(() {
          busy = false;
          error = exception;
        });
      }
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
                title: Text(tr('Couldn’t load records')),
                subtitle: Text(errorText(error!)),
                trailing: IconButton(
                  onPressed: fetch,
                  icon: const Icon(Icons.refresh),
                  tooltip: tr('Retry'),
                ),
              ),
            ),
          )
        else if (tiles.isEmpty)
          Surface(child: Text(widget.empty)),
        if (more && !busy && error == null)
          TextButton(onPressed: fetch, child: Text(tr('Load more'))),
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
    title: Text(widget.row == null ? tr('Log activity') : tr('Edit note')),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.row == null)
            DropdownButtonFormField<String>(
              initialValue: kind,
              decoration: InputDecoration(labelText: tr('Type')),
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
            decoration: InputDecoration(labelText: tr('Description')),
          ),
          if (kind == 'note' &&
              (widget.row == null || widget.row?['private'] == true))
            SwitchListTile(
              title: Text(tr('Private note')),
              value: private,
              onChanged: (value) => setState(() => private = value),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr('Cancel')),
      ),
      FilledButton(
        onPressed: input.text.trim().isEmpty
            ? null
            : () => Navigator.pop(context, {
                'kind': kind,
                'body': input.text.trim(),
                if (kind == 'note') 'private': private,
              }),
        child: Text(tr('Save')),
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
    if (!busy) {
      setState(() {
        busy = true;
        error = null;
      });
    }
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
      if (action != null) {
        toast(
          context,
          action == 'invite'
              ? tr('Portal invitation sent')
              : tr('Portal access updated'),
        );
      }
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
          Text(
            tr('Portal access'),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          if (busy) const LinearProgressIndicator(),
          if (error != null)
            Text(
              errorText(error!),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (state == null && !busy)
            TextButton(onPressed: update, child: Text(tr('Retry'))),
          if (state case final Json model) ...[
            ListTile(
              title: Text(trLabel(display(model['status']))),
              trailing: Switch(
                value: model['approved'] == true,
                onChanged: busy
                    ? null
                    : (value) => update(value ? 'approve' : 'revoke'),
              ),
            ),
            OutlinedButton(
              onPressed: busy ? null : () => update('invite'),
              child: Text(tr('Send invitation or reset link')),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: password,
              obscureText: true,
              decoration: InputDecoration(labelText: tr('New password')),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: confirmation,
              obscureText: true,
              decoration: InputDecoration(labelText: tr('Confirm password')),
            ),
            TextButton(
              onPressed: busy ? null : () => update('password'),
              child: Text(tr('Set password')),
            ),
            Text(
              model['customized'] == true
                  ? tr('Custom permissions')
                  : tr('Default permissions'),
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
              child: Text(tr('Save custom permissions')),
            ),
            TextButton(
              onPressed: busy ? null : () => update('defaults'),
              child: Text(tr('Restore defaults')),
            ),
          ],
        ],
      ),
    ),
  );
}

class _ContactLayout extends StatefulWidget {
  const _ContactLayout({required this.api, required this.path});
  final CrmRepository api;
  final String path;

  @override
  State<_ContactLayout> createState() => _ContactLayoutState();
}

class _ContactLayoutState extends State<_ContactLayout> {
  Json? layout;
  Object? error;
  List<String> stats = [];
  List<String> tabs = [];
  Map<String, List<String>> sections = {};
  Set<String> hiddenStats = {};
  Set<String> hiddenSections = {};
  bool busy = true;

  @override
  void initState() {
    super.initState();
    unawaited(load());
  }

  Future<void> load({bool save = false, bool reset = false}) async {
    if (!busy) setState(() => busy = true);
    try {
      final data =
          await widget.api.session.call(
                widget.path,
                method: save || reset ? 'POST' : 'GET',
                data: reset
                    ? {'reset': true}
                    : save
                    ? {
                        'stats': stats,
                        'tabs': tabs,
                        'sections': sections.values
                            .expand((group) => group)
                            .toList(),
                        'hidden_stats': hiddenStats.toList(),
                        'hidden_sections': hiddenSections.toList(),
                      }
                    : null,
              )
              as Json;
      if (!mounted) return;
      setState(() {
        layout = data;
        stats = (data['stats'] as Map).keys.cast<String>().toList();
        tabs = (data['tabs'] as Map).keys.cast<String>().toList();
        sections = {
          for (final entry in (data['sections'] as Map).entries)
            entry.key.toString(): (entry.value['items'] as Map).keys
                .cast<String>()
                .toList(),
        };
        hiddenStats = (data['hidden_stats'] as List).cast<String>().toSet();
        hiddenSections = (data['hidden_sections'] as List)
            .cast<String>()
            .toSet();
        error = null;
        busy = false;
      });
      if (save || reset) {
        toast(
          context,
          reset ? tr('Page layout restored') : tr('Page layout saved'),
        );
      }
    } catch (exception) {
      if (!mounted) return;
      setState(() {
        error = exception;
        busy = false;
      });
      toast(context, errorText(exception));
    }
  }

  void move(List<String> order, int index, int direction) => setState(() {
    final item = order.removeAt(index);
    order.insert(index + direction, item);
  });

  Widget group(
    String title,
    Map labels,
    List<String> order, {
    Set<String>? hidden,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: Theme.of(context).textTheme.titleMedium),
      for (final (index, id) in order.indexed)
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(display(labels[id])),
          leading: hidden == null
              ? null
              : Checkbox(
                  semanticLabel: tr('Show {0}', [labels[id]]),
                  value: !hidden.contains(id),
                  onChanged: busy
                      ? null
                      : (checked) => setState(() {
                          if (checked == true) {
                            hidden.remove(id);
                          } else {
                            hidden.add(id);
                          }
                        }),
                ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: tr('Move up'),
                icon: const Icon(Icons.arrow_upward),
                onPressed: busy || index == 0
                    ? null
                    : () => move(order, index, -1),
              ),
              IconButton(
                tooltip: tr('Move down'),
                icon: const Icon(Icons.arrow_downward),
                onPressed: busy || index + 1 == order.length
                    ? null
                    : () => move(order, index, 1),
              ),
            ],
          ),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) => FractionallySizedBox(
    heightFactor: .87,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr('Customize page'),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          if (busy) const LinearProgressIndicator(),
          if (error != null)
            Text(
              errorText(error!),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (layout case final Json data)
            Expanded(
              child: ListView(
                children: [
                  group(
                    'Key figures',
                    data['stats'] as Map,
                    stats,
                    hidden: hiddenStats,
                  ),
                  group('Tabs', data['tabs'] as Map, tabs),
                  for (final entry in sections.entries)
                    group(
                      data['sections'][entry.key]['label'].toString(),
                      data['sections'][entry.key]['items'] as Map,
                      entry.value,
                      hidden: hiddenSections,
                    ),
                ],
              ),
            )
          else if (!busy)
            TextButton(onPressed: load, child: Text(tr('Retry'))),
          if (layout != null)
            Row(
              spacing: 8,
              children: [
                OutlinedButton(
                  onPressed: busy ? null : () => load(reset: true),
                  child: Text(tr('Restore defaults')),
                ),
                Expanded(
                  child: FilledButton(
                    onPressed: busy ? null : () => load(save: true),
                    child: Text(tr('Save layout')),
                  ),
                ),
              ],
            ),
        ],
      ),
    ),
  );
}
