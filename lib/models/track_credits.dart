/// Track credits ("Show credits"): contributors grouped by role + copyright
/// sources.
///
/// Group and role names are localized by Spotify according to the request's
/// Accept-Language (e.g. `作曲和作词`, `混音工程师`).
class TrackCredits {
  final String trackName;
  final List<CreditGroup> groups;

  /// Copyright / release sources (e.g. record labels).
  final List<String> sources;

  const TrackCredits({
    required this.trackName,
    this.groups = const [],
    this.sources = const [],
  });

  bool get isEmpty => groups.isEmpty && sources.isEmpty;
}

/// A role group (e.g. `表演者`, `制作兼工程`), kept in the order the API
/// returns.
class CreditGroup {
  final String name;
  final List<CreditPerson> people;

  const CreditGroup({required this.name, required this.people});
}

/// One contributor within a group; multiple roles of the same person in the
/// same group are merged into [roles].
class CreditPerson {
  final String name;
  final List<String> roles;

  /// The artist id when they have an artist page on Spotify (tappable),
  /// otherwise empty.
  final String artistId;

  const CreditPerson({
    required this.name,
    required this.roles,
    this.artistId = '',
  });

  bool get hasArtistPage => artistId.isNotEmpty;
}
