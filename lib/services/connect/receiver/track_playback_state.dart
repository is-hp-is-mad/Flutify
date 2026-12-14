/// State machine model for the track-playback protocol (the same one used by
/// the Web Player / harmony SDK).
///
/// The server sends the whole state machine via `replace_state` on
/// `hm://track-playback/v1/command`:
/// - [TpStateMachine.tracks]: a number of tracks before and after (metadata +
///   audio file ids);
/// - [TpStateMachine.states]: a number of "playback states", each pointing to
///   a track, with a transition table (which state next / previous /
///   auto-advance after finishing go to);
/// - [TpStateRef]: which state is current and whether it is paused.
/// The receiver switches states locally via the transition table and reports
/// with `PUT …/devices/{id}/state`.
library;

/// Reference to a state in the state machine (`state_ref` in commands / a
/// target in the transition table).
class TpStateRef {
  final int stateIndex;
  final bool paused;

  const TpStateRef(this.stateIndex, {required this.paused});

  static TpStateRef? fromJson(Object? json) {
    if (json is! Map) return null;
    final index = json['state_index'];
    if (index is! int) return null;
    return TpStateRef(index, paused: json['paused'] == true);
  }
}

/// A track in the state machine.
class TpTrack {
  final String uri;
  final String name;
  final String albumName;
  final String albumUri;
  final List<({String name, String uri})> artists;
  final int durationMs;
  final bool explicit;
  final bool isAdvertisement;

  /// Covers, from largest to smallest.
  final List<String> imageUrls;

  const TpTrack({
    required this.uri,
    required this.name,
    this.albumName = '',
    this.albumUri = '',
    this.artists = const [],
    this.durationMs = 0,
    this.explicit = false,
    this.isAdvertisement = false,
    this.imageUrls = const [],
  });

  factory TpTrack.fromJson(Map<String, dynamic> json) {
    final meta =
        (json['metadata'] as Map?)?.cast<String, dynamic>() ?? const {};
    final images = [
      for (final i in (meta['images'] as List? ?? const []))
        if (i is Map && i['url'] is String)
          (
            url: i['url'] as String,
            w:
                (i['width'] as num?)?.toInt() ??
                _inferredImageWidth(i['url'] as String, i['size']),
          ),
    ]..sort((a, b) => b.w.compareTo(a.w));
    return TpTrack(
      uri: meta['uri'] as String? ?? '',
      name: meta['name'] as String? ?? '',
      albumName: meta['group_name'] as String? ?? '',
      albumUri: meta['group_uri'] as String? ?? '',
      artists: [
        for (final a in (meta['authors'] as List? ?? const []))
          if (a is Map)
            (name: a['name'] as String? ?? '', uri: a['uri'] as String? ?? ''),
      ],
      durationMs: (meta['duration'] as num?)?.toInt() ?? 0,
      explicit: meta['is_explicit'] == true,
      isAdvertisement:
          meta['is_advertisement'] == true ||
          meta['is_advertisement'] == 'true' ||
          (meta['uri'] as String? ?? '').startsWith('spotify:ad:'),
      imageUrls: [for (final i in images) i.url],
    );
  }

  static int _inferredImageWidth(String url, Object? sizeLabel) {
    switch (sizeLabel) {
      case 'XLARGE':
      case 'xlarge':
        return 640;
      case 'LARGE':
      case 'large':
      case 'DEFAULT':
      case 'default':
        return 300;
      case 'SMALL':
      case 'small':
        return 64;
    }
    if (url.contains('ab67616d0000b273')) return 640;
    if (url.contains('ab67616d00001e02')) return 300;
    if (url.contains('ab67616d00004851')) return 64;
    return 0;
  }
}

/// A state in the state machine.
class TpState {
  final String stateId;
  final int track;
  final bool disallowSeeking;
  final TpStateRef? skipNext;
  final TpStateRef? skipPrev;
  final TpStateRef? advance;

  const TpState({
    required this.stateId,
    required this.track,
    this.disallowSeeking = false,
    this.skipNext,
    this.skipPrev,
    this.advance,
  });

  factory TpState.fromJson(Map<String, dynamic> json) {
    final t = (json['transitions'] as Map?) ?? const {};
    return TpState(
      stateId: json['state_id'] as String? ?? '',
      track: (json['track'] as num?)?.toInt() ?? 0,
      disallowSeeking: json['disallow_seeking'] == true,
      skipNext: TpStateRef.fromJson(t['skip_next']),
      skipPrev: TpStateRef.fromJson(t['skip_prev']),
      advance: TpStateRef.fromJson(t['advance']),
    );
  }
}

/// Playback options (the state machine's `attributes.options`): shuffle /
/// repeat list / repeat one.
class TpOptions {
  // null means the server didn't send this option; it must not override the
  // local setting as "off".
  final bool? shuffle;
  final bool? repeatContext;
  final bool? repeatTrack;

  const TpOptions({this.shuffle, this.repeatContext, this.repeatTrack});

  factory TpOptions.fromJson(Object? json) {
    if (json is! Map) return const TpOptions();
    return TpOptions(
      shuffle: json['shuffling_context'] as bool?,
      repeatContext: json['repeating_context'] as bool?,
      repeatTrack: json['repeating_track'] as bool?,
    );
  }
}

class TpStateMachine {
  final String id;
  final List<TpTrack> tracks;
  final List<TpState> states;
  final TpOptions options;

  const TpStateMachine({
    required this.id,
    required this.tracks,
    required this.states,
    this.options = const TpOptions(),
  });

  static TpStateMachine? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['state_machine_id'];
    if (id is! String || id.isEmpty) return null;
    return TpStateMachine(
      id: id,
      options: TpOptions.fromJson((json['attributes'] as Map?)?['options']),
      tracks: [
        for (final t in (json['tracks'] as List? ?? const []))
          if (t is Map) TpTrack.fromJson(t.cast<String, dynamic>()),
      ],
      states: [
        for (final s in (json['states'] as List? ?? const []))
          if (s is Map) TpState.fromJson(s.cast<String, dynamic>()),
      ],
    );
  }

  TpState? state(int index) =>
      index >= 0 && index < states.length ? states[index] : null;

  TpTrack? trackOf(TpState state) =>
      state.track >= 0 && state.track < tracks.length
      ? tracks[state.track]
      : null;

  /// The play order from [index] following auto-advance (including itself, at
  /// most [limit] entries, stopping at a cycle).
  List<int> advanceChain(int index, {int limit = 50}) {
    final out = <int>[];
    var cur = state(index);
    var i = index;
    while (cur != null && out.length < limit && !out.contains(i)) {
      out.add(i);
      // With repeat-one, advance points back to itself, but a manual "next"
      // still needs to show the following tracks.
      final next = cur.advance == null || cur.advance?.stateIndex == i
          ? cur.skipNext
          : cur.advance;
      if (next == null) break;
      i = next.stateIndex;
      cur = state(i);
    }
    return out;
  }

  /// Ads don't go into the player or the visible queue, but keep their
  /// original state indexes for server sync.
  List<int> playableChain(int index) => [
    for (final i in advanceChain(index))
      if (trackOf(states[i]) case final track?)
        if (!track.isAdvertisement) i,
  ];

  /// Only skips over ads; must not skip past normal songs to match an
  /// arbitrary queue item.
  int? playableState(int index, {bool backwards = false}) {
    final visited = <int>{};
    var i = index;
    while (visited.add(i)) {
      final current = state(i);
      if (current == null) return null;
      final track = trackOf(current);
      if (track == null) return null;
      if (!track.isAdvertisement) return i;
      final next = backwards
          ? current.skipPrev
          : current.advance == null || current.advance?.stateIndex == i
          ? current.skipNext
          : current.advance;
      if (next == null) return null;
      i = next.stateIndex;
    }
    return null;
  }
}

/// The `replace_state` command.
class TpReplaceState {
  final TpStateMachine machine;
  final TpStateRef ref;

  /// Start position (ms); empty means from the beginning.
  final int? seekTo;

  const TpReplaceState(this.machine, this.ref, this.seekTo);

  static TpReplaceState? fromJson(Map<String, dynamic> json) {
    final machine = TpStateMachine.fromJson(json['state_machine']);
    final ref = TpStateRef.fromJson(json['state_ref']);
    if (machine == null ||
        ref == null ||
        machine.state(ref.stateIndex) == null) {
      return null;
    }
    return TpReplaceState(machine, ref, (json['seek_to'] as num?)?.toInt());
  }
}
