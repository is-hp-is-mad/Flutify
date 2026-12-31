import 'package:flutify_app/models/category.dart';
import 'package:flutify_app/models/home_feed.dart';
import 'package:flutify_app/providers/spotify_provider.dart';
import 'package:flutify_app/services/spotify_api_service.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes/controlled_home_api.dart';
import 'fixtures/sample_home.dart';

class _CategoryFailureApi extends ControlledHomeApi {
  _CategoryFailureApi(super.storage);

  @override
  Future<List<SpotifyCategory>> getCategories() async =>
      throw const SpotifyDataException('Bearer DUMMY_CATEGORY_TOKEN', 403);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ControlledHomeApi api;
  late SpotifyProvider provider;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.init();
    api = ControlledHomeApi(storage.auth);
    provider = SpotifyProvider(api, storage.library);
    api.requests.single.result.complete(SampleHome.feed);
    await Future<void>.delayed(Duration.zero);
  });
  tearDown(() => provider.dispose());

  test('category failure cannot mask a successful empty feed', () async {
    final storage = await StorageService.init();
    final extra = _CategoryFailureApi(storage.auth);
    final subject = SpotifyProvider(extra, storage.library);
    addTearDown(subject.dispose);
    await Future<void>.delayed(Duration.zero);
    extra.requests.single.result.complete(HomeFeed.empty);
    await Future<void>.delayed(Duration.zero);
    expect(subject.isLoadingHome, isFalse);
    expect(subject.homeError, isNull);
  });

  test(
    'refresh keeps facet, coalesces requests and preserves data on failure',
    () async {
      final select = provider.selectHomeFacet('music');
      api.requests.last.result.complete(SampleHome.feed);
      await select;
      final refresh = provider.refreshHome();
      expect(provider.refreshHome(), same(refresh));
      expect(api.requests, hasLength(3));
      expect(api.requests.last.facet, 'music');
      expect(api.userRequests, 1);
      expect(provider.isLoadingFeed, isTrue);
      expect(provider.home, same(SampleHome.feed));
      final logs = <String>[];
      final origDebugPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) logs.add(message);
      };
      try {
        api.requests.last.result.completeError(
          const SpotifyDataException('Bearer DUMMY_TOKEN sp_dc=secret', 503),
        );
        await refresh;
      } finally {
        debugPrint = origDebugPrint;
      }
      expect(provider.home, same(SampleHome.feed));
      expect(provider.homeError?.status, 503);
      expect(logs.join(), contains('[home] refresh failed'));
      expect(logs.join(), contains('HTTP 503'));
      expect(logs.join(), isNot(contains('DUMMY_TOKEN')));
      expect(logs.join(), isNot(contains('secret')));
      expect(provider.isLoadingFeed, isFalse);
      final retry = provider.refreshHome();
      api.requests.last.result.complete(HomeFeed.empty);
      await retry;
      expect(provider.home, same(HomeFeed.empty));
      expect(provider.homeError, isNull);
    },
  );

  test(
    'late refresh success or failure cannot overwrite a new facet',
    () async {
      for (final fails in [false, true]) {
        final refresh = provider.refreshHome();
        final old = api.requests.last.result;
        final change = provider.selectHomeFacet(fails ? 'podcast' : 'music');
        api.requests.last.result.complete(SampleHome.feed);
        await change;
        if (fails) {
          old.completeError(StateError('stale failure'));
        } else {
          old.complete(HomeFeed.empty);
        }
        await refresh;
        expect(provider.home, same(SampleHome.feed));
        expect(provider.homeError, isNull);
        expect(provider.isLoadingFeed, isFalse);
      }
    },
  );

  test(
    'initial load error arriving after refresh cannot overwrite it',
    () async {
      final initial = provider.loadInitialData();
      final old = api.requests.last.result;
      final refresh = provider.refreshHome();
      api.requests.last.result.complete(SampleHome.feed);
      await refresh;
      old.completeError(StateError('old login response'));
      await initial;
      expect(provider.home, same(SampleHome.feed));
      expect(provider.homeError, isNull);
      expect(provider.isLoadingFeed, isFalse);
    },
  );

  test('refresh completion after dispose does not notify', () async {
    final disposed = SpotifyProvider(
      api,
      (await StorageService.init()).library,
    );
    api.requests.last.result.complete(HomeFeed.empty);
    await Future<void>.delayed(Duration.zero);
    final refresh = disposed.refreshHome();
    var notifications = 0;
    disposed.addListener(() => notifications++);
    disposed.dispose();
    api.requests.last.result.complete(HomeFeed.empty);
    await refresh;
    expect(notifications, 0);
  });
}
