import 'package:flutify_app/models/app_command.dart';
import 'package:flutify_app/models/app_preferences.dart';
import 'package:flutify_app/models/playback_context.dart';
import 'package:flutify_app/services/platform_features/icon_menu.dart';
import 'package:flutify_app/services/storage/key_value_store.dart';
import 'package:flutify_app/services/storage/preferences_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('flutify/icon_menu');
  const commands = {
    AppCommand.toggle: '播放/暂停',
    AppCommand.next: '下一首',
    AppCommand.previous: '上一首',
  };
  // Base62 ids decode to 128 bits, so the first character stays small
  String id(int n) => '1${n.toString().padLeft(21, '0')}';
  PlaybackContext playlist(int n) =>
      PlaybackContext.playlist('歌单 $n', uri: 'spotify:playlist:${id(n)}');

  late List<Map<Object?, Object?>> updates;
  late PreferencesStore store;
  late List<String> removed;

  setUp(() {
    updates = [];
    removed = [];
    store = PreferencesStore(MemoryKeyValueStore());
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          updates.add(call.arguments as Map<Object?, Object?>);
          return removed;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  IconMenu menu({String account = 'me', bool enabled = true}) => IconMenu(store)
    ..configure(
      enabled: enabled,
      account: account,
      commands: commands,
      recentTitle: '最近播放',
    );

  List<String> labelsOf(Map<Object?, Object?> update) => [
    for (final e in update['recents']! as List) (e as Map)['label'] as String,
  ];

  test('命令和最近播放的歌单、专辑、艺人，最新的在前，不重复', () {
    final m = menu();
    m.onPlaybackContext(playlist(1));
    m.onPlaybackContext(
      PlaybackContext.album('专辑', uri: 'spotify:album:${id(2)}'),
    );
    m.onPlaybackContext(const PlaybackContext.search('词'));
    m.onPlaybackContext(playlist(1));
    expect(labelsOf(updates.last), ['歌单 1', '专辑']);
    expect(
      [for (final c in updates.last['commands']! as List) (c as Map)['uri']],
      ['flutify:toggle', 'flutify:next', 'flutify:previous'],
    );
  });

  test('没有变化不重复下发，最多保留 ${IconMenu.maxRecents} 个', () {
    final m = menu();
    for (var i = 0; i < 12; i++) {
      m.onPlaybackContext(playlist(i));
    }
    expect(m.recents, hasLength(IconMenu.maxRecents));
    final count = updates.length;
    m.onPlaybackContext(playlist(11));
    m.configure(
      enabled: true,
      account: 'me',
      commands: commands,
      recentTitle: '最近播放',
    );
    expect(updates, hasLength(count));
  });

  test('重启后还在，换帐号就不显示上一个人的', () {
    menu().onPlaybackContext(playlist(1));
    expect(menu().recents.single.label, '歌单 1');
    expect(menu(account: 'other').recents, isEmpty);
  });

  test('退出登录或关掉开关会清空已存的记录', () {
    final m = menu()..onPlaybackContext(playlist(1));
    m.configure(
      enabled: true,
      account: null,
      commands: commands,
      recentTitle: '最近播放',
    );
    expect(store.iconMenuRecentsJson, isEmpty);
    expect(labelsOf(updates.last), isEmpty);
    m.configure(
      enabled: false,
      account: 'me',
      commands: commands,
      recentTitle: '最近播放',
    );
    expect(updates.last['enabled'], isFalse);
    expect(updates.last['commands'], isEmpty);
  });

  test('还没拿到帐号名时不显示，也不清掉已存的记录', () {
    menu().onPlaybackContext(playlist(1));
    final m = menu(account: '');
    expect(m.recents, isEmpty);
    m.configure(
      enabled: true,
      account: 'me',
      commands: commands,
      recentTitle: '最近播放',
    );
    expect(m.recents.single.label, '歌单 1');
  });

  test('用户在系统里移除的条目不再放回去，重新播放才回来', () async {
    final m = menu()
      ..onPlaybackContext(playlist(1))
      ..onPlaybackContext(playlist(2));
    await pumpEventQueue();
    removed = ['spotify:playlist:${id(1)}'];
    m.onPlaybackContext(playlist(3));
    await pumpEventQueue();
    removed = [];
    expect([for (final r in m.recents) r.label], ['歌单 3', '歌单 2']);
    m.onPlaybackContext(playlist(1));
    expect(labelsOf(updates.last), ['歌单 1', '歌单 3', '歌单 2']);
  });

  test('存储内容损坏时当作没有', () async {
    await store.setIconMenuRecentsJson('{"account":"me","items":3}');
    expect(menu().recents, isEmpty);
  });

  test('命令能认出来，别的链接不算命令', () {
    for (final c in AppCommand.values) {
      expect(AppCommand.parse(c.uri), c);
    }
    expect(AppCommand.parse('flutify:format-disk'), isNull);
    expect(AppCommand.parse('spotify:track:${id(1)}'), isNull);
  });

  test('平台特性开关能存能取，坏数据用默认值', () {
    const prefs = AppPreferences(
      platformFeatures: PlatformFeatures(iconMenu: false, menuBarPlayer: true),
    );
    expect(AppPreferences.decode(prefs.encode()), prefs);
    expect(
      PlatformFeatures.fromJson({'iconMenu': 'no'}),
      PlatformFeatures.defaults,
    );
  });
}
