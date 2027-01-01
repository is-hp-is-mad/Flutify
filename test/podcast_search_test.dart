import 'package:flutify_app/models/catalog_page.dart';
import 'package:flutify_app/models/podcast.dart';
import 'package:flutify_app/providers/spotify_provider.dart';
import 'package:flutify_app/services/pathfinder/pathfinder_parsers.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes/controlled_search_api.dart';

void main() {
  test('PathfinderParsers.searchPage parses searchV2.podcasts', () {
    final page = PathfinderParsers.searchPage({
      'searchV2': {
        'tracksV2': {'items': [], 'totalCount': 0},
        'artists': {'items': [], 'totalCount': 0},
        'playlists': {'items': [], 'totalCount': 0},
        'podcasts': {
          'totalCount': 12,
          'items': [
            {
              '__typename': 'PodcastResponseWrapper',
              'data': {
                '__typename': 'Podcast',
                'uri': 'spotify:show:4cG7HUwyHBV6R6t3N5p3rF',
                'name': 'Case 63',
                'publisher': {'name': 'Spotify Studios'},
                'coverArt': {
                  'sources': [
                    {
                      'url': 'https://i.scdn.co/image/case63',
                      'width': 640,
                      'height': 640,
                    },
                  ],
                },
              },
            },
          ],
        },
      },
    });
    expect(page.podcasts.items, hasLength(1));
    final show = page.podcasts.items.first;
    expect(show.id, '4cG7HUwyHBV6R6t3N5p3rF');
    expect(show.uri, 'spotify:show:4cG7HUwyHBV6R6t3N5p3rF');
    expect(show.name, 'Case 63');
    expect(show.publisher, 'Spotify Studios');
    expect(show.coverUrl, 'https://i.scdn.co/image/case63');
    expect(page.podcasts.total, 12);
    expect(page.podcasts.nextOffset, 1);
  });

  test('PodcastShow.fromWebJson parses Web API show items', () {
    final show = PodcastShow.fromWebJson({
      'id': 'show123',
      'uri': 'spotify:show:show123',
      'name': 'Batman Unburied',
      'publisher': 'Spotify Studios',
      'description': 'An audio thriller',
      'images': [
        {'url': 'https://i.scdn.co/image/batman', 'width': 640, 'height': 640},
      ],
    });
    expect(show.id, 'show123');
    expect(show.uri, 'spotify:show:show123');
    expect(show.name, 'Batman Unburied');
    expect(show.publisher, 'Spotify Studios');
    expect(show.description, 'An audio thriller');
    expect(show.coverUrl, 'https://i.scdn.co/image/batman');
  });

  test(
    'SpotifyProvider searches and paginates podcasts independently',
    () async {
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService.init();
      final api = ControlledSearchApi(storage.auth);
      final provider = SpotifyProvider(api, storage.library);
      addTearDown(provider.dispose);

      provider.performSearch('Case 63');
      await Future<void>.delayed(const Duration(milliseconds: 350));
      api.requests.last.result.complete(
        const SearchPage(
          podcasts: CatalogPage(
            items: [
              PodcastShow(
                id: 'p1',
                uri: 'spotify:show:p1',
                name: 'Case 63',
                publisher: 'Spotify Studios',
              ),
            ],
            offset: 0,
            total: 2,
            nextOffset: 1,
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(provider.searchPodcasts.map((p) => p.id), ['p1']);
      expect(provider.searchHasMore(SearchResultType.podcasts), isTrue);

      final more = provider.loadMoreSearch(SearchResultType.podcasts);
      expect(api.requests.last.type, 'podcasts');
      expect(api.requests.last.offset, 1);
      api.requests.last.result.complete(
        const SearchPage(
          podcasts: CatalogPage(
            items: [
              PodcastShow(
                id: 'p2',
                uri: 'spotify:show:p2',
                name: 'Case 63: Enigma',
                publisher: 'Spotify Studios',
              ),
            ],
            offset: 1,
            total: 2,
          ),
        ),
      );
      await more;

      expect(provider.searchPodcasts.map((p) => p.id), ['p1', 'p2']);
      expect(provider.searchHasMore(SearchResultType.podcasts), isFalse);
    },
  );
}
