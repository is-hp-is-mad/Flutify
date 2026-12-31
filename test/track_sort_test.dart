import 'package:flutify_app/l10n/added_date_format.dart';
import 'package:flutify_app/l10n/app_localizations.dart';
import 'package:flutify_app/models/album.dart';
import 'package:flutify_app/models/artist.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/ui/widgets/track_table/track_sort.dart';
import 'package:flutify_app/ui/widgets/track_table/track_table_columns.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

SpotifyTrack _t(
  String name, {
  String artist = 'A',
  String album = 'X',
  int ms = 1000,
  int disc = 0,
  int trackNum = 0,
  DateTime? added,
}) => SpotifyTrack(
  id: name,
  name: name,
  artists: [SpotifyArtist(id: artist, name: artist)],
  album: SpotifyAlbum(id: album, name: album),
  durationMs: ms,
  discNumber: disc,
  trackNumber: trackNum,
  addedAt: added,
);

void main() {
  group('TrackSort', () {
    final tracks = [
      _t(
        'charlie',
        artist: 'Zed',
        album: 'b',
        ms: 300,
        added: DateTime(2026, 1, 2),
      ),
      _t('Alpha', artist: 'yan', album: 'C', ms: 100),
      _t(
        'bravo',
        artist: 'Xu',
        album: 'a',
        ms: 300,
        added: DateTime(2026, 3, 1),
      ),
    ];
    List<String> names(List<SpotifyTrack> list) =>
        list.map((t) => t.name).toList();

    test('custom keeps the playlist order (same list instance)', () {
      expect(identical(TrackSort.custom.apply(tracks), tracks), isTrue);
    });

    test('text columns ignore case; equal keys keep their original order', () {
      expect(names(const TrackSort(TrackSortKey.title).apply(tracks)), [
        'Alpha',
        'bravo',
        'charlie',
      ]);
      expect(names(const TrackSort(TrackSortKey.album).apply(tracks)), [
        'bravo',
        'charlie',
        'Alpha',
      ]);
      expect(names(const TrackSort(TrackSortKey.duration).apply(tracks)), [
        'Alpha',
        'charlie',
        'bravo',
      ]);
      expect(
        names(
          const TrackSort(
            TrackSortKey.duration,
            descending: true,
          ).apply(tracks),
        ),
        ['charlie', 'bravo', 'Alpha'],
      );
    });

    test('date added: newest first, tracks without a date always last', () {
      final initial = TrackSort.initial(TrackSortKey.addedAt);
      expect(initial.descending, isTrue);
      expect(names(initial.apply(tracks)), ['bravo', 'charlie', 'Alpha']);
      expect(names(TrackSort(TrackSortKey.addedAt).apply(tracks)), [
        'charlie',
        'bravo',
        'Alpha',
      ]);
    });

    test('encode / decode round-trip; bad data falls back to custom', () {
      for (final key in TrackSortKey.values) {
        if (key == TrackSortKey.custom) continue;
        for (final descending in const [false, true]) {
          final sort = TrackSort(key, descending: descending);
          expect(TrackSort.decode(sort.encode()), sort);
        }
      }
      expect(TrackSort.custom.encode(), isNull);
      expect(TrackSort.decode(null), TrackSort.custom);
      expect(TrackSort.decode(''), TrackSort.custom);
      expect(TrackSort.decode('bogus'), TrackSort.custom);
      expect(TrackSort.decode('custom'), TrackSort.custom);
      expect(
        TrackSort.decode('title:whatever'),
        const TrackSort(TrackSortKey.title),
      );
    });

    test('header taps cycle natural → reversed → custom', () {
      var sort = TrackSort.custom.tap(TrackSortKey.title);
      expect(sort, const TrackSort(TrackSortKey.title));
      sort = sort.tap(TrackSortKey.title);
      expect(sort, const TrackSort(TrackSortKey.title, descending: true));
      expect(sort.tap(TrackSortKey.title), TrackSort.custom);
      // Switching columns: start from the new column's natural direction
      expect(
        sort.tap(TrackSortKey.addedAt),
        const TrackSort(TrackSortKey.addedAt, descending: true),
      );
    });

    test('filter matches title, artist or album, case-insensitively', () {
      expect(names(TrackSort.filter(tracks, '  ALP ')), ['Alpha']);
      expect(names(TrackSort.filter(tracks, 'zed')), ['charlie']);
      expect(names(TrackSort.filter(tracks, 'c')), [
        'charlie',
        'Alpha',
      ]); // Album C
      expect(identical(TrackSort.filter(tracks, ' '), tracks), isTrue);
    });

    test(
      'artist / album / addedAt break ties by album, disc, track number',
      () {
        final sameArtist = [
          _t('d2t1', artist: 'Jay', album: 'A', disc: 2, trackNum: 1),
          _t('d1t3', artist: 'Jay', album: 'A', disc: 1, trackNum: 3),
          _t('d1t1', artist: 'Jay', album: 'A', disc: 1, trackNum: 1),
          _t('b1', artist: 'Jay', album: 'B', disc: 1, trackNum: 1),
        ];
        expect(names(const TrackSort(TrackSortKey.artist).apply(sameArtist)), [
          'd1t1',
          'd1t3',
          'd2t1',
          'b1',
        ]);
        expect(
          names(
            const TrackSort(
              TrackSortKey.artist,
              descending: true,
            ).apply(sameArtist),
          ),
          ['d1t1', 'd1t3', 'd2t1', 'b1'],
        );
      },
    );

    test('Chinese titles sort by pinyin rather than raw UTF-16 code units', () {
      final cn = [_t('周杰伦'), _t('啊'), _t('北京')];
      expect(names(const TrackSort(TrackSortKey.title).apply(cn)), [
        '啊',
        '北京',
        '周杰伦',
      ]);
    });

    test('fromSpotifyCriteria round-trips all official criteria strings', () {
      for (final key in TrackSortKey.values) {
        if (key == TrackSortKey.custom) continue;
        for (final descending in const [false, true]) {
          final sort = TrackSort(key, descending: descending);
          expect(
            TrackSort.fromSpotifyCriteria(sort.spotifySortingCriteria),
            sort,
          );
        }
      }
      expect(TrackSort.fromSpotifyCriteria(''), isNull);
      expect(TrackSort.fromSpotifyCriteria('unknown_field'), isNull);
    });
  });

  group('TrackTableColumns', () {
    test('columns collapse right-to-left as the content narrows', () {
      final wide = TrackTableColumns.forWidth(
        1000,
        compact: false,
        hasAddedAt: true,
      );
      expect((wide.album, wide.addedAt, wide.artist), (true, true, false));
      final mid = TrackTableColumns.forWidth(
        700,
        compact: false,
        hasAddedAt: true,
      );
      expect((mid.album, mid.addedAt), (true, false));
      final narrow = TrackTableColumns.forWidth(
        600,
        compact: true,
        hasAddedAt: true,
      );
      expect(
        (narrow.album, narrow.addedAt, narrow.artist),
        (false, false, true),
      );
      expect(
        TrackTableColumns.forWidth(
          1000,
          compact: false,
          hasAddedAt: false,
        ).addedAt,
        isFalse,
      );
    });
  });

  group('AddedDateFormat', () {
    final zh = lookupAppLocalizations(const Locale('zh'));
    final en = lookupAppLocalizations(const Locale('en'));
    final now = DateTime(2026, 10, 1, 9);

    // In the app this is loaded by the Material localizations delegate; pure
    // unit tests must load the date format data manually
    setUpAll(initializeDateFormatting);

    test('relative within a month, then a full date', () {
      expect(
        AddedDateFormat.format(zh, DateTime(2026, 10, 1, 0, 5), now: now),
        '今日',
      );
      // Added last night: counts as 1 day ago by calendar day
      expect(
        AddedDateFormat.format(zh, DateTime(2026, 9, 30, 23), now: now),
        '1 天前',
      );
      expect(
        AddedDateFormat.format(en, DateTime(2026, 9, 28), now: now),
        '3 days ago',
      );
      expect(
        AddedDateFormat.format(en, DateTime(2026, 9, 24), now: now),
        '1 week ago',
      );
      expect(
        AddedDateFormat.format(zh, DateTime(2026, 9, 10), now: now),
        '3 周前',
      );
      expect(
        AddedDateFormat.format(en, DateTime(2025, 9, 1), now: now),
        'Sep 1, 2025',
      );
      expect(
        AddedDateFormat.format(zh, DateTime(2025, 9, 1), now: now),
        '2025年9月1日',
      );
    });
  });
}
