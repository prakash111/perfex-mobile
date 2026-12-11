import 'dart:async';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../app/navigation.dart';
import '../../app/theme.dart';
import '../../core/biometric_service.dart';
import '../../core/session.dart';
import '../../shared/app_scaffold.dart';
import '../../shared/formatters.dart';
import '../../shared/rich_text_field.dart';
import '../../shared/surfaces.dart';
import '../../shared/widgets.dart';
import 'mobile_parity_client.dart';
import 'more_and_search_screens.dart';
import '../../i18n/app_strings.dart';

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
  String _locale = 'en';
  String _timezone = 'UTC';
  String _dateFormat = 'd MMM yyyy';
  String _timeFormat = 'H:i';
  String _startPage = 'dashboard';
  String _themeMode = 'system';
  String _accentHex = '';
  bool _loading = true;
  bool _saving = false;
  bool _securityBusy = false;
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
    unawaited(widget.session.refreshBiometricState());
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
      unawaited(widget.session.refreshBiometricState());
      if (!mounted) return;
      final user = Map<String, dynamic>.from(res['user'] as Map);
      final appearance = user['appearance'];
      setState(() {
        _profile = user;
        _options = Map<String, dynamic>.from(res['options'] as Map);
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
    if (!_dirty || _saving) return;
    final language = _locale;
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
        'locale': language,
        'timezone': _timezone,
        'date_format': _dateFormat,
        'time_format': _timeFormat,
        'start_page': _startPage,
        'email_signature': _signaturePayload(),
        'appearance': {'theme_mode': _themeMode, 'accent': _accentHex},
      });
      final session = widget.session;
      if (language != session.languageCode) {
        session.applyLanguage(language);
        final parity = MobileParityState.instance;
        parity.clearRuntimeCaches();
        unawaited(
          Future.wait([
            session.refreshInventoryAvailability(),
            parity.sync(session, refresh: true),
            _refreshLocalizedProfile(language),
          ]),
        );
      }
      if (mounted) {
        setState(() => _dirty = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('Profile & preferences saved.'))),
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

  Future<void> _refreshLocalizedProfile(String language) async {
    try {
      final profile = await MobileParityClient(widget.session).getProfile();
      if (!mounted || widget.session.languageCode != language) return;
      setState(
        () => _options = Map<String, dynamic>.from(profile['options'] as Map),
      );
    } catch (_) {
      // Keep the available profile options during a transient network failure.
    }
  }

  Future<void> _changePhoto() async {
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1024,
        imageQuality: 85,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      await MobileParityClient(
        widget.session,
      ).uploadProfilePhoto(bytes, picked.name);
      if (mounted) unawaited(_load());
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(errorText(e))));
      }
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
              title: tr('Select Timezone'),
              icon: Icons.public_outlined,
              footer: OutlinedButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(tr('Cancel')),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 10,
                children: [
                  SearchField(
                    autofocus: true,
                    hintText: tr('Search timezone...'),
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

  Future<void> _toggleBiometric(bool next) async {
    if (_securityBusy) return;
    final caps = widget.session.biometricCapabilities;

    if (next) {
      if (!caps.hardwareSupported) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr('Biometric hardware is unavailable on this device.'),
            ),
          ),
        );
        return;
      }
      if (!caps.enrolledOnDevice) {
        final openSettings = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(tr('Biometrics not set up')),
            content: Text(
              tr(
                'Add a fingerprint or face unlock in your device security settings first.',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text(tr('Cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: Text(tr('Open device settings')),
              ),
            ],
          ),
        );
        if (openSettings == true) {
          await widget.session.biometricService.openDeviceSecuritySettings();
          if (mounted) await widget.session.refreshBiometricState();
        }
        return;
      }

      final pwdCtrl = TextEditingController();
      final confirmedPassword = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('Enable {0}', [caps.kind.featureLabel])),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              Text(
                tr(
                  'Confirm your current password to enable biometric sign-in on this device.',
                ),
              ),
              TextField(
                controller: pwdCtrl,
                obscureText: true,
                autofocus: true,
                decoration: InputDecoration(labelText: tr('Current Password')),
                onSubmitted: (v) => Navigator.of(ctx).pop(v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(tr('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(pwdCtrl.text),
              child: Text(tr('Continue')),
            ),
          ],
        ),
      );
      pwdCtrl.dispose();
      if (confirmedPassword == null || confirmedPassword.isEmpty || !mounted) {
        return;
      }

      setState(() => _securityBusy = true);
      try {
        await widget.session.enableBiometricWithPassword(
          confirmedPassword,
          accountEmail: _emailCtrl.text.trim(),
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(tr('{0} enabled.', [caps.kind.featureLabel])),
            ),
          );
        }
      } on BiometricNotEnrolledException {
        if (mounted) {
          await widget.session.biometricService.openDeviceSecuritySettings();
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(errorText(e))));
        }
      } finally {
        if (mounted) setState(() => _securityBusy = false);
      }
      return;
    }

    final confirmDisable = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Disable {0}?', [caps.kind.featureLabel])),
        content: Text(
          tr(
            'Biometric unlock will be removed from this device and you will use your password to sign in.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(tr('Disable')),
          ),
        ],
      ),
    );
    if (confirmDisable != true || !mounted) return;

    setState(() => _securityBusy = true);
    try {
      await widget.session.disableBiometricDevice();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr('{0} disabled.', [caps.kind.featureLabel])),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(errorText(e))));
      }
    } finally {
      if (mounted) setState(() => _securityBusy = false);
    }
  }

  Future<void> _revokeAllBiometrics() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Turn off on all devices?')),
        content: Text(
          tr(
            'All enrolled biometric devices for your account will stop working immediately.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(tr('Turn off everywhere')),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    setState(() => _securityBusy = true);
    try {
      await widget.session.revokeAllBiometricDevices();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr('Biometric unlock turned off on all devices.')),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(errorText(e))));
      }
    } finally {
      if (mounted) setState(() => _securityBusy = false);
    }
  }

  Future<void> _changePassword() async {
    final currentCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Change Password')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            TextField(
              controller: currentCtrl,
              obscureText: true,
              decoration: InputDecoration(labelText: tr('Current Password')),
            ),
            TextField(
              controller: newCtrl,
              obscureText: true,
              decoration: InputDecoration(labelText: tr('New Password')),
            ),
            TextField(
              controller: confirmCtrl,
              obscureText: true,
              decoration: InputDecoration(labelText: tr('Confirm Password')),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(tr('Update')),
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
        await widget.session.biometricService.clearLocalEnrolment(
          widget.session.vault,
          widget.session.server,
          _emailCtrl.text.trim(),
        );
        await widget.session.refreshBiometricState();
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(tr('Password updated.'))));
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

  Future<void> _confirmSignOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Sign out?')),
        content: Text(
          tr(
            'You can sign back in with your credentials or biometric unlock if enabled.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: zoomCoral),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(tr('Sign Out')),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await widget.session.logout();
    }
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
      title: tr('Profile & Preferences'),
      parentRoute: '/more',
      dirty: _dirty,
      body: _loading
          ? const SkeletonList()
          : _error != null
          ? StatePanel(
              tr('Unable to load profile'),
              message: _error,
              action: _load,
            )
          : ListenableBuilder(
              listenable: widget.session,
              builder: (context, _) {
                final caps = widget.session.biometricCapabilities;
                final biometricEnabled =
                    widget.session.biometric ||
                    widget.session.canUseBiometricSignIn;
                final lockTimeout = widget.session.appLockTimeout;

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: ListView(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.all(16),
                        children: [
                          const _SectionHeader('Profile'),
                          Surface(
                            child: Row(
                              spacing: 12,
                              children: [
                                CircleAvatar(
                                  radius: 28,
                                  foregroundImage:
                                      _profile?['avatar_url'] != null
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
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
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
                                Wrap(
                                  spacing: 4,
                                  children: [
                                    TextButton(
                                      onPressed: _changePhoto,
                                      child: Text(tr('Change')),
                                    ),
                                    if (_profile?['avatar_url'] != null)
                                      TextButton(
                                        onPressed: () async {
                                          await MobileParityClient(
                                            widget.session,
                                          ).deleteProfilePhoto();
                                          if (mounted) unawaited(_load());
                                        },
                                        child: Text(tr('Remove')),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _nameCtrl,
                            decoration: InputDecoration(
                              labelText: tr('Full Name'),
                            ),
                            onChanged: (_) => _markDirty(),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _emailCtrl,
                            decoration: InputDecoration(
                              labelText: tr('Email Address'),
                            ),
                            onChanged: (_) => _markDirty(),
                          ),
                          const SizedBox(height: 10),
                          RichTextField(
                            value: _emailSignature,
                            decoration: InputDecoration(
                              labelText: tr('Email Signature'),
                            ),
                            onChanged: (doc) {
                              _emailSignature = doc;
                              _markDirty();
                            },
                          ),
                          const SizedBox(height: 20),
                          const _SectionHeader('Preferences'),
                          if (locales.isNotEmpty) ...[
                            DropdownButtonFormField<String>(
                              initialValue:
                                  locales.any(
                                    (l) =>
                                        (l['value'] ?? l['id'])?.toString() ==
                                        _locale,
                                  )
                                  ? _locale
                                  : (locales.first['value'] ??
                                            locales.first['id'])
                                        ?.toString(),
                              decoration: InputDecoration(
                                labelText: tr('Language'),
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
                          ],
                          ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                              side: BorderSide(color: colors.outlineVariant),
                            ),
                            title: Text(tr('Timezone')),
                            subtitle: Text(_timezone),
                            trailing: const Icon(Icons.search),
                            onTap: _pickTimezone,
                          ),
                          const SizedBox(height: 10),
                          if (dateFormats.isNotEmpty) ...[
                            DropdownButtonFormField<String>(
                              isExpanded: true,
                              initialValue: dateFormats.contains(_dateFormat)
                                  ? _dateFormat
                                  : dateFormats.first,
                              decoration: InputDecoration(
                                labelText: tr('Date Format'),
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
                          ],
                          if (timeFormats.isNotEmpty) ...[
                            DropdownButtonFormField<String>(
                              isExpanded: true,
                              initialValue: timeFormats.contains(_timeFormat)
                                  ? _timeFormat
                                  : timeFormats.first,
                              decoration: InputDecoration(
                                labelText: tr('Time Format'),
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
                          ],
                          if (startPages.isNotEmpty)
                            DropdownButtonFormField<String>(
                              isExpanded: true,
                              initialValue:
                                  startPages.any((s) => s['id'] == _startPage)
                                  ? _startPage
                                  : startPages.first['id'].toString(),
                              decoration: InputDecoration(
                                labelText: tr('Start Page'),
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
                          const SizedBox(height: 20),
                          const _SectionHeader('Appearance'),
                          SegmentedButton<String>(
                            segments: [
                              ButtonSegment(
                                value: 'system',
                                label: Text(tr('System')),
                              ),
                              ButtonSegment(
                                value: 'light',
                                label: Text(tr('Light')),
                              ),
                              ButtonSegment(
                                value: 'dark',
                                label: Text(tr('Dark')),
                              ),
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
                          const SizedBox(height: 20),
                          const _SectionHeader('Security'),
                          Surface(
                            padding: EdgeInsets.zero,
                            child: Column(
                              children: [
                                SwitchListTile.adaptive(
                                  secondary: Icon(caps.kind.icon),
                                  title: Text(caps.kind.featureLabel),
                                  subtitle: Text(
                                    !caps.hardwareSupported
                                        ? tr('Not supported on this device')
                                        : !caps.enrolledOnDevice
                                        ? tr(
                                            'Not enrolled on this device — tap to open settings',
                                          )
                                        : biometricEnabled
                                        ? tr(
                                            'Enabled for quick sign-in on this server',
                                          )
                                        : tr(
                                            'Sign in with biometrics instead of typing your password',
                                          ),
                                  ),
                                  value: biometricEnabled,
                                  onChanged: _securityBusy
                                      ? null
                                      : _toggleBiometric,
                                ),
                                const Divider(height: 1),
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    10,
                                    16,
                                    12,
                                  ),
                                  child:
                                      DropdownButtonFormField<AppLockTimeout>(
                                        initialValue: lockTimeout,
                                        isExpanded: true,
                                        decoration: InputDecoration(
                                          labelText: tr('Require unlock'),
                                        ),
                                        items: [
                                          for (final option
                                              in AppLockTimeout.values)
                                            DropdownMenuItem(
                                              value: option,
                                              child: Text(option.label),
                                            ),
                                        ],
                                        onChanged: _securityBusy
                                            ? null
                                            : (val) {
                                                if (val != null) {
                                                  unawaited(
                                                    widget.session
                                                        .setAppLockTimeout(val),
                                                  );
                                                }
                                              },
                                      ),
                                ),
                                const Divider(height: 1),
                                ListTile(
                                  leading: const Icon(Icons.password_outlined),
                                  title: Text(tr('Change Password')),
                                  trailing: const Icon(Icons.chevron_right),
                                  onTap: _securityBusy ? null : _changePassword,
                                ),
                                if (biometricEnabled) ...[
                                  const Divider(height: 1),
                                  ListTile(
                                    leading: const Icon(
                                      Icons.phonelink_erase_outlined,
                                      color: zoomCoral,
                                    ),
                                    title: Text(
                                      tr('Turn off on all devices'),
                                      style: const TextStyle(color: zoomCoral),
                                    ),
                                    onTap: _securityBusy
                                        ? null
                                        : _revokeAllBiometrics,
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 20),
                          const _SectionHeader('Account'),
                          Surface(
                            padding: EdgeInsets.zero,
                            child: Column(
                              children: [
                                ListTile(
                                  leading: const Icon(Icons.swap_horiz),
                                  title: Text(tr('Switch Server')),
                                  trailing: const Icon(Icons.chevron_right),
                                  onTap: () => WorkspaceSwitcherSheet.show(
                                    context,
                                    widget.session,
                                  ),
                                ),
                                const Divider(height: 1),
                                ListTile(
                                  leading: const Icon(
                                    Icons.logout_rounded,
                                    color: zoomCoral,
                                  ),
                                  title: Text(
                                    tr('Sign Out'),
                                    style: const TextStyle(color: zoomCoral),
                                  ),
                                  onTap: _confirmSignOut,
                                ),
                              ],
                            ),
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
                          tr('Save Preferences'),
                          _dirty && !_saving ? _saveProfile : null,
                          busy: _saving,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      title,
      style: Theme.of(
        context,
      ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
    ),
  );
}
