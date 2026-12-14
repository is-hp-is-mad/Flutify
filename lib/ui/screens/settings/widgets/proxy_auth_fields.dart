import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../l10n/l10n.dart';
import '../../../../services/network/network_proxy.dart';

/// The "Username + Password" inputs of the manual proxy (may be left blank,
/// meaning the proxy needs no authentication).
///
/// Same interaction as [ProxyServerFields]: submits on Enter or when an input
/// loses focus; both being empty is also valid (authentication off), so there
/// is no "invalid" state. [onApply] is called only when the content differs
/// from [username] / [password] (each submit saves to disk, reconfigures the
/// proxy and clears test results), and unsubmitted changes are still submitted
/// when leaving the page.
class ProxyAuthFields extends StatefulWidget {
  final String username;
  final String password;
  final void Function(String username, String password) onApply;

  const ProxyAuthFields({
    super.key,
    required this.username,
    required this.password,
    required this.onApply,
  });

  @override
  State<ProxyAuthFields> createState() => _ProxyAuthFieldsState();
}

class _ProxyAuthFieldsState extends State<ProxyAuthFields> {
  late final TextEditingController _username = TextEditingController(
    text: widget.username,
  );
  late final TextEditingController _password = TextEditingController(
    text: widget.password,
  );
  final FocusNode _usernameFocus = FocusNode();
  final FocusNode _passwordFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _usernameFocus.addListener(_onFocusChange);
    _passwordFocus.addListener(_onFocusChange);
    _username.addListener(_onCredentialEdited);
    _password.addListener(_onCredentialEdited);
  }

  @override
  void didUpdateWidget(ProxyAuthFields old) {
    super.didUpdateWidget(old);
    // When the value changes externally (preferences reset, etc.), sync it into
    // the input; leave the field being edited alone so the user's input isn't
    // overwritten
    if (widget.username != old.username && !_usernameFocus.hasFocus) {
      _username.text = widget.username;
    }
    if (widget.password != old.password && !_passwordFocus.hasFocus) {
      _password.text = widget.password;
    }
  }

  @override
  void dispose() {
    // Closing the settings page directly destroys the focus nodes without
    // triggering the unfocus submit, so unsubmitted changes are submitted here.
    // The element tree is locked at this point and the callback notifies a
    // Provider, so defer it to a microtask
    final username = _username.text.trim();
    final password = _password.text;
    if (_changed(username, password)) {
      final apply = widget.onApply;
      scheduleMicrotask(() => apply(username, password));
    }
    _username.dispose();
    _password.dispose();
    _usernameFocus.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  bool _changed(String username, String password) =>
      username != widget.username || password != widget.password;

  /// Submits when focus leaves this group of inputs (moving between the two
  /// fields doesn't count as leaving).
  void _onFocusChange() {
    if (_usernameFocus.hasFocus || _passwordFocus.hasFocus) return;
    _submit();
  }

  /// Refreshes the authentication hint when the input changes.
  void _onCredentialEdited() => setState(() {});

  void _submit() {
    final username = _username.text.trim();
    if (username != _username.text) _username.text = username;
    // The password isn't trimmed: a password with spaces is valid in itself
    // (HTTPS authenticates through our own tunnel, so any character can be
    // carried)
    if (_changed(username, _password.text)) {
      widget.onApply(username, _password.text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);

    InputDecoration decoration(String hint) => InputDecoration(
      hintText: hint,
      isDense: true,
      filled: true,
      fillColor: theme.colorScheme.surfaceContainerHighest,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide.none,
      ),
    );

    // A colon separates username and password in Basic authentication, so a
    // username containing a colon is bound to fail with the proxy; warn about
    // it up front
    final invalidUsername = !NetworkProxy.isValidUsername(
      _username.text.trim(),
    );
    final incomplete = _username.text.trim().isEmpty != _password.text.isEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('proxy-username'),
                controller: _username,
                focusNode: _usernameFocus,
                decoration: decoration(l10n.settingsProxyUsernameHint),
                keyboardType: TextInputType.text,
                autocorrect: false,
                onSubmitted: (_) => _submit(),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                key: const ValueKey('proxy-password'),
                controller: _password,
                focusNode: _passwordFocus,
                decoration: decoration(l10n.settingsProxyPasswordHint),
                keyboardType: TextInputType.visiblePassword,
                autocorrect: false,
                obscureText: true,
                enableSuggestions: false,
                onSubmitted: (_) => _submit(),
              ),
            ),
          ],
        ),
        if (invalidUsername)
          Padding(
            key: const ValueKey('proxy-username-invalid'),
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              l10n.settingsProxyUsernameInvalid,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
        if (incomplete)
          Padding(
            key: const ValueKey('proxy-auth-incomplete'),
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              l10n.settingsProxyAuthIncomplete,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
      ],
    );
  }
}
