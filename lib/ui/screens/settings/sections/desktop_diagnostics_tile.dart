import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/l10n.dart';
import '../../../../services/auth/catalog_diagnostics.dart';
import '../../../../services/auth/playplay_desktop_auth_service.dart';
import '../../../../services/spotify_api_service.dart';
import '../../../../services/storage/auth_session_store.dart';

/// Shows request identities when the session and API services are available.
class DesktopDiagnosticsTile extends StatefulWidget {
  const DesktopDiagnosticsTile({super.key});

  @override
  State<DesktopDiagnosticsTile> createState() => _DesktopDiagnosticsTileState();
}

class _DesktopDiagnosticsTileState extends State<DesktopDiagnosticsTile> {
  bool _pending = false;
  bool _failed = false;

  Future<void> _probe(SpotifyApiService api) async {
    setState(() {
      _pending = true;
      _failed = false;
    });
    try {
      await api.checkPlaylistAccess();
    } catch (_) {
      _failed = true;
    } finally {
      if (mounted) setState(() => _pending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.read<PlayPlayDesktopAuthService?>();
    final api = context.read<SpotifyApiService?>();
    final store = context.read<AuthSessionStore?>();
    if (auth == null || api == null || store == null) {
      return const SizedBox.shrink();
    }
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final trace = api.diagnostics;
    return ListenableBuilder(
      listenable: Listenable.merge([trace.changes, auth.statusChanges]),
      builder: (context, _) {
        final now = DateTime.now().millisecondsSinceEpoch;
        String expiry(String value, int until) {
          if (value.isEmpty) return zh ? '未获取' : 'Missing';
          if (until <= now) return zh ? '待刷新' : 'Expired';
          return zh ? '有效期内' : 'Unexpired';
        }

        Widget row(
          String name,
          String value, {
          bool highlight = false,
        }) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Expanded(child: Text(name, style: theme.textTheme.bodyMedium)),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  value,
                  textAlign: TextAlign.end,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: highlight ? colors.primary : colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        );
        Widget result(String label, CatalogRequest kind) {
          final last = trace.last(kind);
          if (last == null) return row(label, '—');
          final channel = switch (last.identity) {
            CatalogIdentity.desktop => 'Desktop',
            CatalogIdentity.web => 'Web',
            CatalogIdentity.unverified => zh ? '未核实' : 'Unverified',
          };
          final code = last.status == null
              ? (zh ? '请求失败' : 'Failed')
              : 'HTTP ${last.status}';
          final time = last.time.toIso8601String().substring(11, 19);
          return row(
            label,
            '$channel · $code · $time',
            highlight:
                last.identity == CatalogIdentity.desktop && last.status == 200,
          );
        }

        final desktopSession = store.isDesktopSession;
        final grant = desktopSession || auth.hasWebGrant;
        final accessToken = desktopSession
            ? store.accessToken
            : store.playPlayAccessToken;
        final accessExpiry = desktopSession
            ? store.accessTokenExpiry
            : store.playPlayAccessExpiry;
        final clientToken = desktopSession
            ? store.clientToken
            : store.playPlayClientToken;
        final clientExpiry = desktopSession
            ? store.clientTokenExpiry
            : store.playPlayClientTokenExpiry;
        final canProbe =
            !_pending &&
            (desktopSession || auth.hasWebSession) &&
            store.username.isNotEmpty;
        return ExpansionTile(
          onExpansionChanged: (expanded) {
            if (expanded) setState(() {});
          },
          leading: const Icon(Icons.fact_check_outlined),
          title: Text(zh ? 'Desktop API 诊断' : 'Desktop API diagnostics'),
          subtitle: Text(
            desktopSession
                ? context.l10n.accountModeDesktop
                : auth.useForApi
                ? (zh ? 'Desktop · 已核对当前账号' : 'Desktop · Account verified')
                : (auth.hasWebSession ? 'Web' : (zh ? '未登录' : 'Signed out')),
          ),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            row(
              zh ? '登录模式' : 'Session mode',
              desktopSession
                  ? (zh ? 'Desktop API（无 Web 会话）' : 'Desktop API (no Web)')
                  : auth.hasWebSession
                  ? (zh ? 'Web 登录' : 'Web session')
                  : (zh ? '未登录' : 'Signed out'),
              highlight: desktopSession,
            ),
            if (!desktopSession)
              row(
                'Desktop OAuth',
                auth.hasWebGrant
                    ? (zh ? '已授权 · 账号一致' : 'Authorized · Account matched')
                    : (zh ? '未验证' : 'Not verified'),
                highlight: auth.hasWebGrant,
              ),
            if (grant) ...[
              row('Access token', expiry(accessToken, accessExpiry)),
              row('Client token', expiry(clientToken, clientExpiry)),
            ],
            const Divider(height: 20),
            result(zh ? '最近歌单请求' : 'Last playlist', CatalogRequest.playlist),
            result(zh ? '最近搜索请求' : 'Last search', CatalogRequest.search),
            result(zh ? '最近歌词请求' : 'Last lyrics', CatalogRequest.lyrics),
            const SizedBox(height: 10),
            Text(
              zh
                  ? '仅显示本次会话中可核实的 HTTP 请求。缓存命中和 Rust 直连查询不更新记录。'
                  : 'Only observed HTTP requests in this session are shown. Cache hits and direct Rust queries leave the record unchanged.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: canProbe ? () => _probe(api) : null,
              icon: const Icon(Icons.sync_rounded, size: 18),
              label: Text(
                _pending
                    ? (zh ? '检查中…' : 'Checking…')
                    : (zh ? '检查歌单接口（只读）' : 'Check playlist access (read only)'),
              ),
            ),
            if (_failed)
              Text(
                zh
                    ? '此次检查未完成，请核对上方时间和登录状态。'
                    : 'Check failed. Verify the timestamp and sign-in status.',
                style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
              ),
          ],
        );
      },
    );
  }
}
