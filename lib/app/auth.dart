import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/session.dart';
import '../shared/surfaces.dart';
import '../shared/motion.dart';
import '../shared/widgets.dart';

class AuthBackdrop extends StatefulWidget {
  const AuthBackdrop(
    this.title,
    this.subtitle, {
    this.logo,
    this.splash = false,
    this.server = false,
    super.key,
  });
  final String title, subtitle;
  final String? logo;
  final bool splash, server;

  @override
  State<AuthBackdrop> createState() => _BackdropState();
}

class _BackdropState extends State<AuthBackdrop>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final motion = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 12),
  );
  bool resumed = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  void updateMotion() {
    final animate =
        resumed &&
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context) &&
        (ModalRoute.of(context)?.isCurrent ?? true);
    if (animate && !motion.isAnimating) {
      motion.repeat();
    } else if (!animate) {
      motion.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    updateMotion();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    resumed = state == AppLifecycleState.resumed;
    updateMotion();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final logo = Uri.tryParse(widget.logo ?? '');
    final letter = widget.title.isEmpty
        ? 'P'
        : String.fromCharCode(widget.title.runes.first).toUpperCase();
    final mark = widget.server
        ? const Icon(Icons.language, color: Colors.white, size: 34)
        : Text(
            letter,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 34,
              fontWeight: FontWeight.w800,
            ),
          );
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: widget.server
                    ? [primary, violet, cyan]
                    : [
                        Color.lerp(primary, const Color(0xff0a0d1f), .32)!,
                        const Color(0xff312e81),
                        const Color(0xff0f172a),
                      ],
              ),
            ),
          ),
          if (!widget.server)
            RepaintBoundary(child: CustomPaint(painter: _AuthPattern(motion))),
          Center(
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 12, 20, widget.splash ? 0 : 26),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 10,
                children: [
                  SizedBox.square(
                    dimension: widget.splash ? 124 : 74,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        if (widget.splash)
                          Positioned.fill(
                            child: CircularProgressIndicator(
                              value: MediaQuery.disableAnimationsOf(context)
                                  ? .35
                                  : null,
                              color: Colors.white,
                              backgroundColor: Colors.white24,
                              strokeWidth: 3,
                            ),
                          ),
                        Container(
                          width: 74,
                          height: 74,
                          padding: const EdgeInsets.all(10),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: .16),
                            borderRadius: BorderRadius.circular(26),
                            border: Border.all(color: Colors.white38),
                            boxShadow: const [
                              BoxShadow(
                                color: Colors.black26,
                                blurRadius: 24,
                                offset: Offset(0, 9),
                              ),
                            ],
                          ),
                          child: logo?.scheme == 'https'
                              ? Image.network(
                                  logo.toString(),
                                  errorBuilder: (_, _, _) => mark,
                                )
                              : mark,
                        ),
                      ],
                    ),
                  ),
                  Text(
                    widget.title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: widget.splash ? 31 : 24,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (widget.subtitle.isNotEmpty)
                    Text(
                      widget.subtitle,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (!widget.server)
            for (final (index, item) in [
              (const Alignment(-.73, -.42), Icons.show_chart),
              (const Alignment(.74, -.55), Icons.chat_bubble_outline),
              (const Alignment(-.62, .50), Icons.receipt_long_outlined),
              (const Alignment(.67, .43), Icons.calendar_month_outlined),
            ].indexed)
              Align(
                alignment: item.$1,
                child: AnimatedBuilder(
                  animation: motion,
                  child: _FloatingIcon(item.$2),
                  builder: (_, child) {
                    final drift = math.sin(motion.value * 2 * math.pi + index);
                    return Transform.translate(
                      offset: Offset(0, -7 * drift),
                      child: Transform.rotate(angle: .13 * drift, child: child),
                    );
                  },
                ),
              ),
        ],
      ),
    );
  }
}

class _FloatingIcon extends StatelessWidget {
  const _FloatingIcon(this.icon);
  final IconData icon;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      padding: const EdgeInsets.all(7),
      decoration: BoxDecoration(
        color: Colors.white12,
        borderRadius: BorderRadius.circular(11),
      ),
      child: Icon(icon, color: Colors.white70, size: 18),
    ),
  );
}

class _AuthPattern extends CustomPainter {
  _AuthPattern(this.animation) : super(repaint: animation);
  final Animation<double> animation;

  @override
  void paint(Canvas canvas, Size size) {
    final time = animation.value * math.pi * 2;
    final center = Offset(size.width / 2, size.height * .43);
    for (final item in [
      (Offset(size.width * .06, size.height * .14), const Color(0xff22d3ee)),
      (Offset(size.width * .94, size.height * .87), const Color(0xffa855f7)),
    ]) {
      final point = item.$1 + Offset(16 * math.sin(time), 10 * math.cos(time));
      final radius = size.width * .48;
      canvas.drawCircle(
        point,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [item.$2.withValues(alpha: .42), Colors.transparent],
          ).createShader(Rect.fromCircle(center: point, radius: radius)),
      );
    }

    final drift = 10 * math.sin(time);
    for (var x = 12.0; x < size.width; x += 22) {
      for (var y = 0.0; y < size.height; y += 22) {
        final point = Offset(x + drift, y + drift);
        final fade = (1 - (point - center).distance / (size.width * .58)).clamp(
          0.0,
          1.0,
        );
        canvas.drawCircle(
          point,
          1.15,
          Paint()..color = Colors.white.withValues(alpha: .32 * fade),
        );
      }
    }
    for (final ring in [60.0, 95.0, 130.0]) {
      canvas.drawCircle(
        center,
        ring + 5 * math.sin(time + ring),
        Paint()
          ..color = Colors.white24
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
    }
  }

  @override
  bool shouldRepaint(_AuthPattern oldDelegate) =>
      oldDelegate.animation != animation;
}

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
  bool busy = false;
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
  }

  @override
  void dispose() {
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
    await session.clear();
    session.move(Stage.connect);
  });

  void signIn() => run(() async {
    await session.login(email.text, password.text);
    if (mounted) password.clear();
  });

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
      if (stage == Stage.splash) {
        return Scaffold(
          backgroundColor: const Color(0xff0f172a),
          body: AuthBackdrop(
            session.name,
            'Connecting to your workspace',
            splash: true,
          ),
        );
      }

      if (stage == Stage.login && resetPage) {
        return ResetPasswordScreen(
          onBack: () => setState(() => resetPage = false),
          onOpen: resetPassword,
          busy: busy,
        );
      }

      final login = stage == Stage.login;
      final connect = stage == Stage.connect;
      final hero = login || connect;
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
                          height: login ? 270 : 210,
                          child: AuthBackdrop(
                            login ? session.name : 'Connect your CRM',
                            login
                                ? (session.brand['tagline'] as String? ?? '')
                                          .isEmpty
                                      ? 'Your business, in your pocket'
                                      : session.brand['tagline'] as String
                                : 'Enter your Perfex CRM Next address',
                            server: connect,
                            logo: login
                                ? session.brand['logo_url'] as String?
                                : null,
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
                                  if (login) ...loginFields(context),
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
                                      child: Text(
                                        login
                                            ? '${Uri.tryParse(session.server)?.host ?? session.server} · Change server'
                                            : 'Change server',
                                      ),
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

  List<Widget> loginFields(BuildContext context) => [
    Text(
      'Welcome back',
      style: Theme.of(
        context,
      ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
    ),
    const Text('Sign in to continue'),
    TextField(
      controller: email,
      textInputAction: TextInputAction.next,
      keyboardType: TextInputType.emailAddress,
      autofillHints: const [AutofillHints.username],
      decoration: const InputDecoration(labelText: 'Email'),
    ),
    TextField(
      controller: password,
      obscureText: !showPassword,
      autofillHints: const [AutofillHints.password],
      textInputAction: TextInputAction.go,
      onSubmitted: (_) => signIn(),
      decoration: InputDecoration(
        labelText: 'Password',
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
    Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Semantics(
          label: 'Remember me',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              Switch(
                value: session.remember,
                onChanged: (value) => setState(() => session.remember = value),
              ),
              const Text('Remember me', style: TextStyle(fontSize: 12)),
            ],
          ),
        ),
        TextButton(
          onPressed: busy ? null : () => setState(() => resetPage = true),
          child: const Text('Forgot password?'),
        ),
      ],
    ),
    GradientButton('Sign in', signIn, busy: busy),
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
