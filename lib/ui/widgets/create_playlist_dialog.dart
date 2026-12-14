import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import 'app_button.dart';
import 'app_modal.dart';
import 'flutify_dialog.dart';

/// "Name your playlist" dialog. Returns the entered name, or null when
/// cancelled.
///
/// When [initialName] is empty, the localized default name (`我的歌单` in Chinese)
/// is used.
class CreatePlaylistDialog extends StatefulWidget {
  final String? initialName;

  const CreatePlaylistDialog({super.key, this.initialName});

  static Future<String?> show(BuildContext context, {String? initialName}) {
    return showAppDialog<String>(
      context: context,
      builder: (_) => CreatePlaylistDialog(initialName: initialName),
    );
  }

  @override
  State<CreatePlaylistDialog> createState() => _CreatePlaylistDialogState();
}

class _CreatePlaylistDialogState extends State<CreatePlaylistDialog> {
  late final String _initialName =
      widget.initialName ?? context.l10n.createPlaylistDefaultName;
  late final TextEditingController _controller =
      TextEditingController(text: _initialName)
        ..selection = TextSelection(
          baseOffset: 0,
          extentOffset: _initialName.length,
        );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() => Navigator.pop(context, _controller.text.trim());

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return FlutifyDialog(
      title: l10n.createPlaylistTitle,
      content: Material(
        type: MaterialType.transparency,
        child: TextField(
          controller: _controller,
          autofocus: true,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(hintText: l10n.createPlaylistHint),
        ),
      ),
      actions: [
        AppButton.text(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.commonCancel),
        ),
        AppButton.filled(onPressed: _submit, child: Text(l10n.commonCreate)),
      ],
    );
  }
}
