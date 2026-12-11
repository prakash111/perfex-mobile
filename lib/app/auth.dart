import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/session.dart';
import '../shared/app_link_opener.dart';
import '../shared/surfaces.dart';
import '../shared/motion.dart';
import '../shared/orbit.dart';
import '../shared/widgets.dart';
import '../shared/workspace_brand_mark.dart';
import 'splash.dart';
import '../i18n/app_strings.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen(
    this.session, {
    this.forgotPassword = false,
    this.openForgotPassword,
    this.openRegistration,
    this.closeForgotPassword,
    super.key,
  });
  final Session session;
  final bool forgotPassword;
  final VoidCallback? openForgotPassword, openRegistration;
  final VoidCallback? closeForgotPassword;

  @override
  State<AuthScreen> createState() => _AuthState();
}

class _AuthState extends State<AuthScreen> with WidgetsBindingObserver {
  final address = TextEditingController();
  final email = TextEditingController();
  final password = TextEditingController();
  final code = TextEditingController();
  final credentials = GlobalKey<FormState>();
  bool busy = false;
  bool accepted = false;
  String? loginError;
  bool get reduceMotion => MediaQuery.disableAnimationsOf(context);
  bool recovery = false;
  bool showPassword = false;
  bool resetPage = false;
  Json? discovery;
  String? checkedAddress;
  Session get session => widget.session;
  late Stage _lastStage;
  bool _loginVisible = false;
  bool _loginConfigConfirmed = false;
  bool _asCustomer = false;
  CancelToken? _loginConfigCancel;

  bool get showCustomerLogin =>
      _loginConfigConfirmed && session.customerLoginEnabled;
  bool get asCustomer => showCustomerLogin && _asCustomer;

  @override
  void initState() {
    super.initState();
    address.text = session.server;
    _lastStage = session.stage;
    session.addListener(_onStageChanged);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible =
        (ModalRoute.isCurrentOf(context) ?? true) && !widget.forgotPassword;
    if (visible == _loginVisible) return;
    _loginVisible = visible;
    _loginConfigConfirmed = false;
    _loginConfigCancel?.cancel();
    if (visible) _scheduleLoginRefresh();
  }

  void _onStageChanged() {
    final stage = session.stage;
    if (_lastStage == stage) return;
    _lastStage = stage;
    if (stage == Stage.login && _loginVisible) _scheduleLoginRefresh();
  }

  void _scheduleLoginRefresh() {
    _loginConfigConfirmed = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _loginVisible) unawaited(_refreshLoginConfig());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _loginVisible) {
      unawaited(_refreshLoginConfig());
    }
  }

  Future<void> _refreshLoginConfig() async {
    if (session.stage != Stage.login) return;
    _loginConfigCancel?.cancel();
    final token = _loginConfigCancel = CancelToken();
    setState(() => _loginConfigConfirmed = false);
    final confirmed = await session.refreshLoginConfig(cancelToken: token);
    if (!mounted || token.isCancelled) return;
    setState(() {
      _loginConfigConfirmed = confirmed;
      if (!showCustomerLogin) _asCustomer = false;
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    session.removeListener(_onStageChanged);
    _loginConfigCancel?.cancel();
    for (final controller in [address, email, password, code]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
    } catch (error) {
      if (mounted) toast(context, errorText(error));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void changeServer() => run(() async {
    address.text = session.server;
    discovery = null;
    checkedAddress = null;
    password.clear();
    code.clear();
    setState(() => _asCustomer = false);
    await session.changeStartupServer();
  });

  void signIn() {
    if (busy || credentials.currentState?.validate() != true) return;
    setState(() => loginError = null);
    run(() async {
      HapticFeedback.selectionClick();
      try {
        await session.login(
          email.text,
          password.text,
          asCustomer: asCustomer,
          onAccepted: () async {
            if (!mounted) return;
            setState(() => accepted = true);
            if (!reduceMotion) {
              await Future<void>.delayed(const Duration(milliseconds: 220));
            }
          },
        );
        if (mounted) password.clear();
      } catch (error) {
        if (mounted) setState(() => loginError = errorText(error));
      } finally {
        if (mounted) setState(() => accepted = false);
      }
    });
  }

  void checkServer() => run(() async {
    final input = address.text;
    final result = await session.discover(input);
    if (!mounted || address.text != input) return;
    setState(() {
      checkedAddress = input;
      discovery = result;
    });
  });

  void resetPassword() => run(() async {
    final target = asCustomer
        ? session.registration['customer_forgot_password_url']
        : (session.brand['forgot_password_url'] ??
              '${session.server}/admin/forgot-password');
    if (target is! String) {
      throw FormatException(tr('Customer password reset is unavailable.'));
    }
    final url = Uri.parse(target);
    if (url.origin != Uri.parse(session.server).origin) {
      throw FormatException(tr('Cannot open password reset.'));
    }
    await AppLinkOpener.openUnauthenticatedCrmUrl(
      context,
      session,
      url,
      title: tr('Reset password'),
    );
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, _) {
      final stage = session.stage;
      if (stage == Stage.splash) return StartupSplash(session);

      if (stage == Stage.login && (widget.forgotPassword || resetPage)) {
        return ResetPasswordScreen(
          onBack: widget.forgotPassword
              ? widget.closeForgotPassword ??
                    () => Navigator.of(context).maybePop()
              : () => setState(() => resetPage = false),
          onOpen: resetPassword,
          busy: busy,
        );
      }

      if (stage == Stage.login) return loginLayout();
      if (stage == Stage.ready) {
        return const Scaffold(
          body: SafeArea(
            child: Center(child: Icon(Icons.check_circle_outline, size: 42)),
          ),
        );
      }
      final connect = stage == Stage.connect;
      final hero = connect;
      final verified =
          connect && discovery != null && checkedAddress == address.text;
      return Scaffold(
        appBar: stage == Stage.challenge
            ? AppBar(
                title: Text(tr('2-step code')),
                leading: BackButton(
                  onPressed: () {
                    session.challenge = '';
                    code.clear();
                    session.move(Stage.login);
                  },
                ),
              )
            : null,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Align(
                alignment: Alignment.topCenter,
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (hero)
                        SizedBox(
                          height: 210,
                          child: OrbitArtwork(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              spacing: 10,
                              children: [
                                WorkspaceBrandMark(session, size: 62),
                                Text(
                                  tr('Connect your CRM'),
                                  style: Theme.of(
                                    context,
                                  ).textTheme.headlineSmall,
                                ),
                                Text(tr('Enter your CRM address')),
                              ],
                            ),
                          ),
                        ),
                      Transform.translate(
                        offset: Offset(0, hero ? -24 : 0),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Theme.of(context).scaffoldBackgroundColor,
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(28),
                            ),
                          ),
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                              20,
                              hero ? 23 : 42,
                              20,
                              16,
                            ),
                            child: AutofillGroup(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                spacing: 12,
                                children: [
                                  if (connect) ...[
                                    TextField(
                                      controller: address,
                                      keyboardType: TextInputType.url,
                                      textInputAction: TextInputAction.go,
                                      decoration: InputDecoration(
                                        labelText: tr('CRM server URL'),
                                        hintText: tr('crm.yourcompany.com'),
                                        prefixIcon: const Icon(Icons.language),
                                      ),
                                      onChanged: (_) {
                                        if (discovery != null) {
                                          setState(() => discovery = null);
                                        }
                                      },
                                      onSubmitted: (_) => checkServer(),
                                    ),
                                    if (verified)
                                      Reveal(
                                        child: Surface(
                                          child: Column(
                                            spacing: 10,
                                            children: [
                                              const _ServerLine(
                                                'Reachable',
                                                '✓ HTTPS',
                                              ),
                                              _ServerLine(
                                                'Workspace',
                                                discovery!['name']
                                                        ?.toString() ??
                                                    'Workspace',
                                              ),
                                              _ServerLine(
                                                'REST API',
                                                '/api · v${discovery!['api_version']}',
                                              ),
                                              const _ServerLine(
                                                'Branding',
                                                'Loaded',
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    GradientButton(
                                      verified ? tr('Continue') : tr('Connect'),
                                      verified
                                          ? () => run(
                                              () => session.connect(
                                                checkedAddress!,
                                              ),
                                            )
                                          : checkServer,
                                      busy: busy,
                                    ),
                                  ],
                                  if (stage == Stage.challenge)
                                    ...challengeFields(context),
                                  if (!hero && stage != Stage.challenge)
                                    ...statusFields(context, stage),
                                  if (!connect)
                                    TextButton(
                                      onPressed: busy ? null : changeServer,
                                      child: Text(tr('Change server')),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );

  Widget loginLayout() {
    final compact = MediaQuery.viewInsetsOf(context).bottom > 0;
    final tagline = session.tagline;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 8,
                      children: [
                        OrbitArtwork(
                          child: Center(
                            child: workspaceMark(compact ? 40 : 72),
                          ),
                        ),
                        Text(
                          session.name,
                          textAlign: TextAlign.center,
                          style: compact
                              ? text.titleLarge
                              : text.headlineMedium,
                        ),
                        if (tagline.isNotEmpty && !compact)
                          Text(tagline, textAlign: TextAlign.center),
                        if (showCustomerLogin)
                          SegmentedButton<bool>(
                            segments: [
                              ButtonSegment(
                                value: false,
                                label: Text(tr('Staff')),
                              ),
                              ButtonSegment(
                                value: true,
                                label: Text(tr('Customer')),
                              ),
                            ],
                            selected: {asCustomer},
                            onSelectionChanged: busy
                                ? null
                                : (selection) => setState(() {
                                    _asCustomer = selection.first;
                                    loginError = null;
                                  }),
                          ),
                        Surface(
                          padding: const EdgeInsets.all(16),
                          child: AutofillGroup(
                            child: Form(
                              key: credentials,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                spacing: 10,
                                children: [
                                  ...loginFields(context),
                                  if (!compact) loginActions(),
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (showCustomerLogin &&
                            session.registrationEnabled &&
                            widget.openRegistration != null)
                          TextButton(
                            onPressed: busy ? null : widget.openRegistration,
                            child: Text(tr('Create an account')),
                          ),
                        if (!compact) serverButton(),
                      ],
                    ),
                  ),
                ),
                if (compact)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 4, 18, 4),
                    child: GradientButton(
                      tr('Sign in'),
                      signIn,
                      busy: busy,
                      complete: accepted,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget workspaceMark(double size) =>
      WorkspaceBrandMark(session, size: size, hero: true);

  Widget loginActions() {
    final targetEmail = email.text.trim().isNotEmpty
        ? email.text.trim()
        : session.biometricAccountEmail;
    final lockedOut =
        session.server.isNotEmpty &&
        session.biometricService.isLockedOut(session.server, targetEmail);
    final caps = session.biometricCapabilities;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        GradientButton(tr('Sign in'), signIn, busy: busy, complete: accepted),
        if (!asCustomer && session.canUseBiometricSignIn)
          OutlinedButton.icon(
            onPressed: busy
                ? null
                : () => run(() async {
                    HapticFeedback.selectionClick();
                    try {
                      await session.signInWithBiometrics(
                        email: email.text.trim().isNotEmpty
                            ? email.text.trim()
                            : null,
                      );
                    } catch (error) {
                      if (mounted) {
                        setState(() => loginError = errorText(error));
                      }
                    }
                  }),
            icon: Icon(caps.kind.icon),
            label: Text(
              targetEmail != null && email.text.trim().isEmpty
                  ? '${caps.kind.signInButtonLabel} ($targetEmail)'
                  : caps.kind.signInButtonLabel,
            ),
          )
        else if (!asCustomer && lockedOut)
          Text(
            tr(
              'Too many biometric attempts. Sign in with your password to continue.',
            ),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.error,
            ),
          ),
      ],
    );
  }

  Widget serverButton() => TextButton(
    onPressed: busy ? null : changeServer,
    child: Text(
      tr('{0} · Change server', [
        Uri.tryParse(session.server)?.host ?? session.server,
      ]),
    ),
  );

  List<Widget> loginFields(BuildContext context) => [
    _FocusGlow(
      child: TextFormField(
        controller: email,
        textInputAction: TextInputAction.next,
        keyboardType: TextInputType.emailAddress,
        autofillHints: const [AutofillHints.username],
        validator: (value) =>
            RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value?.trim() ?? '')
            ? null
            : 'Enter your work email',
        decoration: InputDecoration(
          labelText: tr('Email'),
          prefixIcon: const Icon(Icons.mail_outline),
        ),
      ),
    ),
    _FocusGlow(
      child: TextFormField(
        controller: password,
        obscureText: !showPassword,
        autofillHints: const [AutofillHints.password],
        textInputAction: TextInputAction.go,
        onFieldSubmitted: (_) => signIn(),
        validator: (value) =>
            value?.isNotEmpty == true ? null : 'Enter your password',
        decoration: InputDecoration(
          labelText: tr('Password'),
          prefixIcon: const Icon(Icons.lock_outline),
          suffixIcon: IconButton(
            icon: Icon(
              showPassword
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
            ),
            tooltip: showPassword ? tr('Hide password') : tr('Show password'),
            onPressed: () => setState(() => showPassword = !showPassword),
          ),
        ),
      ),
    ),
    if (loginError != null)
      Text(
        loginError!,
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
    Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Semantics(
          label: tr('Remember me'),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              Switch(
                value: session.remember,
                onChanged: (value) => setState(() => session.remember = value),
              ),
              Text(tr('Remember me')),
            ],
          ),
        ),
        if (!asCustomer || session.customerLoginEnabled)
          TextButton(
            onPressed: busy
                ? null
                : asCustomer
                ? resetPassword
                : widget.openForgotPassword ??
                      () => setState(() => resetPage = true),
            child: Text(tr('Forgot password?')),
          ),
      ],
    ),
  ];

  List<Widget> challengeFields(BuildContext context) => [
    _intro(
      context,
      Icons.phonelink_lock_outlined,
      tr('Enter your 2-step code'),
      recovery
          ? tr('Use a recovery code from your CRM account.')
          : tr('Enter the six-digit code from your authenticator app.'),
    ),
    if (recovery)
      TextField(
        controller: code,
        decoration: InputDecoration(labelText: tr('Recovery code')),
        onSubmitted: (_) => run(() => session.verify(code.text, true)),
      )
    else
      VerificationCode(
        controller: code,
        onSubmit: () => run(() => session.verify(code.text, false)),
      ),
    GradientButton(
      tr('Verify & continue'),
      () => run(() => session.verify(code.text, recovery)),
      busy: busy,
    ),
    TextButton(
      onPressed: () => setState(() {
        recovery = !recovery;
        code.clear();
      }),
      child: Text(recovery ? tr('Use authenticator') : tr('Use recovery code')),
    ),
  ];

  List<Widget> statusFields(BuildContext context, Stage stage) {
    final (icon, title, message) = switch (stage) {
      Stage.inactive => (
        Icons.vpn_key_outlined,
        tr('Mobile access is inactive'),
        tr('Ask your CRM administrator to activate the mobile connector.'),
      ),
      Stage.denied => (
        Icons.lock_outline,
        tr('API access denied'),
        tr('Ask your administrator for staff API access.'),
      ),
      Stage.locked => (
        Icons.fingerprint,
        tr('Unlock workspace'),
        tr('Use biometrics to continue to your CRM.'),
      ),
      _ => (Icons.cloud_off_outlined, tr('Connection failed'), session.issue),
    };
    return [
      _intro(context, icon, title, message),
      GradientButton(
        stage == Stage.locked ? tr('Unlock') : tr('Retry'),
        () => run(stage == Stage.locked ? session.unlock : session.retry),
        busy: busy,
      ),
      if (stage == Stage.locked)
        TextButton(
          onPressed: busy ? null : () => run(session.logout),
          child: Text(tr('Sign in with password')),
        ),
    ];
  }

  Widget _intro(
    BuildContext context,
    IconData icon,
    String title,
    String message,
  ) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Column(
      spacing: 10,
      children: [
        ScreenSymbol(icon),
        Text(
          title,
          textAlign: TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
        ),
        Text(message, textAlign: TextAlign.center),
      ],
    ),
  );
}

class _FocusGlow extends StatefulWidget {
  const _FocusGlow({required this.child});
  final Widget child;

  @override
  State<_FocusGlow> createState() => _FocusGlowState();
}

class _FocusGlowState extends State<_FocusGlow> {
  bool focused = false;

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    onFocusChange: (value) => setState(() => focused = value),
    child: AnimatedContainer(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 150),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        boxShadow: focused
            ? [
                BoxShadow(
                  color: Theme.of(
                    context,
                  ).colorScheme.primary.withValues(alpha: .25),
                  blurRadius: 12,
                ),
              ]
            : const [],
      ),
      child: widget.child,
    ),
  );
}

class _ServerLine extends StatelessWidget {
  const _ServerLine(this.label, this.value);
  final String label, value;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 8,
    children: [
      Expanded(
        child: Text(
          label,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
      Expanded(
        child: Text(
          value,
          textAlign: TextAlign.end,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
    ],
  );
}

class ResetPasswordScreen extends StatelessWidget {
  const ResetPasswordScreen({
    required this.onBack,
    required this.onOpen,
    this.busy = false,
    super.key,
  });
  final VoidCallback onBack, onOpen;
  final bool busy;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: BackButton(onPressed: onBack),
      title: Text(tr('Reset password')),
    ),
    body: Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 450),
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            StatePanel(
              tr('Reset on your server'),
              icon: Icons.lock_reset,
              message: tr(
                'Open your CRM’s secure password reset page inside the app.',
              ),
            ),
            GradientButton(tr('Open reset page'), onOpen, busy: busy),
            TextButton(onPressed: onBack, child: Text(tr('Back to sign in'))),
          ],
        ),
      ),
    ),
  );
}

class VerificationCode extends StatelessWidget {
  const VerificationCode({
    required this.controller,
    required this.onSubmit,
    super.key,
  });
  final TextEditingController controller;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 60,
    child: Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(
          child: ListenableBuilder(
            listenable: controller,
            builder: (context, _) {
              final input = controller.text;
              final colors = Theme.of(context).colorScheme;
              return Row(
                spacing: 7,
                children: [
                  for (var index = 0; index < 6; index++)
                    Expanded(
                      child: Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: colors.surface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: index == input.length
                                ? colors.primary
                                : colors.outlineVariant,
                          ),
                        ),
                        child: Text(
                          index < input.length ? input[index] : '',
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        Semantics(
          label: tr('Authenticator code'),
          child: Opacity(
            opacity: 0,
            alwaysIncludeSemantics: true,
            child: TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              autofillHints: const [AutofillHints.oneTimeCode],
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6),
              ],
              onSubmitted: (_) => onSubmit(),
            ),
          ),
        ),
      ],
    ),
  );
}
