import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../core/session.dart';
import '../data/repository.dart';
import '../shared/widgets.dart';
import 'form.dart';

class Workspace extends StatelessWidget {
  const Workspace({
    required this.session,
    this.section,
    this.record,
    super.key,
  });
  final Session session;
  final String? section, record;
  @override
  Widget build(BuildContext context) {
    final api = CrmRepository(session);
    final menu = session.menu;
    final current = section ?? 'dashboard';
    final selected = menu.where((r) => r.name == current).firstOrNull;
    final repo = GenericResourceRepository(api, current);
    void go(String destination) => context.go(
      destination == 'dashboard' ? '/' : '/${Uri.encodeComponent(destination)}',
    );
    Future<void> edit(Json? row, VoidCallback reload) async {
      try {
        final fields = await repo.fields(row != null);
        if (!context.mounted) return;
        final saved = await Navigator.push<bool>(
          context,
          MaterialPageRoute(builder: (_) => RecordForm(repo, fields, row)),
        );
        if (saved == true && context.mounted) reload();
      } catch (e) {
        if (context.mounted) toast(context, errorText(e));
      }
    }

    Widget listing() => ReadPanel(
      identity: current,
      load: () => repo.list(1, ''),
      render: (data, reload) => ListView(
        children: [
          if (session.bootstrap['permissions']?[current]?['create'] == true)
            ListTile(
              leading: const Icon(Icons.add),
              title: const Text('New record'),
              onTap: () => edit(null, reload),
            ),
          for (final row in data['data'])
            ListTile(
              title: Text(recordTitle(row)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push(
                '/resources/${Uri.encodeComponent(current)}/${Uri.encodeComponent(row['id'].toString())}',
              ),
            ),
          IconButton(
            tooltip: 'Reload',
            onPressed: reload,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
    );
    Widget detail() => ReadPanel(
      identity: '$current/$record',
      load: () => repo.detail(record!),
      render: (row, reload) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            recordTitle(row),
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          Wrap(
            children: [
              TextButton.icon(
                onPressed: () => edit(row, reload),
                icon: const Icon(Icons.edit),
                label: const Text('Edit'),
              ),
              IconButton(
                tooltip: 'Reload',
                onPressed: reload,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          for (final e in (row as Json).entries)
            ListTile(
              title: Text(pretty(e.key)),
              subtitle: Text(display(e.value)),
            ),
        ],
      ),
    );
    final width = MediaQuery.sizeOf(context).width;
    final pages = [
      'dashboard',
      for (final name in ['leads', 'tasks', 'invoices'])
        if (menu.any((r) => r.name == name)) name,
    ];
    String label(String key) =>
        menu.where((r) => r.name == key).firstOrNull?.label ?? pretty(key);
    final index = pages.indexOf(current);
    final body = selected != null
        ? (record == null
              ? listing()
              : width >= 1000
              ? Row(
                  children: [
                    Expanded(child: listing()),
                    const VerticalDivider(),
                    Expanded(child: detail()),
                  ],
                )
              : detail())
        : current == 'dashboard'
        ? ReadPanel(
            identity: session.epoch,
            load: () => api.watch('flutter/v1/dashboard'),
            render: (data, reload) => ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (final w in data['widgets'])
                  Card(
                    child: ListTile(
                      title: Text(w['title']),
                      subtitle: Text(
                        (w['totals'] as Map).entries
                            .map((e) => '${pretty(e.key)}  ${display(e.value)}')
                            .join('\n'),
                      ),
                    ),
                  ),
                for (final t in data['due_today'])
                  ListTile(
                    title: Text(t['title']),
                    subtitle: const Text('Due today'),
                    onTap: menu.any((r) => r.name == 'tasks')
                        ? () => context.push('/resources/tasks/${t['id']}')
                        : null,
                  ),
                for (final r in menu)
                  ListTile(
                    title: Text(r.label),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => go(r.name),
                  ),
              ],
            ),
          )
        : const StatePanel('Unavailable');
    return Scaffold(
      appBar: AppBar(
        title: Text(label(current)),
        actions: [
          if (session.offline) const StatusBadge('Offline'),
          IconButton(
            tooltip: 'Sync queued edits',
            icon: const Icon(Icons.sync),
            onPressed: () async {
              try {
                final failures = await syncEdits(api);
                if (context.mounted) {
                  toast(
                    context,
                    failures.isEmpty
                        ? 'Edits synced'
                        : 'Rejected edits: ${failures.join(', ')}',
                  );
                }
              } catch (e) {
                if (context.mounted) toast(context, errorText(e));
              }
            },
          ),
        ],
      ),
      drawer: Drawer(
        child: SafeArea(
          child: ListView(
            children: [
              ListTile(title: Text(session.name)),
              for (final r in ['dashboard', ...menu.map((m) => m.name)])
                ListTile(
                  title: Text(label(r)),
                  onTap: () {
                    Navigator.pop(context);
                    go(r);
                  },
                ),
              if (session.remember)
                SwitchListTile(
                  title: const Text('Biometric unlock'),
                  value: session.biometric,
                  onChanged: (v) async {
                    try {
                      await session.enableBiometric(v);
                    } catch (e) {
                      if (context.mounted) toast(context, errorText(e));
                    }
                  },
                ),
              ListTile(
                title: const Text('Sign out'),
                onTap: () async {
                  try {
                    await session.logout();
                  } catch (e) {
                    if (context.mounted) toast(context, errorText(e));
                  }
                },
              ),
            ],
          ),
        ),
      ),
      body: width >= 650 && pages.length >= 2
          ? Row(
              children: [
                NavigationRail(
                  selectedIndex: index < 0 ? null : index,
                  labelType: NavigationRailLabelType.all,
                  onDestinationSelected: (i) => go(pages[i]),
                  destinations: [
                    for (final p in pages)
                      NavigationRailDestination(
                        icon: Icon(_icon(p)),
                        label: Text(label(p)),
                      ),
                  ],
                ),
                Expanded(child: body),
              ],
            )
          : body,
      bottomNavigationBar: width < 650 && pages.length >= 2 && index >= 0
          ? NavigationBar(
              selectedIndex: index,
              onDestinationSelected: (i) => go(pages[i]),
              destinations: [
                for (final p in pages)
                  NavigationDestination(icon: Icon(_icon(p)), label: label(p)),
              ],
            )
          : null,
    );
  }

  IconData _icon(String key) => switch (key) {
    'leads' => Icons.people_outline,
    'tasks' => Icons.task_alt,
    'invoices' => Icons.receipt_long,
    _ => Icons.dashboard_outlined,
  };
}
