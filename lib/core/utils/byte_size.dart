/// Human-readable byte counts (cache usage on the settings page).
///
/// Rules: base 1024; < 1 MB shows KB (rounded), < 1 GB shows MB (rounded),
/// otherwise GB (one decimal, omitted for whole numbers).
/// Units are KB / MB / GB, shared by the Chinese and English UIs.
class ByteSize {
  ByteSize._();

  static const int kb = 1024;
  static const int mb = 1024 * kb;
  static const int gb = 1024 * mb;

  static String format(int bytes) {
    if (bytes < mb) return '${(bytes / kb).round()} KB';
    if (bytes < gb) return '${(bytes / mb).round()} MB';
    final value = bytes / gb;
    final text = value == value.roundToDouble()
        ? value.toStringAsFixed(0)
        : value.toStringAsFixed(1);
    return '$text GB';
  }
}
