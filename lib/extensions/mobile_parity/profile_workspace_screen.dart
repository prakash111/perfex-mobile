import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/session.dart';
import '../../shared/surfaces.dart';
import '../../shared/widgets.dart';
import 'mobile_parity_client.dart';
import 'more_and_search_screens.dart';

class ProfilePreferencesScreen extends StatefulWidget {
  const ProfilePreferencesScreen({required this.session, super.key});

  final Session session;

  @override
  State<ProfilePreferencesScreen> createState() =>
      _ProfilePreferencesScreenState();
}

class _ProfilePreferencesScreenState extends State<ProfilePreferencesScreen> {
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _sigCtrl = TextEditingController();
  Json? _profile;
  Json? _options;
  String _locale = 'en';
  String _timezone = 'UTC';
  String _dateFormat = 'Y-m-d';
  String _timeFormat = 'H:i';
  String? _startPage;
  String _themeMode = 'system';
  String _accentHex = '';
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _themeMode = switch (widget.session.brightness) {
      Brightness.dark => 'dark',
      Brightness.light => 'light',
      null => 'system',
    };
    _accentHex = widget.session.accentOverride ?? '';
    unawaited(_load());
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _sigCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await MobileParityClient(widget.session).getProfile();
      if (!mounted) return;
      final user = Map<String, dynamic>.from(res['user'] as Map);
      setState(() {
        _profile = user;
        _options = Map<String, dynamic>.from(res['options'] as Map);
        _nameCtrl.text = user['name']?.toString() ?? '';
        _emailCtrl.text = user['email']?.toString() ?? '';
        _sigCtrl.text = user['email_signature']?.toString() ?? '';
        _locale = user['locale']?.toString() ?? 'en';
        _timezone = user['timezone']?.toString() ?? 'UTC';
        _dateFormat = user['date_format']?.toString() ?? 'Y-m-d';
        _timeFormat = user['time_format']?.toString() ?? 'H:i';
        _startPage = user['start_page']?.toString();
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

  Future<void> _saveProfile() async {
    setState(() => _saving = true);
    try {
      widget.session.appearance(
        mode: switch (_themeMode) {
          'dark' => Brightness.dark,
          'light' => Brightness.light,
          _ => null,
        },
        clearMode: _themeMode == 'system',
        accent: _accentHex,
      );
      await MobileParityClient(widget.session).updateProfile({
        'name': _nameCtrl.text.trim(),
        'email': _emailCtrl.text.trim(),
        'locale': _locale,
        'timezone': _timezone,
        'date_format': _dateFormat,
        'time_format': _timeFormat,
        'start_page': _startPage ?? 'dashboard',
        'email_signature': _sigCtrl.text.trim(),
        'appearance': {'theme_mode': _themeMode, 'accent': _accentHex},
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Profile & preferences saved.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(errorText(e))));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickTimezone() async {
    final zones = [
      for (final tz in (_options?['timezones'] as List? ?? const []))
        tz.toString(),
    ];
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) {
        var q = '';
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final filtered = zones
                .where((z) => z.toLowerCase().contains(q.toLowerCase()))
                .toList();
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: TextField(
                    autofocus: true,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Search timezone...',
                    ),
                    onChanged: (v) => setSheetState(() => q = v),
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    itemCount: filtered.length,
                    itemBuilder: (_, i) => ListTile(
                      title: Text(filtered[i]),
                      trailing: filtered[i] == _timezone
                          ? const Icon(Icons.check)
                          : null,
                      onTap: () => Navigator.of(ctx).pop(filtered[i]),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
    if (selected != null && mounted) {
      setState(() => _timezone = selected);
    }
  }

  Future<void> _changePassword() async {
    final currentCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Change Password'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            TextField(
              controller: currentCtrl,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Current Password'),
            ),
            TextField(
              controller: newCtrl,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'New Password'),
            ),
            TextField(
              controller: confirmCtrl,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Confirm Password'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Update'),
          ),
        ],
      ),
    );
    if (ok == true) {
      try {
        await MobileParityClient(widget.session).updatePassword({
          'current_password': currentCtrl.text,
          'password': newCtrl.text,
          'password_confirmation': confirmCtrl.text,
        });
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('Password updated.')));
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(errorText(e))));
        }
      }
    }
    currentCtrl.dispose();
    newCtrl.dispose();
    confirmCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final locales = [
      for (final l in (_options?['locales'] as List? ?? const []))
        if (l is Map) Map<String, dynamic>.from(l),
    ];
    final dateFormats = [
      for (final d in (_options?['date_formats'] as List? ?? const []))
        d.toString(),
    ];
    final timeFormats = [
      for (final t in (_options?['time_formats'] as List? ?? const []))
        t.toString(),
    ];
    final startPages = [
      for (final s in (_options?['start_pages'] as List? ?? const []))
        if (s is Map) Map<String, dynamic>.from(s),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Profile & Preferences'),
        actions: [
          IconButton(
            tooltip: 'Switch Workspace / Server',
            icon: const Icon(Icons.workspaces_outline),
            onPressed: () =>
                WorkspaceSwitcherSheet.show(context, widget.session),
          ),
        ],
      ),
      body: _loading
          ? const SkeletonList()
          : _error != null
          ? StatePanel('Unable to load profile', message: _error, action: _load)
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Surface(
                  child: Row(
                    spacing: 12,
                    children: [
                      CircleAvatar(
                        radius: 28,
                        foregroundImage: _profile?['avatar_url'] != null
                            ? NetworkImage(_profile!['avatar_url'].toString())
                            : null,
                        child: Text(
                          (_nameCtrl.text.isEmpty ? 'U' : _nameCtrl.text[0])
                              .toUpperCase(),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _nameCtrl.text,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            Text(
                              _emailCtrl.text,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      if (_profile?['avatar_url'] != null)
                        TextButton(
                          onPressed: () async {
                            await MobileParityClient(
                              widget.session,
                            ).deleteProfilePhoto();
                            unawaited(_load());
                          },
                          child: const Text('Remove Photo'),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(labelText: 'Full Name'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _emailCtrl,
                  decoration: const InputDecoration(labelText: 'Email Address'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _sigCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Email Signature',
                  ),
                ),
                const SizedBox(height: 12),
                if (locales.isNotEmpty)
                  DropdownButtonFormField<String>(
                    initialValue: locales.any((l) => l['value'] == _locale)
                        ? _locale
                        : locales.first['value'].toString(),
                    decoration: const InputDecoration(labelText: 'Language'),
                    items: [
                      for (final l in locales)
                        DropdownMenuItem(
                          value: l['value'].toString(),
                          child: Text(l['label'].toString()),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _locale = v);
                    },
                  ),
                const SizedBox(height: 10),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ),
                  title: const Text('Timezone'),
                  subtitle: Text(_timezone),
                  trailing: const Icon(Icons.search),
                  onTap: _pickTimezone,
                ),
                const SizedBox(height: 10),
                Row(
                  spacing: 10,
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: dateFormats.contains(_dateFormat)
                            ? _dateFormat
                            : dateFormats.firstOrNull,
                        decoration: const InputDecoration(
                          labelText: 'Date Format',
                        ),
                        items: [
                          for (final d in dateFormats)
                            DropdownMenuItem(value: d, child: Text(d)),
                        ],
                        onChanged: (v) {
                          if (v != null) setState(() => _dateFormat = v);
                        },
                      ),
                    ),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: timeFormats.contains(_timeFormat)
                            ? _timeFormat
                            : timeFormats.firstOrNull,
                        decoration: const InputDecoration(
                          labelText: 'Time Format',
                        ),
                        items: [
                          for (final t in timeFormats)
                            DropdownMenuItem(value: t, child: Text(t)),
                        ],
                        onChanged: (v) {
                          if (v != null) setState(() => _timeFormat = v);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (startPages.isNotEmpty)
                  DropdownButtonFormField<String>(
                    initialValue: startPages.any((s) => s['id'] == _startPage)
                        ? _startPage
                        : null,
                    decoration: const InputDecoration(labelText: 'Start Page'),
                    items: [
                      for (final s in startPages)
                        DropdownMenuItem(
                          value: s['id'].toString(),
                          child: Text(s['label'].toString()),
                        ),
                    ],
                    onChanged: (v) => setState(() => _startPage = v),
                  ),
                const SizedBox(height: 16),
                Text(
                  'Appearance',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 6),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'system', label: Text('System')),
                    ButtonSegment(value: 'light', label: Text('Light')),
                    ButtonSegment(value: 'dark', label: Text('Dark')),
                  ],
                  selected: {_themeMode},
                  onSelectionChanged: (v) =>
                      setState(() => _themeMode = v.first),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final hex in const [
                      '',
                      '#8C7BFF',
                      '#22C3D6',
                      '#4F46E5',
                      '#E5484D',
                    ])
                      ChoiceChip(
                        label: Text(hex.isEmpty ? 'Workspace Default' : hex),
                        selected: _accentHex == hex,
                        onSelected: (_) => setState(() => _accentHex = hex),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                GradientButton(
                  'Save Preferences',
                  _saving ? null : _saveProfile,
                  busy: _saving,
                ),
                const SizedBox(height: 10),
                Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _changePassword,
                        icon: const Icon(Icons.password_outlined),
                        label: const Text('Change Password'),
                      ),
                    ),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => WorkspaceSwitcherSheet.show(
                          context,
                          widget.session,
                        ),
                        icon: const Icon(Icons.swap_horiz),
                        label: const Text('Switch Server'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(foregroundColor: zoomCoral),
                  onPressed: () => widget.session.logout(),
                  icon: const Icon(Icons.logout),
                  label: const Text('Sign Out'),
                ),
              ],
            ),
    );
  }
}
