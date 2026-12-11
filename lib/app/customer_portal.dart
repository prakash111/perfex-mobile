import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../core/session.dart';
import '../shared/formatters.dart';
import '../shared/surfaces.dart';
import '../shared/widgets.dart';
import '../i18n/app_strings.dart';

class CustomerPortalScreen extends StatefulWidget {
  const CustomerPortalScreen({required this.session, super.key});

  final Session session;

  @override
  State<CustomerPortalScreen> createState() => _CustomerPortalScreenState();
}

class _CustomerPortalScreenState extends State<CustomerPortalScreen> {
  final _page = PageStorageBucket();
  String _section = 'dashboard';
  late Future<Json> _data;
  bool _signingOut = false;

  List<Json> get _modules => _rows(
    widget.session.bootstrap['modules'],
  ).where((row) => row['key'] != 'profile').toList();

  static List<Json> _rows(Object? value) =>
      value is List ? value.whereType<Json>().toList() : const [];

  @override
  void initState() {
    super.initState();
    _data = _load();
  }

  Future<Json> _load() async =>
      await widget.session.call('flutter/v1/customer/$_section') as Json;

  void _select(String section) {
    if (_section == section) return;
    setState(() {
      _section = section;
      _data = section == 'records'
          ? Future.value(<String, dynamic>{})
          : _load();
    });
  }

  Future<void> _refresh() async {
    setState(() => _data = _load());
    try {
      await _data;
    } catch (_) {
      // The builder renders the request error and retry action.
    }
  }

  Future<void> _logout() async {
    setState(() => _signingOut = true);
    try {
      await widget.session.logout();
    } catch (_) {
      // Session.logout clears local credentials even if the server is offline.
    } finally {
      if (mounted) setState(() => _signingOut = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final records = _section != 'dashboard' && _section != 'profile';
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Text(tr('Customer Portal')),
        actions: [
          IconButton(
            tooltip: tr('Sign out'),
            onPressed: _signingOut ? null : _logout,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _section == 'profile'
            ? 2
            : records
            ? 1
            : 0,
        onDestinationSelected: (index) => _select(switch (index) {
          1 => _modules.firstOrNull?['key']?.toString() ?? 'records',
          2 => 'profile',
          _ => 'dashboard',
        }),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.home_outlined),
            label: tr('Overview'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.folder_outlined),
            label: tr('Records'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.person_outline),
            label: tr('Profile'),
          ),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            if (records && _modules.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Wrap(
                  spacing: 8,
                  children: [
                    for (final module in _modules)
                      ChoiceChip(
                        label: Text(trLabel(module['label'])),
                        selected: module['key'] == _section,
                        onSelected: (_) => _select(module['key'].toString()),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: _section == 'records'
                  ? StatePanel(tr('No customer records are available.'))
                  : FutureBuilder<Json>(
                      key: ValueKey(_section),
                      future: _data,
                      builder: (context, snapshot) {
                        if (snapshot.hasError) {
                          return StatePanel(
                            tr('Could not load this page'),
                            message: errorText(snapshot.error!),
                            action: _refresh,
                          );
                        }
                        final data = snapshot.data;
                        if (data == null) return const SkeletonList();
                        return PageStorage(
                          bucket: _page,
                          child: RefreshIndicator(
                            onRefresh: _refresh,
                            child: ListView(
                              key: PageStorageKey(_section),
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.all(16),
                              children: [
                                if (_section == 'dashboard')
                                  ..._overview(data)
                                else if (_section == 'profile')
                                  _profile(data)
                                else
                                  _CustomerRecords(
                                    key: ValueKey(_section),
                                    session: widget.session,
                                    section: _section,
                                    initial: data,
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _overview(Json data) {
    final customer = data['customer'] as Map?;
    return [
      Surface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('Welcome, {0}', [customer?['name'] ?? '']),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (data['company'] case final String company) Text(company),
          ],
        ),
      ),
      const SizedBox(height: 12),
      for (final row in _rows(data['sections']))
        ListTile(
          title: Text(trLabel(row['label'])),
          trailing: Text(row['count'].toString()),
          onTap: () => _select(row['key'].toString()),
        ),
    ];
  }

  Widget _profile(Json data) => Surface(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (key, label) in [
          ('name', 'Name'),
          ('email', 'Email'),
          ('phone', 'Phone'),
          ('job_title', 'Job title'),
          ('locale', 'Locale'),
        ])
          if (data[key]?.toString().isNotEmpty == true)
            ListTile(
              title: Text(trLabel(label)),
              subtitle: Text(data[key].toString()),
            ),
      ],
    ),
  );
}

class _CustomerRecords extends StatefulWidget {
  const _CustomerRecords({
    required this.session,
    required this.section,
    required this.initial,
    super.key,
  });

  final Session session;
  final String section;
  final Json initial;

  @override
  State<_CustomerRecords> createState() => _CustomerRecordsState();
}

class _CustomerRecordsState extends State<_CustomerRecords> {
  final _more = <Json>[];
  int? _nextPage;
  bool _loading = false;
  String? _error;

  @override
  void didUpdateWidget(covariant _CustomerRecords oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.initial, oldWidget.initial)) {
      _nextPage = null;
      _more.clear();
      _error = null;
      _loading = false;
    }
  }

  Future<void> _loadMore(int page) async {
    final initial = widget.initial;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data =
          await widget.session.call(
                'flutter/v1/customer/${widget.section}',
                query: {'page': page},
              )
              as Json;
      if (!mounted || !identical(initial, widget.initial)) return;
      setState(() {
        _more.addAll(_CustomerPortalScreenState._rows(data['data']));
        _nextPage = data['next_page'] as int?;
      });
    } catch (error) {
      if (mounted && identical(initial, widget.initial)) {
        setState(() => _error = errorText(error));
      }
    } finally {
      if (mounted && identical(initial, widget.initial)) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = [
      ..._CustomerPortalScreenState._rows(widget.initial['data']),
      ..._more,
    ];
    final page = _more.isEmpty
        ? widget.initial['next_page'] as int?
        : _nextPage;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (rows.isEmpty) StatePanel(tr('No records yet')),
        for (final row in rows)
          ListTile(
            title: Text(row['name'].toString()),
            subtitle: Text(
              [
                if (row['status'] != null) row['status'].toString(),
                if (DateTime.tryParse(row['date']?.toString() ?? '')
                    case final DateTime date)
                  AppDateTimeFormatter.formatDate(date),
              ].join(' · '),
            ),
            trailing: _amount(row),
          ),
        if (_error case final String error) Text(error),
        if (page != null)
          TextButton(
            onPressed: _loading ? null : () => _loadMore(page),
            child: Text(_loading ? tr('Loading…') : tr('Load more')),
          ),
      ],
    );
  }

  Widget? _amount(Json row) {
    final amount = num.tryParse(row['total']?.toString() ?? '');
    final currency = row['currency']?.toString();
    if (amount == null || currency == null) return null;
    return Text(NumberFormat.simpleCurrency(name: currency).format(amount));
  }
}
