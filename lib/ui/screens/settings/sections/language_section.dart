import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/l10n.dart';
import '../../../../models/app_preferences.dart';
import '../../../../providers/preferences_provider.dart';
import '../../../../providers/spotify_provider.dart';
import '../../../../theme/flutify_tokens.dart';
import '../widgets/settings_menu_field.dart';
import '../widgets/settings_section.dart';

/// Language: system / Simplified or Traditional Chinese / English / `日本語`.
///
/// The UI switches language immediately; content localized by Spotify, such as
/// the home page, is fetched again on the next frame (after Accept-Language has
/// been updated).
class LanguageSection extends StatefulWidget {
  const LanguageSection({super.key});

  @override
  State<LanguageSection> createState() => _LanguageSectionState();
}

class _LanguageSectionState extends State<LanguageSection> {
  final _focusNode = FocusNode();
  bool _open = false;

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  void _change(BuildContext context, AppLanguage language) {
    final provider = context.read<PreferencesProvider>();
    if (provider.prefs.language == language) return;
    final spotify = context.read<SpotifyProvider>();
    provider.update(provider.prefs.copyWith(language: language));
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => spotify.loadInitialData(),
    );
  }

  /// Button tap: opens / closes the language menu.
  ///
  /// Only trusts [MenuController]'s own state and ignores the local [_open]:
  /// once the two disagree (e.g. after the menu is closed externally the
  /// overlay goes away before `onClose`), the local state would treat this tap
  /// as "close", so the button would look unresponsive: the menu doesn't open
  /// and the UI doesn't change language.
  ///
  /// The menu is anchored on the button, and when open its first item sits
  /// right over the button's center: in hit testing the menu item covers the
  /// button, so a real tap at the center is consumed by the menu item. The
  /// button therefore gets no taps at all while the menu is open, and opening /
  /// closing has to be left to the menu items and [MenuAnchor]'s own `onClose`.
  /// `_open` must also be set immediately when opening, not in a callback, or
  /// the arrow icon flips one frame late.
  void _toggleMenu(MenuController controller) {
    if (controller.isOpen) {
      controller.close();
      return;
    }
    _open = true;
    controller.open();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final radius = context.tokens.radius(16);
    final language = context.select<PreferencesProvider, AppLanguage>(
      (p) => p.prefs.language,
    );
    String label(AppLanguage value) => switch (value) {
      AppLanguage.system => l10n.settingsLanguageSystem,
      AppLanguage.zh => l10n.settingsLanguageZh,
      AppLanguage.zhHant => l10n.settingsLanguageZhHant,
      AppLanguage.en => l10n.settingsLanguageEn,
      AppLanguage.ja => l10n.settingsLanguageJa,
    };

    // Soft glass: the same HyperOS dropdown as the settings page ("current
    // value ⇕" on the right, a tall single-choice list)
    final hyperField = context.tokens.hyperMaterial
        ? SettingsMenuField<AppLanguage>(
            buttonKey: const ValueKey('interface-language'),
            semanticLabel: l10n.settingsLanguage,
            value: language,
            options: [
              for (final value in AppLanguage.values)
                SettingsMenuOption(value: value, label: label(value)),
            ],
            onChanged: (value) => _change(context, value),
          )
        : null;

    return SettingsSection(
      title: l10n.settingsLanguageSection,
      children: [
        SettingsTile(
          title: l10n.settingsLanguage,
          subtitle: l10n.settingsLanguageSubtitle,
          below:
              hyperField ??
              LayoutBuilder(
                builder: (context, constraints) => MenuAnchor(
                  childFocusNode: _focusNode,
                  crossAxisUnconstrained: false,
                  alignmentOffset: const Offset(0, 4),
                  onOpen: () => setState(() => _open = true),
                  onClose: () => setState(() => _open = false),
                  style: MenuStyle(
                    minimumSize: WidgetStatePropertyAll(
                      Size(constraints.maxWidth, 0),
                    ),
                    maximumSize: WidgetStatePropertyAll(
                      Size(constraints.maxWidth, double.infinity),
                    ),
                    backgroundColor: WidgetStatePropertyAll(
                      colors.surfaceContainer,
                    ),
                    shape: WidgetStatePropertyAll(
                      RoundedRectangleBorder(borderRadius: radius),
                    ),
                    padding: const WidgetStatePropertyAll(EdgeInsets.all(8)),
                  ),
                  menuChildren: [
                    for (final value in AppLanguage.values)
                      MenuItemButton(
                        onPressed: () => _change(context, value),
                        trailingIcon: language == value
                            ? const Icon(Icons.check_rounded)
                            : const SizedBox(width: 24),
                        style: MenuItemButton.styleFrom(
                          minimumSize: const Size(0, 48),
                          backgroundColor: language == value
                              ? colors.secondaryContainer
                              : null,
                          foregroundColor: language == value
                              ? colors.onSecondaryContainer
                              : colors.onSurface,
                          shape: RoundedRectangleBorder(
                            borderRadius: context.tokens.radius(12),
                          ),
                        ),
                        child: Text(label(value)),
                      ),
                  ],
                  builder: (context, controller, child) => Semantics(
                    label: l10n.settingsLanguage,
                    expanded: _open,
                    child: FilledButton(
                      key: const ValueKey('interface-language'),
                      focusNode: _focusNode,
                      onPressed: () => _toggleMenu(controller),
                      style:
                          FilledButton.styleFrom(
                            backgroundColor: colors.surfaceContainerHighest,
                            foregroundColor: colors.onSurface,
                            textStyle: theme.textTheme.bodyLarge,
                            minimumSize: const Size.fromHeight(56),
                            padding: const EdgeInsets.all(16),
                            shape: RoundedRectangleBorder(borderRadius: radius),
                          ).copyWith(
                            side: WidgetStateProperty.resolveWith(
                              (states) => states.contains(WidgetState.focused)
                                  ? BorderSide(color: colors.primary, width: 2)
                                  : BorderSide.none,
                            ),
                          ),
                      child: Row(
                        children: [
                          const Icon(Icons.language_rounded),
                          const SizedBox(width: 12),
                          Expanded(child: Text(label(language))),
                          const SizedBox(width: 12),
                          Icon(
                            _open
                                ? Icons.expand_less_rounded
                                : Icons.expand_more_rounded,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
        ),
      ],
    );
  }
}
