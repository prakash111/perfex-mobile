import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../core/session.dart';
import '../shared/app_link_opener.dart';
import '../shared/form_wizard.dart';
import '../shared/record_inputs.dart';
import '../shared/surfaces.dart';
import '../shared/workspace_brand_mark.dart';
import '../i18n/app_strings.dart';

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
  static const _steps = [
    'Personal Info',
    'Location & Company',
    'Security & Terms',
  ];
  static const _addressFields = ['street', 'city', 'state', 'postal_code'];
  static const _stepFields = [
    ['first_name', 'last_name', 'email', 'phone', 'job_title'],
    [
      ..._addressFields,
      'country',
      'locale',
      'register_as_company',
      'name',
      'vat_number',
    ],
    ['password', 'password_confirmation', 'accept_privacy_policy'],
  ];
  static final _emailPattern = RegExp(r'^[^\s@]+@[^\s@]+$');

  int step = 0;
  bool addressExpanded = false;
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

  bool get companyAllowed =>
      session.registration['register_as_company'] == true;
  bool get privacyRequired =>
      session.registration['require_privacy_policy'] == true;

  String valueOf(String key) => values[key]?.toString() ?? '';

  void goToStep(int index) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      step = index;
      failure = null;
    });
  }

  bool validateStep(int index) {
    setState(() {
      switch (index) {
        case 0:
          if (valueOf('first_name').isEmpty) {
            errors['first_name'] = tr('Enter your first name.');
          }
          final email = valueOf('email');
          if (email.isEmpty ||
              email.length > 255 ||
              !_emailPattern.hasMatch(email)) {
            errors['email'] = tr('Enter a valid email address.');
          }
        case 1:
          if (!companyAllowed) errors.remove('register_as_company');
          if (!company || !companyAllowed) {
            errors.remove('name');
            errors.remove('vat_number');
          } else if (valueOf('name').isEmpty) {
            errors['name'] = tr('Enter your company name.');
          }
        case 2:
          if (valueOf('password').length < 8) {
            errors['password'] = tr('Use at least 8 characters.');
          }
          if (valueOf('password_confirmation').isEmpty ||
              valueOf('password_confirmation') != valueOf('password')) {
            errors['password_confirmation'] = tr('Enter the same password.');
          }
          if (!privacyRequired) {
            errors.remove('accept_privacy_policy');
          } else if (!accepted) {
            errors['accept_privacy_policy'] = tr(
              'Accept the privacy policy to continue.',
            );
          }
      }
    });
    return !_stepFields[index].any(errors.containsKey);
  }

  void nextStep() {
    if (!busy && validateStep(step)) goToStep(step + 1);
  }

  Future<void> submit() async {
    if (busy) return;
    for (var i = 0; i < _steps.length; i++) {
      if (!validateStep(i)) {
        if (step != i) goToStep(i);
        return;
      }
    }
    FocusManager.instance.primaryFocus?.unfocus();
    final registerAsCompany = company && companyAllowed;
    setState(() {
      errors.clear();
      failure = null;
      busy = true;
    });
    try {
      final response = await session.registerContact(
        {
          ...values,
          'register_as_company': registerAsCompany,
          'accept_privacy_policy': accepted,
        }..removeWhere(
          (key, _) =>
              !registerAsCompany && {'name', 'vat_number'}.contains(key),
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
            var key = entry.key.toString().replaceFirst(RegExp(r'^data\.'), '');
            if (key == 'address') key = 'street';
            final value = entry.value;
            errors[key] = value is List ? value.join(' ') : value.toString();
          }
          final firstInvalidStep = _stepFields.indexWhere(
            (fields) => fields.any(errors.containsKey),
          );
          if (firstInvalidStep != -1) step = firstInvalidStep;
          if (_addressFields.any(errors.containsKey)) addressExpanded = true;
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
      if (key == 'password' &&
          valueOf('password_confirmation') == values[key]) {
        errors.remove('password_confirmation');
      }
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
        errors[key] ??
            (item == null ? tr('Select {0}', [label]) : optionLabel(item)),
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
              title: tr('Privacy policy'),
            )
          : AppLinkOpener.openExternalUrl(
              context,
              uri,
              session: session,
              title: tr('Privacy policy'),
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
        title: tr('Customer portal'),
      );
    }
  }

  List<Widget> fieldsForStep() {
    switch (step) {
      case 0:
        return [
          field('first_name', tr('First name')),
          field('last_name', tr('Last name')),
          field('email', tr('Email'), input: TextInputType.emailAddress),
          field('phone', tr('Phone'), input: TextInputType.phone),
          field('job_title', tr('Job title')),
        ];
      case 1:
        return [
          ExpansionTile(
            title: Text(tr('Address')),
            initiallyExpanded: addressExpanded,
            onExpansionChanged: (expanded) => addressExpanded = expanded,
            maintainState: true,
            childrenPadding: const EdgeInsets.only(top: 14, bottom: 8),
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 16,
                children: [
                  field('street', tr('Street')),
                  field('city', tr('City')),
                  field('state', tr('State')),
                  field('postal_code', tr('Postal code')),
                ],
              ),
            ],
          ),
          picker('country', tr('Country'), 'countries'),
          picker('locale', tr('Locale'), 'locales'),
          if (companyAllowed)
            SwitchListTile(
              title: Text(tr('Register as a company')),
              subtitle: errors['register_as_company'] == null
                  ? null
                  : Text(errors['register_as_company']!),
              value: company,
              onChanged: busy
                  ? null
                  : (value) => setState(() {
                      company = value;
                      errors.remove('register_as_company');
                      if (!company) {
                        errors.remove('name');
                        errors.remove('vat_number');
                      }
                    }),
            ),
          if (companyAllowed && company) ...[
            field('name', tr('Company name')),
            field('vat_number', tr('Company VAT number')),
          ],
        ];
      default:
        return [
          field('password', tr('Password'), secret: true),
          field('password_confirmation', tr('Confirm password'), secret: true),
          if (privacyRequired) ...[
            CheckboxListTile(
              title: Text(tr('I accept the privacy policy.')),
              subtitle: errors['accept_privacy_policy'] == null
                  ? null
                  : Text(errors['accept_privacy_policy']!),
              value: accepted,
              onChanged: busy
                  ? null
                  : (value) => setState(() {
                      accepted = value ?? false;
                      errors.remove('accept_privacy_policy');
                    }),
            ),
            if (session.registration['privacy_policy_url'] != null)
              TextButton(
                onPressed: openPolicy,
                child: Text(tr('Read privacy policy')),
              ),
          ],
        ];
    }
  }

  Widget buildWizard(BuildContext context) {
    final last = step == _steps.length - 1;
    final back = step == 0 ? null : () => goToStep(step - 1);
    return FormWizard(
      steps: _steps,
      index: step,
      onBack: busy ? null : back,
      onNext: busy || last ? null : nextStep,
      actions: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
          child: Surface(
            child: Row(
              spacing: 8,
              children: [
                OutlinedButton(
                  onPressed: busy ? null : back ?? widget.signIn,
                  child: Text(step == 0 ? tr('Cancel') : tr('Back')),
                ),
                Expanded(
                  child: GradientButton(
                    last ? tr('Create account') : tr('Next'),
                    last ? submit : nextStep,
                    busy: busy,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      child: ListView(
        key: ValueKey(step),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.all(16),
        children: [
          if (step == 0) ...[
            Center(child: WorkspaceBrandMark(session, size: 72)),
            const SizedBox(height: 16),
          ],
          Surface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                ...fieldsForStep(),
                if (failure case final String message)
                  Text(
                    message,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
          if (step == 0) signInLink(),
        ],
      ),
    );
  }

  Widget signInLink() => TextButton(
    onPressed: busy ? null : widget.signIn,
    child: Text(tr('Already have an account? Sign in')),
  );

  Widget buildStatus(BuildContext context, Json? result) => ListView(
    padding: const EdgeInsets.all(18),
    children: [
      Center(child: WorkspaceBrandMark(session, size: 72)),
      const SizedBox(height: 16),
      if (result != null) ...[
        Text(switch (result['status']) {
          'check_email' => tr('Check your email'),
          'pending_approval' => tr('Registration received'),
          _ => tr('Continue to the customer portal'),
        }, style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 12),
        Text(result['message']?.toString() ?? ''),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () => openPortal(result),
          child: Text(tr('Open customer portal')),
        ),
      ] else ...[
        Text(tr('Account registration is unavailable for this workspace.')),
        TextButton(
          onPressed: session.refreshMobileConfig,
          child: Text(tr('Check again')),
        ),
      ],
      signInLink(),
    ],
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, _) {
      final result = confirmation;
      return Scaffold(
        appBar: AppBar(title: Text(tr('Create an account'))),
        body: SafeArea(
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: result == null && session.registrationEnabled
                  ? buildWizard(context)
                  : SafeArea(top: false, child: buildStatus(context, result)),
            ),
          ),
        ),
      );
    },
  );
}
