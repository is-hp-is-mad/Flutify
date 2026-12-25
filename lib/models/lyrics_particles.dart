/// How many light specks rise from the word being sung.
enum LyricsParticles {
  off(0),
  few(12),
  medium(26),
  many(46);

  /// Specks for each second of singing.
  final int perSecond;

  const LyricsParticles(this.perSecond);
}
