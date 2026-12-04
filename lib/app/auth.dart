import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/session.dart';
import '../shared/surfaces.dart';
import '../shared/motion.dart';
import '../shared/orbit.dart';
import '../shared/widgets.dart';
import 'theme.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen(this.session, {super.key});
  final Session session;

  @override
  State<AuthScreen> createState() => _AuthState();
}

class _AuthState extends State<AuthScreen> {
  final address = TextEditingController();
  final email = TextEditingController();
  final password = TextEditingController();
  final code = TextEditingController();
  final credentials = GlobalKey<FormState>();
  bool busy = false;
  bool accepted = false;
  String? loginError;
  bool showingIntro = true;
  Timer? introTimer;
  Timer? connectionTimer;
  bool slowConnection = false;
  bool get reduceMotion => MediaQuery.disableAnimationsOf(context);
  bool recovery = false;
  bool showPassword = false;
  bool resetPage = false;
  Json? discovery;
  String? checkedAddress;
  Session get session => widget.session;

  @override
  void initState() {
    super.initState();
    address.text = session.server;
    showingIntro = session.stage == Stage.splash;
    if (showingIntro) {
      trackConnection();
      introTimer = Timer(const Duration(milliseconds: 1150), () {
        if (mounted) setState(() => showingIntro = false);
      });
    }
  }

  @override
  void dispose() {
    introTimer?.cancel();
    connectionTimer?.cancel();
    for (final controller in [address, email, password, code]) {
      controller.dispose();
    }
    super.dispose();
  }

  void trackConnection() {
    connectionTimer?.cancel();
    slowConnection = false;
    connectionTimer = Timer(const Duration(seconds: 6), () {
      if (mounted && session.stage == Stage.splash) {
        setState(() => slowConnection = true);
      }
    });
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
    await session.clear();
    session.move(Stage.connect);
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
    final url = Uri.parse(
      session.brand['forgot_password_url'] ??
          '${session.server}/admin/forgot-password',
    );
    if (url.origin != Uri.parse(session.server).origin ||
        !await launchUrl(url, mode: LaunchMode.externalApplication)) {
      throw const FormatException('Cannot open password reset.');
    }
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, _) {
      final stage = session.stage;
      if (stage == Stage.splash || showingIntro) {
        return loginLayout(splash: true);
      }

      if (stage == Stage.login && resetPage) {
        return ResetPasswordScreen(
          onBack: () => setState(() => resetPage = false),
          onOpen: resetPassword,
          busy: busy,
        );
      }

      if (stage == Stage.login) return loginLayout();
      final connect = stage == Stage.connect;
      final hero = connect;
      final verified =
          connect && discovery != null && checkedAddress == address.text;
      return Scaffold(
        appBar: stage == Stage.challenge
            ? AppBar(
                title: const Text('2-step code'),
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
                                const ZoomMonogram(size: 62),
                                Text(
                                  'Connect your CRM',
                                  style: Theme.of(
                                    context,
                                  ).textTheme.headlineSmall,
                                ),
                                const Text(
                                  'Enter your Perfex CRM Next address',
                                ),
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
                                      decoration: const InputDecoration(
                                        labelText: 'CRM server URL',
                                        hintText: 'crm.yourcompany.com',
                                        prefixIcon: Icon(Icons.language),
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
                                                    'Perfex CRM',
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
                                      verified ? 'Continue' : 'Connect',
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
                                      child: const Text('Change server'),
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

  Widget loginLayout({bool splash = false}) {
    final compact = MediaQuery.viewInsetsOf(context).bottom > 0;
    final tagline = session.tagline;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: splash ? zoomInk : null,
      resizeToAvoidBottomInset: true,
      body: splash
          ? LayoutBuilder(
              builder: (context, layout) => Stack(
                fit: StackFit.expand,
                children: [
                  Center(
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: 1),
                      duration: reduceMotion
                          ? Duration.zero
                          : const Duration(milliseconds: 750),
                      builder: (context, phase, child) => OrbitArtwork(
                        phase: phase,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: RadialGradient(
                              colors: [
                                zoomViolet.withValues(alpha: .17 * phase),
                                Colors.transparent,
                              ],
                            ),
                          ),
                          child: child,
                        ),
                      ),
                      child: const Hero(
                        tag: 'workspace-mark',
                        child: Image(
                          image: AssetImage('assets/branding/zoom-splash.png'),
                          width: 288,
                          height: 288,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: layout.maxHeight / 2 + 62,
                    left: 16,
                    right: 16,
                    bottom: 0,
                    child: SafeArea(
                      top: false,
                      child: SingleChildScrollView(
                        child: Column(
                          spacing: 8,
                          children: [
                            Text(
                              session.name,
                              textAlign: TextAlign.center,
                              style: text.headlineSmall?.copyWith(
                                color: zoomText,
                              ),
                            ),
                            if (tagline.isNotEmpty)
                              Text(
                                tagline,
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: zoomMuted),
                              ),
                            const SizedBox(
                              width: 132,
                              child: LinearProgressIndicator(
                                semanticsLabel: 'Connecting to your workspace',
                                minHeight: 3,
                                color: zoomViolet,
                                backgroundColor: zoomOutline,
                              ),
                            ),
                            if (slowConnection) ...[
                              const Text(
                                'Still connecting…',
                                style: TextStyle(color: zoomText),
                              ),
                              Wrap(
                                alignment: WrapAlignment.center,
                                children: [
                                  TextButton(
                                    onPressed: busy
                                        ? null
                                        : () => run(() async {
                                            setState(trackConnection);
                                            await session.retry();
                                          }),
                                    child: const Text('Retry'),
                                  ),
                                  TextButton(
                                    onPressed: changeServer,
                                    child: const Text('Change server'),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            )
          : SafeArea(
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
                              Surface(
                                padding: const EdgeInsets.all(16),
                                child: AutofillGroup(
                                  child: Form(
                                    key: credentials,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      spacing: 10,
                                      children: [
                                        ...loginFields(context),
                                        if (!compact) loginActions(),
                                      ],
                                    ),
                                  ),
                                ),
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
                            'Sign in',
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

  Widget workspaceMark(double size) {
    final fallback = ZoomMonogram(size: size);
    final logo = session.logo;
    return ClipRRect(
      borderRadius: BorderRadius.circular(size / 4),
      child: logo == null
          ? fallback
          : Image.network(
              logo.toString(),
              width: size,
              height: size,
              fit: BoxFit.contain,
              errorBuilder: (context, error, stackTrace) => fallback,
            ),
    );
  }

  Widget loginActions() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 6,
    children: [
      GradientButton('Sign in', signIn, busy: busy, complete: accepted),
      OutlinedButton.icon(
        onPressed: busy
            ? null
            : () => run(() async {
                if (session.biometric) {
                  await session.unlock();
                } else {
                  toast(
                    context,
                    'Sign in, then enable fingerprint unlock in Settings.',
                  );
                }
              }),
        icon: const Icon(Icons.fingerprint),
        label: const Text('Use fingerprint'),
      ),
    ],
  );

  Widget serverButton() => TextButton(
    onPressed: busy ? null : changeServer,
    child: Text(
      '${Uri.tryParse(session.server)?.host ?? session.server} · Change server',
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
        decoration: const InputDecoration(
          labelText: 'Email',
          prefixIcon: Icon(Icons.mail_outline),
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
          labelText: 'Password',
          prefixIcon: const Icon(Icons.lock_outline),
          suffixIcon: IconButton(
            icon: Icon(
              showPassword
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
            ),
            tooltip: showPassword ? 'Hide password' : 'Show password',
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
          label: 'Remember me',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              Switch(
                value: session.remember,
                onChanged: (value) => setState(() => session.remember = value),
              ),
              const Text('Remember me'),
            ],
          ),
        ),
        TextButton(
          onPressed: busy ? null : () => setState(() => resetPage = true),
          child: const Text('Forgot password?'),
        ),
      ],
    ),
  ];

  List<Widget> challengeFields(BuildContext context) => [
    _intro(
      context,
      Icons.phonelink_lock_outlined,
      'Enter your 2-step code',
      recovery
          ? 'Use a recovery code from your CRM account.'
          : 'Enter the six-digit code from your authenticator app.',
    ),
    if (recovery)
      TextField(
        controller: code,
        decoration: const InputDecoration(labelText: 'Recovery code'),
        onSubmitted: (_) => run(() => session.verify(code.text, true)),
      )
    else
      VerificationCode(
        controller: code,
        onSubmit: () => run(() => session.verify(code.text, false)),
      ),
    GradientButton(
      'Verify & continue',
      () => run(() => session.verify(code.text, recovery)),
      busy: busy,
    ),
    TextButton(
      onPressed: () => setState(() {
        recovery = !recovery;
        code.clear();
      }),
      child: Text(recovery ? 'Use authenticator' : 'Use recovery code'),
    ),
  ];

  List<Widget> statusFields(BuildContext context, Stage stage) {
    final (icon, title, message) = switch (stage) {
      Stage.inactive => (
        Icons.vpn_key_outlined,
        'Mobile access is inactive',
        'Ask your CRM administrator to activate the mobile connector.',
      ),
      Stage.denied => (
        Icons.lock_outline,
        'API access denied',
        'Ask your administrator for staff API access.',
      ),
      Stage.locked => (
        Icons.fingerprint,
        'Unlock workspace',
        'Use biometrics to continue to your CRM.',
      ),
      _ => (Icons.cloud_off_outlined, 'Connection failed', session.issue),
    };
    return [
      _intro(context, icon, title, message),
      GradientButton(
        stage == Stage.locked ? 'Unlock' : 'Retry',
        () => run(stage == Stage.locked ? session.unlock : session.retry),
        busy: busy,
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
      title: const Text('Reset password'),
    ),
    body: Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 450),
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            const StatePanel(
              'Reset on your server',
              icon: Icons.lock_reset,
              message:
                  'Open your CRM’s secure password reset page in the browser.',
            ),
            GradientButton('Open reset page', onOpen, busy: busy),
            TextButton(onPressed: onBack, child: const Text('Back to sign in')),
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
          label: 'Authenticator code',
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
