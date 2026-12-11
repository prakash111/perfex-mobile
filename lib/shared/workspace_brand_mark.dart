import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../core/session.dart';
import '../i18n/app_strings.dart';

class WorkspaceBrandMark extends StatelessWidget {
  const WorkspaceBrandMark(
    this.session, {
    required this.size,
    this.hero = false,
    super.key,
  });

  final Session session;
  final double size;
  final bool hero;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    final bundled =
        session.server.isEmpty ||
        session.server == const String.fromEnvironment('SERVER_URL');
    final bundledMark = bundled
        ? Image.asset(
            'assets/branding/workspace-logo-${dark ? 'dark' : 'light'}.png',
            width: size,
            height: size,
            fit: BoxFit.contain,
          )
        : SizedBox.square(dimension: size);
    final logo = session.logoFor(dark: dark);
    final Widget mark;
    if (logo != null) {
      mark = CachedNetworkImage(
        imageUrl: logo.toString(),
        httpHeaders: const {'User-Agent': 'Mozilla/5.0'},
        width: size,
        height: size,
        fit: BoxFit.contain,
        fadeInDuration: Duration.zero,
        fadeOutDuration: Duration.zero,
        placeholder: (_, _) => bundledMark,
        errorWidget: (_, _, _) => bundledMark,
      );
    } else if (!session.brandKnown) {
      mark = bundledMark;
    } else {
      final name = session.name.trim();
      mark = Material(
        color: colors.primary,
        borderRadius: BorderRadius.circular(size * .3),
        child: SizedBox.square(
          dimension: size,
          child: Center(
            child: Text(
              name.isEmpty ? '' : name.characters.first.toUpperCase(),
              style: TextStyle(
                color: colors.onPrimary,
                fontSize: size * .48,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      );
    }
    return Semantics(
      label: tr('{0} logo', [session.name]),
      image: true,
      child: hero ? Hero(tag: 'workspace-brand', child: mark) : mark,
    );
  }
}
