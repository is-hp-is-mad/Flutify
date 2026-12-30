import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../../core/constants/app_info.dart';
import '../../../../core/platform/flutify_platform.dart';
import '../../../../core/utils/file_log.dart';
import '../../../../l10n/l10n.dart';
import '../../../../models/update_release.dart';
import '../../../../services/diagnostics/android_log_storage.dart';
import '../../../widgets/app_button.dart';
import '../../../widgets/app_modal.dart';
import '../../../widgets/flutify_dialog.dart';
import '../../../widgets/toast/app_toast.dart';
import '../widgets/settings_section.dart';

/// About: version, categorized diagnostic logs, Android user-accessible log
/// directory permission prompt, and open-source licenses.
class AboutSection extends StatefulWidget {
  const AboutSection({super.key});

  @override
  State<AboutSection> createState() => _AboutSectionState();
}

class _AboutSectionState extends State<AboutSection>
    with WidgetsBindingObserver {
  AndroidLogStorageInfo? _androidStorage = AndroidLogStorage.cachedInfo;

  @override
  void initState() {
    super.initState();
    if (!FlutifyPlatform.isTest && Platform.isAndroid) {
      WidgetsBinding.instance.addObserver(this);
      unawaited(_refreshAndroidStorage());
    }
  }

  @override
  void dispose() {
    if (!FlutifyPlatform.isTest && Platform.isAndroid) {
      WidgetsBinding.instance.removeObserver(this);
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshAndroidStorage());
    }
  }

  Future<void> _refreshAndroidStorage() async {
    final info = await AndroidLogStorage.refreshAndApply();
    if (mounted && info != null) {
      setState(() => _androidStorage = info);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final isZh = Localizations.localeOf(context).languageCode == 'zh';
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final chevron = Icon(Icons.chevron_right_rounded, color: muted);
    final isAndroid = !FlutifyPlatform.isTest && Platform.isAndroid;
    final hasPublicLogAccess = _androidStorage?.hasPermission == true;

    return SettingsSection(
      title: l10n.settingsAboutSection,
      children: [
        SettingsTile(
          title: l10n.settingsVersion,
          subtitle: UpdateVersion.isSelfTestBuild ? l10n.nextStageNotice : null,
          trailing: Text(AppInfo.releaseTag, style: TextStyle(color: muted)),
        ),
        if (isAndroid)
          SettingsTile(
            title: isZh ? '日志保存位置（Android）' : 'Log save location (Android)',
            subtitle: hasPublicLogAccess
                ? (isZh
                      ? '已授权保存至 Download/Flutify/logs（按解密 / 请求 / 渲染 / 播放分类）'
                      : 'Saving to Download/Flutify/logs (split into decrypt / network / render / playback)')
                : (isZh
                      ? '当前：${logDirectory.path}。点击授予存储权限以改存至更易查找的 Download/Flutify/logs。'
                      : 'Current: ${logDirectory.path}. Tap to grant storage access for Download/Flutify/logs.'),
            trailing: Icon(
              hasPublicLogAccess
                  ? Icons.folder_open_rounded
                  : Icons.folder_shared_rounded,
              color: muted,
              size: 20,
            ),
            onTap: () => _requestAndroidLogPermission(context, isZh: isZh),
          ),
        SettingsTile(
          title: l10n.settingsCopyLog,
          subtitle: l10n.settingsCopyLogSubtitle,
          trailing: Icon(Icons.content_copy_rounded, color: muted, size: 20),
          onTap: () => _copyLog(context),
        ),
        SettingsTile(
          title: l10n.settingsExportLog,
          subtitle: isZh
              ? '${l10n.settingsExportLogSubtitle}（支持按解密 / 请求 / 渲染 / 播放分类导出）'
              : '${l10n.settingsExportLogSubtitle} (supports decrypt / network / render / playback logs)',
          trailing: Icon(Icons.save_alt_rounded, color: muted, size: 20),
          onTap: () => _exportLog(context, isZh: isZh),
        ),
        SettingsTile(
          title: l10n.settingsLicenses,
          trailing: chevron,
          onTap: () => showLicensePage(
            context: context,
            applicationName: AppInfo.name,
            applicationVersion: AppInfo.releaseTag,
          ),
        ),
      ],
    );
  }

  Future<void> _requestAndroidLogPermission(
    BuildContext context, {
    required bool isZh,
  }) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (_androidStorage?.hasPermission == true) {
      AppToast.showOn(
        messenger,
        isZh
            ? '当前日志目录：${_androidStorage!.publicLogPath}'
            : 'Log folder: ${_androidStorage!.publicLogPath}',
        tone: ToastTone.success,
      );
      return;
    }

    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (dialogContext) => FlutifyDialog(
        icon: const Icon(Icons.folder_shared_rounded),
        title: isZh ? '申请存储权限以保存日志' : 'Storage permission for logs',
        content: Material(
          type: MaterialType.transparency,
          child: Text(
            isZh
                ? '此权限仅用于将分类后的诊断日志（decrypt.log / network.log / render.log / playback.log）及调试音频保存到「Download/Flutify/」目录，方便您在文件管理器中直接找到并发送给开发者，不会读取或修改您的其他文件。'
                : 'This permission is used exclusively to save categorized diagnostic logs (decrypt.log, network.log, render.log, playback.log) and debug audio into Download/Flutify/ so you can easily locate them in any file manager. Flutify will not read or modify any other files.',
          ),
        ),
        actions: [
          AppButton.text(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(context.l10n.commonCancel),
          ),
          AppButton.filled(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(isZh ? '去授权' : 'Grant access'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await AndroidLogStorage.requestStoragePermission();
    await _refreshAndroidStorage();
  }

  /// Copies the tail of this run's log to the clipboard so users can paste it
  /// into feedback (phones have no other way to get the log).
  static Future<void> _copyLog(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final l10n = context.l10n;
    final text = await readLogTail();
    if (text.isEmpty) {
      AppToast.showOn(
        messenger,
        l10n.settingsCopyLogEmpty,
        tone: ToastTone.warning,
      );
      return;
    }
    await Clipboard.setData(ClipboardData(text: text));
    AppToast.showOn(
      messenger,
      l10n.settingsCopyLogDone,
      tone: ToastTone.success,
    );
  }

  static String _categoryLabel(LogCategory cat, {required bool isZh}) =>
      switch (cat) {
        LogCategory.all => isZh ? '完整汇总日志 (flutify.log)' : 'All logs',
        LogCategory.decrypt => isZh ? '解密日志 (decrypt.log)' : 'Decrypt log',
        LogCategory.network => isZh ? '请求日志 (network.log)' : 'Network log',
        LogCategory.render => isZh ? '渲染日志 (render.log)' : 'Render log',
        LogCategory.playback => isZh ? '播放日志 (playback.log)' : 'Playback log',
        LogCategory.other => isZh ? '其他日志 (other.log)' : 'Other log',
      };

  /// Exports a chosen diagnostic log category as a `.log` or `.txt` file.
  static Future<void> _exportLog(
    BuildContext context, {
    required bool isZh,
  }) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final l10n = context.l10n;

    final selected = await showAppDialog<(LogCategory, String)>(
      context: context,
      builder: (dialogContext) => _ExportLogDialog(isZh: isZh),
    );
    if (selected == null) return;
    final (category, ext) = selected;

    final text = await readCategoryLog(category);
    if (text.isEmpty) {
      AppToast.showOn(
        messenger,
        l10n.settingsCopyLogEmpty,
        tone: ToastTone.warning,
      );
      return;
    }

    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final stamp =
        '${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}${two(now.second)}';
    final fileName = 'flutify-${category.stem}-$stamp.$ext';

    try {
      String? targetPath;
      if (!FlutifyPlatform.isMobile) {
        final location = await getSaveLocation(
          suggestedName: fileName,
          acceptedTypeGroups: [
            XTypeGroup(label: ext == 'txt' ? 'Text' : 'Log', extensions: [ext]),
          ],
        );
        if (location == null) return;
        targetPath = location.path;
      } else {
        final androidInfo = AndroidLogStorage.cachedInfo;
        final candidates = <Directory?>[
          if (Platform.isAndroid &&
              androidInfo != null &&
              androidInfo.activeLogPath.isNotEmpty)
            Directory(androidInfo.activeLogPath),
          await getDownloadsDirectory(),
          if (Platform.isAndroid) await getExternalStorageDirectory(),
          await getApplicationDocumentsDirectory(),
        ];
        for (final dir in candidates) {
          if (dir == null) continue;
          try {
            await dir.create(recursive: true);
            final candidate = File(p.join(dir.path, fileName));
            await candidate.writeAsString(text, flush: true);
            targetPath = candidate.path;
            break;
          } catch (_) {
            // Some Android directories may not be directly writable; fall back
            // to the app's external files directory
          }
        }
        if (targetPath == null) {
          throw const FileSystemException('No writable export directory');
        }
        AppToast.showOn(
          messenger,
          l10n.settingsExportLogDone(targetPath),
          tone: ToastTone.success,
        );
        return;
      }
      await File(targetPath).writeAsString(text, flush: true);
      AppToast.showOn(
        messenger,
        l10n.settingsExportLogDone(targetPath),
        tone: ToastTone.success,
      );
    } catch (e) {
      debugPrint('[LogExport] 导出日志失败: $e');
      AppToast.showOn(
        messenger,
        l10n.settingsExportLogFailed,
        tone: ToastTone.error,
      );
    }
  }
}

class _ExportLogDialog extends StatefulWidget {
  final bool isZh;

  const _ExportLogDialog({required this.isZh});

  @override
  State<_ExportLogDialog> createState() => _ExportLogDialogState();
}

class _ExportLogDialogState extends State<_ExportLogDialog> {
  LogCategory _category = LogCategory.all;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return FlutifyDialog(
      icon: const Icon(Icons.save_alt_rounded),
      title: l10n.settingsExportLogFormat,
      content: Material(
        type: MaterialType.transparency,
        child: SizedBox(
          width: 340,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(l10n.settingsExportLogSubtitle),
                const SizedBox(height: 10),
                for (final cat in const [
                  LogCategory.all,
                  LogCategory.decrypt,
                  LogCategory.network,
                  LogCategory.render,
                  LogCategory.playback,
                  LogCategory.other,
                ])
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => setState(() => _category = cat),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 4,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _category == cat
                                ? Icons.radio_button_checked_rounded
                                : Icons.radio_button_off_rounded,
                            size: 20,
                            color: _category == cat
                                ? Theme.of(context).colorScheme.primary
                                : Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _AboutSectionState._categoryLabel(
                                cat,
                                isZh: widget.isZh,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        AppButton.text(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.commonCancel),
        ),
        AppButton.text(
          onPressed: () => Navigator.pop(context, (_category, 'txt')),
          child: const Text('.txt'),
        ),
        AppButton.filled(
          onPressed: () => Navigator.pop(context, (_category, 'log')),
          child: const Text('.log'),
        ),
      ],
    );
  }
}
