import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../core/session.dart';
import '../shared/app_link_opener.dart';
import '../shared/record_inputs.dart';
import '../shared/surfaces.dart';
import '../shared/workspace_brand_mark.dart';

class RegistrationScreen extends StatefulWidget {
  const RegistrationScreen({
    required this.session,
    required this.signIn,
    super.key,
  });

  final Session session;
  final VoidCallback signIn;

  @override
  State<RegistrationScreen> createState() => _RegistrationScreenState();
}

class _RegistrationScreenState extends State<RegistrationScreen> {
  final values = <String, dynamic>{};
  final errors = <String, String>{};
  bool company = false, accepted = false, busy = false;
  String? failure;
  Json? confirmation;

  Session get session => widget.session;

  @override
  void initState() {
    super.initState();
    unawaited(session.refreshMobileConfig());
  }

  Future<void> submit() async {
    if (busy) return;
    setState(() {
      errors.clear();
      failure = null;
      busy = true;
    });
    try {
      final response = await session.registerContact(
        {
          ...values,
          'register_as_company': company,
          'accept_privacy_policy': accepted,
        }..removeWhere(
          (key, _) => !company && {'name', 'vat_number'}.contains(key),
        ),
      );
      if (mounted) setState(() => confirmation = response);
    } catch (error) {
      if (!mounted) return;
      final body = error is DioException ? error.response?.data : null;
      final violations = body is Map ? body['errors'] : null;
      setState(() {
        if (violations is Map) {
          for (final entry in violations.entries) {
            final key = entry.key.toString().replaceFirst(
              RegExp(r'^data\.'),
              '',
            );
            final value = entry.value;
            errors[key] = value is List ? value.join(' ') : value.toString();
          }
          failure = 'Check the highlighted fields.';
        } else {
          failure = errorText(error);
        }
      });
      if (error is DioException && error.response?.statusCode == 404) {
        unawaited(session.refreshMobileConfig());
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget field(
    String key,
    String label, {
    TextInputType? input,
    bool secret = false,
  }) => TextFormField(
    key: ValueKey(key),
    initialValue: values[key]?.toString(),
    onChanged: (value) => setState(() {
      values[key] = secret ? value : value.trim();
      errors.remove(key);
    }),
    keyboardType: input,
    obscureText: secret,
    enableSuggestions: !secret,
    autocorrect: !secret,
    enabled: !busy,
    decoration: InputDecoration(labelText: label, errorText: errors[key]),
  );

  Widget picker(String key, String label, String optionsKey) {
    final options = (session.registration[optionsKey] as List? ?? [])
        .whereType<Json>()
        .toList();
    final selected = values[key];
    final item = options
        .where((option) => optionValue(option) == selected)
        .firstOrNull;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(label),
      subtitle: Text(
        errors[key] ?? (item == null ? 'Select $label' : optionLabel(item)),
      ),
      trailing: const Icon(Icons.expand_more),
      onTap: busy
          ? null
          : () async {
              final chosen = await pickRecord(
                context,
                title: label,
                selected: selected,
                load: (query) async => options
                    .where((option) => matchesOption(option, query))
                    .toList(),
              );
              if (!mounted || chosen == null) return;
              setState(() {
                values[key] = optionValue(chosen);
                errors.remove(key);
              });
            },
    );
  }

  void openPolicy() {
    final value = session.registration['privacy_policy_url'];
    if (value is! String) return;
    final uri = Uri.tryParse(session.server)?.resolve(value);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return;
    }
    final sameWorkspace = uri.origin == Uri.tryParse(session.server)?.origin;
    unawaited(
      sameWorkspace
          ? AppLinkOpener.openUnauthenticatedCrmUrl(
              context,
              session,
              uri,
              title: 'Privacy policy',
            )
          : AppLinkOpener.openExternalUrl(
              context,
              uri,
              session: session,
              title: 'Privacy policy',
            ),
    );
  }

  Future<void> openPortal(Json result) async {
    final uri = Uri.tryParse(result['portal_login_url']?.toString() ?? '');
    if (uri != null) {
      await AppLinkOpener.openUnauthenticatedCrmUrl(
        context,
        session,
        uri,
        title: 'Customer portal',
      );
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, _) {
      final result = confirmation;
      return Scaffold(
        appBar: AppBar(title: const Text('Create an account')),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: ListView(
                padding: const EdgeInsets.all(18),
                children: [
                  Center(child: WorkspaceBrandMark(session, size: 72)),
                  const SizedBox(height: 16),
                  if (result != null) ...[
                    Text(switch (result['status']) {
                      'check_email' => 'Check your email',
                      'pending_approval' => 'Registration received',
                      _ => 'Continue to the customer portal',
                    }, style: Theme.of(context).textTheme.headlineSmall),
                    const SizedBox(height: 12),
                    Text(result['message']?.toString() ?? ''),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () => openPortal(result),
                      child: const Text('Open customer portal'),
                    ),
                  ] else if (!session.registrationEnabled) ...[
                    const Text(
                      'Account registration is unavailable for this workspace.',
                    ),
                    TextButton(
                      onPressed: session.refreshMobileConfig,
                      child: const Text('Check again'),
                    ),
                  ] else
                    Surface(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 12,
                        children: [
                          field('first_name', 'First name'),
                          field('last_name', 'Last name'),
                          field(
                            'email',
                            'Email',
                            input: TextInputType.emailAddress,
                          ),
                          field('phone', 'Phone', input: TextInputType.phone),
                          field('job_title', 'Job title'),
                          ExpansionTile(
                            title: const Text('Address'),
                            initiallyExpanded: [
                              'street',
                              'city',
                              'state',
                              'postal_code',
                            ].any(errors.containsKey),
                            key: ValueKey(
                              errors.keys.any(
                                {
                                  'street',
                                  'city',
                                  'state',
                                  'postal_code',
                                }.contains,
                              ),
                            ),
                            maintainState: true,
                            children: [
                              field('street', 'Street'),
                              field('city', 'City'),
                              field('state', 'State'),
                              field('postal_code', 'Postal code'),
                            ],
                          ),
                          picker('country', 'Country', 'countries'),
                          picker('locale', 'Locale', 'locales'),
                          field('password', 'Password', secret: true),
                          field(
                            'password_confirmation',
                            'Confirm password',
                            secret: true,
                          ),
                          if (session.registration['register_as_company'] ==
                              true)
                            SwitchListTile(
                              title: const Text('Register as a company'),
                              value: company,
                              onChanged: busy
                                  ? null
                                  : (value) => setState(() => company = value),
                            ),
                          if (company) ...[
                            field('name', 'Company name'),
                            field('vat_number', 'Company VAT number'),
                          ],
                          if (session.registration['require_privacy_policy'] ==
                              true) ...[
                            CheckboxListTile(
                              title: const Text('I accept the privacy policy.'),
                              subtitle: errors['accept_privacy_policy'] == null
                                  ? null
                                  : Text(errors['accept_privacy_policy']!),
                              value: accepted,
                              onChanged: busy
                                  ? null
                                  : (value) => setState(
                                      () => accepted = value ?? false,
                                    ),
                            ),
                            if (session.registration['privacy_policy_url'] !=
                                null)
                              TextButton(
                                onPressed: openPolicy,
                                child: const Text('Read privacy policy'),
                              ),
                          ],
                          if (failure case final String message)
                            Text(
                              message,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          GradientButton('Create account', submit, busy: busy),
                        ],
                      ),
                    ),
                  TextButton(
                    onPressed: busy ? null : widget.signIn,
                    child: const Text('Already have an account? Sign in'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
