/// How many light specks rise from the word being sung.
enum LyricsParticles {
  off(0),
  few(7),
  medium(15),
  many(28);

  /// Specks for each second of singing.
  final int perSecond;

  const LyricsParticles(this.perSecond);
}
