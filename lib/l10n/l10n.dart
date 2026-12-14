import 'package:flutter/widgets.dart';

import 'app_localizations.dart';

export 'app_localizations.dart';
export 'model_labels.dart';

/// Entry point for UI strings: widgets always write `context.l10n.xxx`.
///
/// Rules:
/// * All user-visible strings come from ARB files (lib/l10n/app_zh.arb is the
///   template) and are never hard-coded in widgets;
/// * The service layer / providers do not depend on BuildContext; their error
///   messages are converted in the UI layer before being shown.
extension L10nContext on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this);
}
