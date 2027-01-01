import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
import '../../../providers/auth_provider.dart';
import '../../../services/auth/web_token_exception.dart';
import '../../../services/auth/web_token_service.dart';

/// Signs in with an `sp_dc` that didn't come from the web page in the app:
/// saves it, mints a Web token (which also checks the value), then
/// establishes the signed-in state.
///
/// Returns null, or what went wrong in words for the user.
Future<String?> signInWithSpDc(
  BuildContext context,
  String spDc, {
  String? userAgent,
}) async {
  final l10n = context.l10n;
  final tokens = context.read<WebTokenService>();
  final auth = context.read<AuthProvider?>();
  String error;
  try {
    await tokens.prepareForLogin();
    await tokens.setSpDc(spDc);
    await tokens
        .mintForLogin(userAgent: userAgent)
        .timeout(const Duration(seconds: 30));
    await auth?.completeWebSignIn();
    return null;
  } on WebTokenHttpException catch (e) {
    error = e.statusCode == 401 || e.statusCode == 403
        ? l10n.manualLoginRejected
        : l10n.manualLoginFailed('HTTP ${e.statusCode}');
  } catch (e) {
    error = l10n.manualLoginFailed('$e');
  }
  // Leave no half-finished session behind: the user tries again
  try {
    await tokens.clear();
  } catch (_) {}
  return error;
}
