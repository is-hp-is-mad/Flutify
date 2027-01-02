import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
import '../../../providers/auth_provider.dart';
import '../../screens/settings/settings_category.dart';
import '../../screens/settings/settings_screen.dart';
import '../../widgets/user_avatar.dart';
import '../tv_collection.dart';
import '../tv_controls.dart';
import '../tv_lists.dart';
import '../tv_screen.dart';

/// The settings on a TV: the categories, each of which opens a page with its
/// groups. Those are the same ones as on other devices, in rows made for the
/// remote control (see `SettingsTile`).
class TvSettingsPage extends StatelessWidget {
  const TvSettingsPage({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: SettingsScreen.routeName),
          builder: (_) => const TvSettingsPage(),
        ),
      );

  @override
  Widget build(BuildContext context) {
    const categories = SettingsCategory.values;
    final account = context.select<AuthProvider, String>(
      (a) => a.isSignedIn ? a.profile?.displayName ?? '' : '',
    );
    return TvScreen(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 286,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                TvMetrics.side,
                TvMetrics.top + 12,
                16,
                TvMetrics.bottom,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TvTitle(context.l10n.commonSettings),
                  if (account.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 18),
                      child: Row(
                        children: [
                          const UserAvatar(size: 40),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              account,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 17),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          Expanded(
            child: TvList(
              count: categories.length,
              extent: 68,
              padding: const EdgeInsets.fromLTRB(
                0,
                TvMetrics.top,
                TvMetrics.side,
                TvMetrics.bottom,
              ),
              onOk: (i) => unawaited(_openCategory(context, categories[i])),
              builder: (context, i, selected) =>
                  _CategoryRow(category: categories[i], selected: selected),
            ),
          ),
        ],
      ),
    );
  }

  static Future<void> _openCategory(
    BuildContext context,
    SettingsCategory category,
  ) => Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: SettingsScreen.routeName),
      builder: (_) => TvSettingsCategoryPage(category),
    ),
  );
}

class _CategoryRow extends StatelessWidget {
  final SettingsCategory category;
  final bool selected;

  const _CategoryRow({required this.category, required this.selected});

  @override
  Widget build(BuildContext context) {
    final ink = TvLook.ink(context, selected: selected);
    return TvRowBox(
      selected: selected,
      child: Row(
        children: [
          Icon(category.icon, size: 28, color: ink),
          const SizedBox(width: 20),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  category.title(context),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 19,
                    height: 1.25,
                    fontWeight: FontWeight.w600,
                    color: ink,
                  ),
                ),
                Text(
                  category.summary(context),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.35,
                    color: TvLook.faintInk(context, selected: selected),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The groups of one category. `TvRemote` moves the frame on it, as its rows
/// hold all kinds of controls.
class TvSettingsCategoryPage extends StatelessWidget {
  final SettingsCategory category;

  const TvSettingsCategoryPage(this.category, {super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    resizeToAvoidBottomInset: true,
    body: MediaQuery.withClampedTextScaling(
      minScaleFactor: 1.1,
      maxScaleFactor: 1.25,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 246,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                TvMetrics.side,
                TvMetrics.top + 12,
                16,
                TvMetrics.bottom,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    category.icon,
                    size: 40,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(height: 12),
                  TvTitle(category.title(context), size: 24, maxLines: 3),
                ],
              ),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                0,
                TvMetrics.top,
                TvMetrics.side,
                TvMetrics.bottom + 20,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: category.sections,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
