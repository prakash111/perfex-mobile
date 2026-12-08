import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/navigation.dart';
import '../../app/theme.dart';
import '../../core/session.dart';
import '../../shared/app_scaffold.dart';
import '../../shared/formatters.dart';
import '../../shared/rich_text_field.dart';
import '../../shared/surfaces.dart';
import '../../shared/widgets.dart';
import 'mobile_parity_client.dart';
import 'more_and_search_screens.dart';

const _accentOptions = [
  ('', 'Workspace default', zoomViolet),
  ('#8C7BFF', 'Zoom Violet', Color(0xff8C7BFF)),
  ('#22C3D6', 'Ocean Teal', Color(0xff22C3D6)),
  ('#4F46E5', 'Royal Indigo', Color(0xff4F46E5)),
  ('#E5484D', 'Coral Red', Color(0xffE5484D)),
];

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
  Object? _emailSignature;
  Json? _profile;
  Json? _options;
  List<Json> _settingsPages = const [];
  String _locale = 'en';
  String _timezone = 'UTC';
  String _dateFormat = 'd MMM yyyy';
  String _timeFormat = 'H:i';
  String _startPage = 'dashboard';
  String _themeMode = 'system';
  String _accentHex = '';
  bool _loading = true;
  bool _saving = false;
  bool _dirty = false;
  String? _error;
  VoidCallback? _releaseBottomNav;

  @override
  void initState() {
    super.initState();
    _releaseBottomNav = bottomNavVisibility.acquire();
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
    _releaseBottomNav?.call();
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    super.dispose();
  }

  void _markDirty() {
    if (!_dirty) setState(() => _dirty = true);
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
      final appearance = user['appearance'];
      setState(() {
        _profile = user;
        _options = Map<String, dynamic>.from(res['options'] as Map);
        _settingsPages = [
          for (final p in (res['settings_pages'] as List? ?? const []))
            if (p is Map) Map<String, dynamic>.from(p),
        ];
        _nameCtrl.text = user['name']?.toString() ?? '';
        _emailCtrl.text = user['email']?.toString() ?? '';
        _emailSignature = user['email_signature'];
        _locale = user['locale']?.toString() ?? 'en';
        _timezone = user['timezone']?.toString() ?? 'UTC';
        _dateFormat = user['date_format']?.toString() ?? 'd MMM yyyy';
        _timeFormat = user['time_format']?.toString() ?? 'H:i';
        _startPage = user['start_page']?.toString().isNotEmpty == true
            ? user['start_page'].toString()
            : 'dashboard';
        if (appearance is Map) {
          if (appearance['theme_mode'] != null) {
            _themeMode = appearance['theme_mode'].toString();
          }
          if (appearance['accent'] != null) {
            _accentHex = appearance['accent'].toString();
          }
        }
        _dirty = false;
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

  String _signaturePayload() {
    if (_emailSignature == null) return '';
    if (_emailSignature is String) return (_emailSignature as String).trim();
    return RichTextDocument.toEditableText(_emailSignature).trim();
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
      widget.session.updateLocaleFormats(
        nextDateFormat: _dateFormat,
        nextTimeFormat: _timeFormat,
        nextStartPage: _startPage,
      );
      await MobileParityClient(widget.session).updateProfile({
        'name': _nameCtrl.text.trim(),
        'email': _emailCtrl.text.trim(),
        'locale': _locale,
        'timezone': _timezone,
        'date_format': _dateFormat,
        'time_format': _timeFormat,
        'start_page': _startPage,
        'email_signature': _signaturePayload(),
        'appearance': {'theme_mode': _themeMode, 'accent': _accentHex},
      });
      if (mounted) {
        setState(() => _dirty = false);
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
    final selected = await showAppSheet<String>(
      context: context,
      builder: (ctx) {
        var q = '';
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final filtered = zones
                .where((z) => z.toLowerCase().contains(q.toLowerCase()))
                .toList();
            return AppSheetFrame(
              title: 'Select Timezone',
              icon: Icons.public_outlined,
              footer: OutlinedButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Cancel'),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 10,
                children: [
                  SearchField(
                    autofocus: true,
                    hintText: 'Search timezone...',
                    debounce: Duration.zero,
                    onChanged: (v) => setSheetState(() => q = v),
                  ),
                  SizedBox(
                    height: 320,
                    child: ListView.builder(
                      itemCount: filtered.length,
                      itemBuilder: (_, i) => ListTile(
                        title: Text(filtered[i]),
                        trailing: filtered[i] == _timezone
                            ? Icon(
                                Icons.check_rounded,
                                color: Theme.of(ctx).colorScheme.primary,
                              )
                            : null,
                        onTap: () => Navigator.of(ctx).pop(filtered[i]),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
    if (selected != null && selected != _timezone && mounted) {
      setState(() {
        _timezone = selected;
        _dirty = true;
      });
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

    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return AppScaffold(
      title: 'Profile & Preferences',
      parentRoute: '/more',
      dirty: _dirty,
      actions: [
        IconButton(
          tooltip: 'Switch Workspace / Server',
          icon: const Icon(Icons.workspaces_outline),
          onPressed: () => WorkspaceSwitcherSheet.show(context, widget.session),
        ),
      ],
      body: _loading
          ? const SkeletonList()
          : _error != null
          ? StatePanel('Unable to load profile', message: _error, action: _load)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ListView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.all(16),
                    children: [
                      Surface(
                        child: Row(
                          spacing: 12,
                          children: [
                            CircleAvatar(
                              radius: 28,
                              foregroundImage: _profile?['avatar_url'] != null
                                  ? NetworkImage(
                                      _profile!['avatar_url'].toString(),
                                    )
                                  : null,
                              child: Text(
                                (_nameCtrl.text.isEmpty
                                        ? 'U'
                                        : _nameCtrl.text[0])
                                    .toUpperCase(),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _nameCtrl.text,
                                    style: theme.textTheme.titleMedium,
                                  ),
                                  Text(
                                    _emailCtrl.text,
                                    style: theme.textTheme.bodySmall,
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
                        decoration: const InputDecoration(
                          labelText: 'Full Name',
                        ),
                        onChanged: (_) => _markDirty(),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _emailCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Email Address',
                        ),
                        onChanged: (_) => _markDirty(),
                      ),
                      const SizedBox(height: 10),
                      RichTextField(
                        value: _emailSignature,
                        decoration: const InputDecoration(
                          labelText: 'Email Signature',
                        ),
                        onChanged: (doc) {
                          _emailSignature = doc;
                          _markDirty();
                        },
                      ),
                      const SizedBox(height: 12),
                      if (locales.isNotEmpty)
                        DropdownButtonFormField<String>(
                          initialValue:
                              locales.any(
                                (l) =>
                                    (l['value'] ?? l['id'])?.toString() ==
                                    _locale,
                              )
                              ? _locale
                              : (locales.first['value'] ?? locales.first['id'])
                                    ?.toString(),
                          decoration: const InputDecoration(
                            labelText: 'Language',
                          ),
                          items: [
                            for (final l in locales)
                              DropdownMenuItem(
                                value: (l['value'] ?? l['id']).toString(),
                                child: Text(
                                  (l['label'] ??
                                          l['name'] ??
                                          l['value'] ??
                                          l['id'])
                                      .toString(),
                                ),
                              ),
                          ],
                          onChanged: (v) {
                            if (v != null) {
                              setState(() {
                                _locale = v;
                                _dirty = true;
                              });
                            }
                          },
                        ),
                      const SizedBox(height: 10),
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(color: colors.outlineVariant),
                        ),
                        title: const Text('Timezone'),
                        subtitle: Text(_timezone),
                        trailing: const Icon(Icons.search),
                        onTap: _pickTimezone,
                      ),
                      const SizedBox(height: 10),
                      if (dateFormats.isNotEmpty)
                        DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: dateFormats.contains(_dateFormat)
                              ? _dateFormat
                              : dateFormats.first,
                          decoration: const InputDecoration(
                            labelText: 'Date Format',
                          ),
                          items: [
                            for (final d in dateFormats)
                              DropdownMenuItem(
                                value: d,
                                child: Text(
                                  AppDateTimeFormatter.dateOptionLabel(d),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (v) {
                            if (v != null) {
                              setState(() {
                                _dateFormat = v;
                                _dirty = true;
                              });
                            }
                          },
                        ),
                      const SizedBox(height: 10),
                      if (timeFormats.isNotEmpty)
                        DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: timeFormats.contains(_timeFormat)
                              ? _timeFormat
                              : timeFormats.first,
                          decoration: const InputDecoration(
                            labelText: 'Time Format',
                          ),
                          items: [
                            for (final t in timeFormats)
                              DropdownMenuItem(
                                value: t,
                                child: Text(
                                  AppDateTimeFormatter.timeOptionLabel(t),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (v) {
                            if (v != null) {
                              setState(() {
                                _timeFormat = v;
                                _dirty = true;
                              });
                            }
                          },
                        ),
                      const SizedBox(height: 10),
                      if (startPages.isNotEmpty)
                        DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue:
                              startPages.any((s) => s['id'] == _startPage)
                              ? _startPage
                              : startPages.first['id'].toString(),
                          decoration: const InputDecoration(
                            labelText: 'Start Page',
                          ),
                          items: [
                            for (final s in startPages)
                              DropdownMenuItem(
                                value: s['id'].toString(),
                                child: Text(s['label'].toString()),
                              ),
                          ],
                          onChanged: (v) {
                            if (v != null) {
                              setState(() {
                                _startPage = v;
                                _dirty = true;
                              });
                            }
                          },
                        ),
                      const SizedBox(height: 16),
                      Text('Appearance', style: theme.textTheme.titleSmall),
                      const SizedBox(height: 6),
                      SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(value: 'system', label: Text('System')),
                          ButtonSegment(value: 'light', label: Text('Light')),
                          ButtonSegment(value: 'dark', label: Text('Dark')),
                        ],
                        selected: {_themeMode},
                        onSelectionChanged: (v) => setState(() {
                          _themeMode = v.first;
                          _dirty = true;
                        }),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final (hex, name, swatch) in _accentOptions)
                            ChoiceChip(
                              avatar: CircleAvatar(
                                radius: 9,
                                backgroundColor: swatch,
                                child: _accentHex == hex
                                    ? const Icon(
                                        Icons.check,
                                        size: 12,
                                        color: Colors.white,
                                      )
                                    : null,
                              ),
                              label: Text(name),
                              selected: _accentHex == hex,
                              onSelected: (_) => setState(() {
                                _accentHex = hex;
                                _dirty = true;
                              }),
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Builder(
                        builder: (context) {
                          final pages = _settingsPages.isNotEmpty
                              ? _settingsPages
                              : MobileParityState.instance.settingsPages;
                          if (pages.isEmpty) return const SizedBox.shrink();
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: 8,
                            children: [
                              Text(
                                'Workspace Settings',
                                style: theme.textTheme.titleSmall,
                              ),
                              for (final p in pages)
                                Surface(
                                  padding: EdgeInsets.zero,
                                  child: ListTile(
                                    leading: Icon(
                                      p['key'] == 'billing'
                                          ? Icons.receipt_long_outlined
                                          : p['key'] == 'deals'
                                          ? Icons.work_outline
                                          : Icons.tune_outlined,
                                    ),
                                    title: Text(
                                      p['title']?.toString() ?? 'Settings',
                                    ),
                                    subtitle: p['description'] != null
                                        ? Text(p['description'].toString())
                                        : null,
                                    trailing: const Icon(Icons.chevron_right),
                                    onTap: () => context.push(
                                      '/ext/parity/settings/${Uri.encodeComponent(p['key'].toString())}',
                                    ),
                                  ),
                                ),
                              const SizedBox(height: 8),
                            ],
                          );
                        },
                      ),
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
                        style: OutlinedButton.styleFrom(
                          foregroundColor: zoomCoral,
                        ),
                        onPressed: () => widget.session.logout(),
                        icon: const Icon(Icons.logout_rounded),
                        label: const Text('Sign Out'),
                      ),
                      const SizedBox(height: 16),
                    ],
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      border: Border(
                        top: BorderSide(
                          color: colors.outline.withValues(alpha: .45),
                        ),
                      ),
                    ),
                    child: GradientButton(
                      'Save Preferences',
                      _saving ? null : _saveProfile,
                      busy: _saving,
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
