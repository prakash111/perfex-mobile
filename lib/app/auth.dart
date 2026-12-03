import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/session.dart';
import '../shared/widgets.dart';

class AuthBackdrop extends StatefulWidget {
  const AuthBackdrop(this.title, this.subtitle, {super.key, this.logo});
  final String title, subtitle;
  final String? logo;
  @override
  State<AuthBackdrop> createState() => _BackdropState();
}

class _BackdropState extends State<AuthBackdrop>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final motion = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 8),
  );
  bool resumed = true;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  void update() {
    if (resumed &&
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context) &&
        (ModalRoute.of(context)?.isCurrent ?? true)) {
      if (!motion.isAnimating) motion.repeat(reverse: true);
    } else {
      motion.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    update();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    resumed = state == AppLifecycleState.resumed;
    update();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) => ClipRRect(
    borderRadius: BorderRadius.circular(24),
    child: AnimatedBuilder(
      animation: motion,
      builder: (c, child) => Container(
        height: 195,
        width: double.infinity,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment(-1, motion.value - 1),
            end: Alignment.bottomRight,
            colors: [
              const Color(0xff273073),
              Theme.of(c).colorScheme.primary,
              const Color(0xff6639a9),
            ],
          ),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            for (final r in [120.0, 185.0, 250.0])
              Transform.translate(
                offset: Offset(12 * math.sin(motion.value * math.pi), 0),
                child: Container(
                  width: r,
                  height: r,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white24),
                  ),
                ),
              ),
            child!,
          ],
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (widget.logo != null &&
              Uri.tryParse(widget.logo!)?.scheme == 'https')
            Image.network(
              widget.logo!,
              height: 38,
              errorBuilder: (c, e, s) =>
                  const Icon(Icons.business, color: Colors.white),
            )
          else
            const Icon(Icons.business, color: Colors.white, size: 36),
          const SizedBox(height: 12),
          Text(
            widget.title,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 24,
              fontWeight: FontWeight.bold,
            ),
          ),
          Text(
            widget.subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white),
          ),
        ],
      ),
    ),
  );
}

class AuthScreen extends StatefulWidget {
  const AuthScreen(this.session, {super.key});
  final Session session;
  @override
  State<AuthScreen> createState() => _AuthState();
}

class _AuthState extends State<AuthScreen> {
  final address = TextEditingController(),
      email = TextEditingController(),
      password = TextEditingController(),
      code = TextEditingController();
  bool busy = false, recovery = false;
  Session get s => widget.session;
  @override
  void initState() {
    super.initState();
    address.text = s.server;
  }

  @override
  void dispose() {
    for (final c in [address, email, password, code]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> run(Future<void> Function() action) async {
    setState(() => busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: ListenableBuilder(
              listenable: s,
              builder: (c, _) {
                final stage = s.stage;
                final title = switch (stage) {
                  Stage.connect => 'Connect server',
                  Stage.login => 'Welcome back',
                  Stage.challenge => 'Two-step verification',
                  Stage.locked => 'Unlock workspace',
                  Stage.inactive => 'License inactive',
                  Stage.denied => 'API access denied',
                  Stage.failure => 'Connection failed',
                  _ => s.name,
                };
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    AuthBackdrop(
                      title,
                      stage == Stage.login
                          ? 'Sign in to ${s.name}'
                          : s.brand['tagline'] ?? '',
                      logo: s.brand['logo_url'],
                    ),
                    if (stage == Stage.splash) const LinearProgressIndicator(),
                    if (stage == Stage.connect) ...[
                      TextField(
                        controller: address,
                        keyboardType: TextInputType.url,
                        decoration: const InputDecoration(
                          labelText: 'CRM server URL',
                        ),
                      ),
                      PrimaryButton(
                        'Connect',
                        () => run(() => s.connect(address.text)),
                        loading: busy,
                      ),
                    ],
                    if (stage == Stage.login) ...[
                      TextField(
                        controller: email,
                        keyboardType: TextInputType.emailAddress,
                        autofillHints: const [AutofillHints.username],
                        decoration: const InputDecoration(labelText: 'Email'),
                      ),
                      TextField(
                        controller: password,
                        obscureText: true,
                        autofillHints: const [AutofillHints.password],
                        decoration: const InputDecoration(
                          labelText: 'Password',
                        ),
                      ),
                      CheckboxListTile(
                        value: s.remember,
                        title: const Text('Remember me'),
                        onChanged: (v) =>
                            setState(() => s.remember = v == true),
                      ),
                      PrimaryButton(
                        'Sign in',
                        () => run(() async {
                          await s.login(email.text, password.text);
                          password.clear();
                        }),
                        loading: busy,
                      ),
                      TextButton(
                        onPressed: () => run(() async {
                          final url = Uri.parse(
                            s.brand['forgot_password_url'] ??
                                '${s.server}/admin/forgot-password',
                          );
                          if (url.origin != Uri.parse(s.server).origin ||
                              !await launchUrl(
                                url,
                                mode: LaunchMode.externalApplication,
                              )) {
                            throw const FormatException(
                              'Cannot open password reset.',
                            );
                          }
                        }),
                        child: const Text('Forgot password?'),
                      ),
                    ],
                    if (stage == Stage.challenge) ...[
                      TextField(
                        controller: code,
                        decoration: InputDecoration(
                          labelText: recovery
                              ? 'Recovery code'
                              : 'Authenticator code',
                        ),
                      ),
                      PrimaryButton(
                        'Verify',
                        () => run(() => s.verify(code.text, recovery)),
                        loading: busy,
                      ),
                      TextButton(
                        onPressed: () => setState(() {
                          recovery = !recovery;
                          code.clear();
                        }),
                        child: Text(
                          recovery ? 'Use authenticator' : 'Use recovery code',
                        ),
                      ),
                    ],
                    if (stage == Stage.locked)
                      PrimaryButton(
                        'Unlock',
                        () => run(s.unlock),
                        loading: busy,
                      ),
                    if ([
                      Stage.denied,
                      Stage.failure,
                      Stage.inactive,
                    ].contains(stage)) ...[
                      Text(
                        stage == Stage.denied
                            ? 'Ask your administrator for staff API access.'
                            : stage == Stage.inactive
                            ? 'Ask your administrator to activate the mobile connector.'
                            : s.issue,
                      ),
                      PrimaryButton('Retry', () => run(s.retry), loading: busy),
                    ],
                    if (![Stage.splash, Stage.connect].contains(stage))
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => run(() async {
                                await s.clear();
                                s.move(Stage.connect);
                              }),
                        child: const Text('Change server'),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    ),
  );
}
