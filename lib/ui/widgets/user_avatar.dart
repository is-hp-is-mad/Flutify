import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import 'cover_image.dart';

/// The current account's avatar, the same across the app (settings account
/// card, desktop top bar, home / library top bars):
///
/// - With an avatar image: a round image;
/// - Signed in without an avatar: the nickname's first character + **a
///   background fixed by username** (the same account keeps the same color
///   under any theme, accent or cover color, matching Spotify's default
///   avatar);
/// - Not signed in: a person icon.
class UserAvatar extends StatelessWidget {
  final double size;

  const UserAvatar({super.key, required this.size});

  /// Default avatar backgrounds: medium lightness with enough contrast for
  /// white text, clear in both light and dark themes.
  static const List<Color> _palette = [
    Color(0xFF4F7CF7), // blue
    Color(0xFF8E5CF6), // purple
    Color(0xFFE0457B), // rose
    Color(0xFFE8663D), // orange
    Color(0xFF1F9E89), // teal
    Color(0xFF2F8FD0), // sky blue
    Color(0xFFB8508F), // magenta
    Color(0xFF5E7D3A), // olive green
  ];

  /// FNV-1a: stable across runs and platforms (String.hashCode is not
  /// guaranteed to be).
  static Color colorFor(String seed) {
    var hash = 0x811c9dc5;
    for (final unit in seed.codeUnits) {
      hash = ((hash ^ unit) * 0x01000193) & 0xFFFFFFFF;
    }
    return _palette[hash % _palette.length];
  }

  @override
  Widget build(BuildContext context) {
    final (signedIn, username, name, avatar) = context
        .select<AuthProvider, (bool, String, String, String)>(
          (a) => (a.isSignedIn, a.username, a.displayName, a.avatarUrl),
        );

    if (signedIn && avatar.isNotEmpty) {
      return CoverImage(
        url: avatar,
        size: size,
        circular: true,
        placeholderIcon: Icons.person_rounded,
      );
    }

    final colorScheme = Theme.of(context).colorScheme;
    final trimmed = name.trim();
    if (!signedIn || trimmed.isEmpty) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerHighest,
          shape: BoxShape.circle,
        ),
        child: Icon(
          Icons.person_rounded,
          size: size * 0.56,
          color: colorScheme.onSurfaceVariant,
        ),
      );
    }

    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: colorFor(username.isNotEmpty ? username : trimmed),
        shape: BoxShape.circle,
      ),
      child: Text(
        trimmed.characters.first.toUpperCase(),
        // Font size scales with the avatar and ignores the user's text size
        // setting (otherwise it overflows the circle at large sizes)
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w600,
          fontSize: size * 0.42,
          height: 1,
        ),
      ),
    );
  }
}
