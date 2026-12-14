import '../../models/track_credits.dart';

/// `queryTrackCreditsGroupedModal` response → [TrackCredits].
///
/// The response is a flat "person × role" list
/// (`creditsTrait.contributors.items`, each with roleGroup / role / name /
/// uri); this groups by roleGroup (keeping first-seen order) and merges
/// multiple roles of the same person within a group (e.g. "composer,
/// lyricist").
class CreditsParser {
  CreditsParser._();

  static TrackCredits? parse(Map<String, dynamic> data) {
    // PathfinderClient.query already unwraps the outer data, so the inner field
    // is passed directly; calls that keep the outer data are still supported.
    final track = data['trackUnion'] ?? (data['data'] as Map?)?['trackUnion'];
    if (track is! Map) return null;
    final trait = track['creditsTrait'];
    final items = _items(trait, 'contributors');

    // Group name → (person key → person being merged); LinkedHashMap keeps
    // order
    final groups = <String, Map<String, _PersonBuilder>>{};
    if (items is List) {
      for (final item in items.whereType<Map>()) {
        final name = (item['name'] as String? ?? '').trim();
        if (name.isEmpty) continue;
        final group = ((item['roleGroup'] as Map?)?['name'] as String? ?? '')
            .trim();
        final role = (item['role'] as String? ?? '').trim();
        final uri = item['uri'] as String? ?? '';
        final artistId = uri.startsWith('spotify:artist:')
            ? uri.substring('spotify:artist:'.length)
            : '';

        final people = groups.putIfAbsent(group, () => {});
        final person = people.putIfAbsent(
          artistId.isNotEmpty ? artistId : name,
          () => _PersonBuilder(name, artistId),
        );
        if (role.isNotEmpty && !person.roles.contains(role)) {
          person.roles.add(role);
        }
      }
    }

    final sourceItems = _items(trait, 'sources');
    return TrackCredits(
      trackName: track['name'] as String? ?? '',
      groups: [
        for (final entry in groups.entries)
          CreditGroup(
            name: entry.key,
            people: [for (final p in entry.value.values) p.build()],
          ),
      ],
      sources: [
        if (sourceItems is List)
          for (final s in sourceItems.whereType<Map>())
            if ((s['name'] as String? ?? '').trim().isNotEmpty)
              (s['name'] as String).trim(),
      ],
    );
  }

  /// `creditsTrait.<field>.items`; null if the structure doesn't match.
  static Object? _items(Object? trait, String field) {
    if (trait is! Map) return null;
    final section = trait[field];
    return section is Map ? section['items'] : null;
  }
}

class _PersonBuilder {
  final String name;
  final String artistId;
  final List<String> roles = [];

  _PersonBuilder(this.name, this.artistId);

  CreditPerson build() => CreditPerson(
    name: name,
    roles: List.unmodifiable(roles),
    artistId: artistId,
  );
}
