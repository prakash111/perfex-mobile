import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/navigation.dart';
import '../../app/theme.dart';
import '../../core/session.dart';
import '../../shared/app_scaffold.dart';
import '../../shared/surfaces.dart';
import '../../shared/widgets.dart';
import 'mobile_parity_client.dart';
import '../../i18n/app_strings.dart';

class UsersListScreen extends StatefulWidget {
  const UsersListScreen({
    required this.session,
    this.initialUserId,
    this.openCreateOnLaunch = false,
    super.key,
  });

  final Session session;
  final int? initialUserId;
  final bool openCreateOnLaunch;

  @override
  State<UsersListScreen> createState() => _UsersListScreenState();
}

class _UsersListScreenState extends State<UsersListScreen> {
  List<Json> _users = const [];
  Json? _options;
  bool _loading = true;
  String? _error;
  String _search = '';
  String _status = '';

  @override
  void initState() {
    super.initState();
    unawaited(_init());
  }

  Future<void> _init() async {
    await _load();
    if (!mounted) return;
    if (widget.initialUserId != null) {
      await _openDetail(widget.initialUserId!);
    } else if (widget.openCreateOnLaunch) {
      await _openWizard(null);
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final client = MobileParityClient(widget.session);
      final res = await Future.wait([
        client.listUsers(search: _search, status: _status),
        _options == null ? client.userOptions() : Future.value(_options!),
      ]);
      if (!mounted) return;
      setState(() {
        _users = [
          for (final u in (res[0]['data'] as List? ?? const []))
            if (u is Map) Map<String, dynamic>.from(u),
        ];
        _options = res[1];
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = errorText(e);
        });
      }
    }
  }

  Future<void> _openDetail(int id) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => UserDetailScreen(
          session: widget.session,
          userId: id,
          options: _options,
          allUsers: _users,
        ),
      ),
    );
    if (changed == true && mounted) unawaited(_load());
  }

  Future<void> _openWizard(Json? existing) async {
    final nav =
        rootNavigatorKey.currentState ??
        Navigator.of(context, rootNavigator: true);
    final saved = await nav.push<bool>(
      MaterialPageRoute<bool>(
        settings: RouteSettings(
          name: '/wizard/users/${existing == null ? 'new' : 'edit'}',
        ),
        builder: (_) => UserFormWizard(
          session: widget.session,
          options: _options ?? const {},
          existing: existing,
        ),
      ),
    );
    if (saved == true && mounted) unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: tr('Users & Staff'),
      parentRoute: '/more',
      hasInlineSearch: true,
      actions: [
        IconButton(
          tooltip: tr('Add / Invite User'),
          icon: const Icon(Icons.person_add_outlined),
          onPressed: () => _openWizard(null),
        ),
      ],
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: SearchField(
              key: const ValueKey('users-search'),
              hintText: tr('Search staff by name or email...'),
              dense: true,
              onChanged: (v) {
                if (_search == v) return;
                _search = v;
                unawaited(_load());
              },
              onSubmitted: (v) {
                _search = v;
                unawaited(_load());
              },
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              spacing: 6,
              children: [
                for (final (key, label) in const [
                  ('', 'All'),
                  ('active', 'Active'),
                  ('inactive', 'Inactive'),
                ])
                  ChoiceChip(
                    label: Text(label),
                    selected: _status == key,
                    onSelected: (_) {
                      setState(() => _status = key);
                      unawaited(_load());
                    },
                  ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const SkeletonList()
                : _error != null
                ? StatePanel(
                    tr('Access restricted or failed'),
                    message: _error,
                    action: _load,
                  )
                : _users.isEmpty
                ? StatePanel(
                    tr('No users matched'),
                    action: () => _openWizard(null),
                    label: tr('Invite User'),
                  )
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: _users.length,
                      itemBuilder: (ctx, i) {
                        final u = _users[i];
                        final active = u['is_active'] != false;
                        final roles = (u['roles'] as List? ?? const [])
                            .map((r) => r.toString())
                            .join(', ');
                        final roleLabel = u['super_admin'] == true
                            ? 'Super Admin'
                            : (roles.isEmpty ? 'Staff' : roles);
                        return RecordTile(
                          title: u['name']?.toString() ?? '',
                          subtitle: '${u['email'] ?? ''} · $roleLabel',
                          trailing: Pill(
                            active ? tr('Active') : tr('Inactive'),
                            color: active ? zoomTeal : zoomCoral,
                          ),
                          onTap: () => _openDetail(u['id'] as int),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class UserDetailScreen extends StatefulWidget {
  const UserDetailScreen({
    required this.session,
    required this.userId,
    required this.allUsers,
    this.options,
    super.key,
  });

  final Session session;
  final int userId;
  final List<Json> allUsers;
  final Json? options;

  @override
  State<UserDetailScreen> createState() => _UserDetailScreenState();
}

class _UserDetailScreenState extends State<UserDetailScreen> {
  Json? _user;
  bool _loading = true;
  bool _changed = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await MobileParityClient(
        widget.session,
      ).getUser(widget.userId);
      if (mounted) {
        setState(() {
          _user = res;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = errorText(e);
        });
      }
    }
  }

  Future<void> _toggleStatus() async {
    final active = _user?['is_active'] != false;
    try {
      final updated = await MobileParityClient(
        widget.session,
      ).setUserStatus(widget.userId, !active);
      _changed = true;
      if (mounted) setState(() => _user = updated);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(errorText(e))));
      }
    }
  }

  Future<void> _sendPasswordReset() async {
    try {
      final res = await MobileParityClient(
        widget.session,
      ).resetUserPassword(widget.userId);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('Reset link sent to {0}', [res['email']]))),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(errorText(e))));
      }
    }
  }

  Future<void> _deleteUser() async {
    final candidates = widget.allUsers
        .where((u) => u['id'] != widget.userId)
        .toList();
    if (candidates.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('Another user is required to transfer records.')),
        ),
      );
      return;
    }
    int? transferTo = candidates.first['id'] as int?;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(tr('Delete User & Transfer Records')),
          content: DropdownButtonFormField<int>(
            initialValue: transferTo,
            decoration: InputDecoration(labelText: tr('Transfer ownership to')),
            items: [
              for (final u in candidates)
                DropdownMenuItem(
                  value: u['id'] as int,
                  child: Text(u['name'].toString()),
                ),
            ],
            onChanged: (v) => setDialogState(() => transferTo = v),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(tr('Cancel')),
            ),
            FilledButton(
              onPressed: transferTo == null
                  ? null
                  : () => Navigator.of(ctx).pop(true),
              child: Text(tr('Delete User')),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || transferTo == null) return;
    try {
      await MobileParityClient(
        widget.session,
      ).deleteUser(widget.userId, transferTo!);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(errorText(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final u = _user;
    final active = u?['is_active'] != false;
    return AppScaffold(
      title: u?['name']?.toString() ?? tr('User'),
      parentRoute: '/more/ext/parity/users',
      onBackPressed: () {
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop(_changed);
        }
      },
      actions: [
        if (u != null)
          IconButton(
            tooltip: tr('Edit'),
            icon: const Icon(Icons.edit_outlined),
            onPressed: () async {
              final saved = await Navigator.of(context).push<bool>(
                MaterialPageRoute<bool>(
                  builder: (_) => UserFormWizard(
                    session: widget.session,
                    options: widget.options ?? const {},
                    existing: u,
                  ),
                ),
              );
              if (saved == true) {
                _changed = true;
                unawaited(_load());
              }
            },
          ),
      ],
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? StatePanel(
              tr('Unable to load user'),
              message: _error,
              action: _load,
            )
          : u == null
          ? StatePanel(tr('User not found'))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Surface(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 8,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              u['name']?.toString() ?? '',
                              style: Theme.of(context).textTheme.titleLarge
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                          ),
                          Pill(
                            active ? tr('Active') : tr('Inactive'),
                            color: active ? zoomTeal : zoomCoral,
                          ),
                        ],
                      ),
                      Text(u['email']?.toString() ?? ''),
                      Text(
                        tr('Locale: {0} · Timezone: {1}', [
                          u['locale'] ?? 'en',
                          u['timezone'] ?? 'Default',
                        ]),
                      ),
                      Text(
                        tr('API Access: {0}', [
                          u['access_api'] == true
                              ? tr('Enabled')
                              : tr('Disabled'),
                        ]),
                      ),
                      if ((u['roles'] as List? ?? const []).isNotEmpty)
                        Wrap(
                          spacing: 6,
                          children: [
                            for (final r in (u['roles'] as List))
                              Pill(r.toString(), color: zoomViolet),
                          ],
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _toggleStatus,
                      icon: Icon(
                        active
                            ? Icons.block_outlined
                            : Icons.check_circle_outline,
                      ),
                      label: Text(active ? tr('Deactivate') : tr('Activate')),
                    ),
                    OutlinedButton.icon(
                      onPressed: _sendPasswordReset,
                      icon: const Icon(Icons.lock_reset_outlined),
                      label: Text(tr('Reset Password')),
                    ),
                    OutlinedButton.icon(
                      onPressed: _deleteUser,
                      icon: const Icon(Icons.delete_outline, color: zoomCoral),
                      label: Text(tr('Delete')),
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}

class UserFormWizard extends StatefulWidget {
  const UserFormWizard({
    required this.session,
    required this.options,
    this.existing,
    super.key,
  });

  final Session session;
  final Json options;
  final Json? existing;

  @override
  State<UserFormWizard> createState() => _UserFormWizardState();
}

class _UserFormWizardState extends State<UserFormWizard> {
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _inviteMode = false;
  bool _superAdmin = false;
  bool _accessApi = true;
  final Set<String> _selectedRoles = {};
  final Set<int> _selectedTeams = {};
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final ex = widget.existing;
    if (ex != null) {
      _nameCtrl.text = ex['name']?.toString() ?? '';
      _emailCtrl.text = ex['email']?.toString() ?? '';
      _superAdmin = ex['super_admin'] == true;
      _accessApi = ex['access_api'] != false;
      for (final r in (ex['roles'] as List? ?? const [])) {
        _selectedRoles.add(r.toString());
      }
      for (final t in (ex['teams'] as List? ?? const [])) {
        if (t is Map && t['id'] is int) _selectedTeams.add(t['id'] as int);
      }
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final client = MobileParityClient(widget.session);
      if (_inviteMode && widget.existing == null) {
        final emails = _emailCtrl.text
            .split(RegExp(r'[,\s]+'))
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
        await client.createUser({
          'mode': 'invite',
          'emails': emails,
          'roles': _selectedRoles.toList(),
          'teams': _selectedTeams.toList(),
          'super_admin': _superAdmin,
          'access_api': _accessApi,
        });
      } else {
        final payload = <String, dynamic>{
          'mode': 'create',
          'name': _nameCtrl.text.trim(),
          'email': _emailCtrl.text.trim(),
          if (_passCtrl.text.isNotEmpty) 'password': _passCtrl.text,
          'roles': _selectedRoles.toList(),
          'teams': _selectedTeams.toList(),
          'super_admin': _superAdmin,
          'access_api': _accessApi,
        };
        if (widget.existing != null) {
          await client.updateUser(widget.existing!['id'] as int, payload);
        } else {
          await client.createUser(payload);
        }
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final roles = [
      for (final r in (widget.options['roles'] as List? ?? const []))
        if (r is Map) Map<String, dynamic>.from(r),
    ];
    final teams = [
      for (final t in (widget.options['teams'] as List? ?? const []))
        if (t is Map) Map<String, dynamic>.from(t),
    ];

    return AppScaffold(
      title: widget.existing == null ? tr('Add Staff Member') : tr('Edit User'),
      dirty:
          _nameCtrl.text.trim().isNotEmpty || _emailCtrl.text.trim().isNotEmpty,
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (widget.existing == null)
            SegmentedButton<bool>(
              segments: [
                ButtonSegment(value: false, label: Text(tr('Create User'))),
                ButtonSegment(value: true, label: Text(tr('Email Invite'))),
              ],
              selected: {_inviteMode},
              onSelectionChanged: (v) => setState(() => _inviteMode = v.first),
            ),
          const SizedBox(height: 12),
          if (!_inviteMode) ...[
            TextField(
              controller: _nameCtrl,
              decoration: InputDecoration(labelText: tr('Full Name *')),
            ),
            const SizedBox(height: 10),
          ],
          TextField(
            controller: _emailCtrl,
            keyboardType: TextInputType.emailAddress,
            decoration: InputDecoration(
              labelText: _inviteMode
                  ? tr('Emails (comma-separated) *')
                  : tr('Email *'),
            ),
          ),
          if (!_inviteMode) ...[
            const SizedBox(height: 10),
            TextField(
              controller: _passCtrl,
              obscureText: true,
              decoration: InputDecoration(
                labelText: widget.existing == null
                    ? tr('Password *')
                    : tr('New Password (optional)'),
              ),
            ),
          ],
          const SizedBox(height: 14),
          if (roles.isNotEmpty) ...[
            Text(tr('Roles'), style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              children: [
                for (final r in roles)
                  FilterChip(
                    label: Text(r['name'].toString()),
                    selected: _selectedRoles.contains(r['name'].toString()),
                    onSelected: (sel) => setState(() {
                      if (sel) {
                        _selectedRoles.add(r['name'].toString());
                      } else {
                        _selectedRoles.remove(r['name'].toString());
                      }
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          if (teams.isNotEmpty) ...[
            Text(tr('Teams'), style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              children: [
                for (final t in teams)
                  FilterChip(
                    label: Text(t['name'].toString()),
                    selected: _selectedTeams.contains(t['id'] as int),
                    onSelected: (sel) => setState(() {
                      if (sel) {
                        _selectedTeams.add(t['id'] as int);
                      } else {
                        _selectedTeams.remove(t['id'] as int);
                      }
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          if (widget.options['can_grant_super_admin'] == true)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr('Super Administrator')),
              value: _superAdmin,
              onChanged: (v) => setState(() => _superAdmin = v),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('Allow Mobile & API Access')),
            value: _accessApi,
            onChanged: (v) => setState(() => _accessApi = v),
          ),
          const SizedBox(height: 16),
          GradientButton(
            _inviteMode ? tr('Send Invitation') : tr('Save User'),
            _saving ? null : _save,
            busy: _saving,
          ),
        ],
      ),
    );
  }
}
