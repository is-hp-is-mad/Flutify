"""Temporary: makes a build that prints frame times and can be kept from
turning low performance mode on by itself."""
p = 'lib/core/platform/tv_performance.dart'
s = open(p).read()
s = s.replace('  bool get isWeak =>\n      lowRam ||', "  bool get isWeak =>\n      zzLow || !zzKeepFull && (lowRam ||").replace(
    '(!is64Bit && memoryMb < 2600);', '(!is64Bit && memoryMb < 2600));')
s = s.replace('if (kDebugMode || isLow) return;', 'if (kDebugMode || isLow || zzKeepFull) return;')
s += '''
bool zzKeepFull = false;
bool zzLow = false;
final List<int> _b = [], _r = [];
void zzFrames(List<String> args) {
  zzKeepFull = args.contains('--zz-full');
  zzLow = args.contains('--zz-low');
  SchedulerBinding.instance.addTimingsCallback((t) {
    for (final f in t) {
      _b.add(f.buildDuration.inMicroseconds);
      _r.add(f.rasterDuration.inMicroseconds);
    }
  });
  Timer.periodic(const Duration(seconds: 1), (_) {
    if (_b.isEmpty) return;
    final n = _b.length;
    _b.sort();
    _r.sort();
    String at(List<int> l, double q) =>
        (l[(l.length * q).floor().clamp(0, l.length - 1)] / 1000)
            .toStringAsFixed(1);
    final slow = _r.where((v) => v > 33000).length;
    print('ZZFRAMES n=$n low=${TvPerformance.isLow} '
        'build50=${at(_b, .5)} build95=${at(_b, .95)} '
        'raster50=${at(_r, .5)} raster95=${at(_r, .95)} slow=$slow');
    _b.clear();
    _r.clear();
  });
}
'''
open(p, 'w').write(s)
p = 'lib/main.dart'
s = open(p).read()
s = s.replace('  installFileLog();\n', '  installFileLog();\n  zzFrames(args);\n', 1)
if 'tv_performance.dart' not in s:
    s = "import 'core/platform/tv_performance.dart';\n" + s
open(p, 'w').write(s)


def patch(p, *pairs):
    s = open(p).read()
    for a, b in pairs:
        assert a in s, (p, a)
        s = s.replace(a, b)
    open(p, 'w').write(s)


p = 'lib/core/platform/tv_performance.dart'
patch(p, ('bool zzLow = false;', 'bool zzLow = false;\nbool zzImg = false;\nbool zzFlat = false;\nbool zzStill = false;\nbool zzPower = false;'),
      ("  zzLow = args", "  zzImg = args.contains('--zz-img');\n  zzFlat = args.contains('--zz-flat');\n  zzStill = args.contains('--zz-still');\n  zzPower = args.contains('--zz-power');\n  zzLow = args"))
patch('lib/ui/widgets/cover_image.dart', ('TvPerformance.isLow', '(TvPerformance.isLow || zzImg)'))
patch('lib/ui/tv/tv_screen.dart', ('widget.even || TvPerformance.isLow', 'widget.even || TvPerformance.isLow || zzFlat'))
patch('lib/ui/flutify_material_app.dart', ('appearance.lowPerformance ||', 'appearance.lowPerformance || zzStill ||'),
      ("import '../core/platform/tv_mode.dart';", "import '../core/platform/tv_mode.dart';\nimport '../core/platform/tv_performance.dart';"))
patch('lib/providers/appearance_provider.dart', ('powerSaving: low,', 'powerSaving: low || zzPower,'), ('reduceMotion: low ||', 'reduceMotion: low || zzStill ||'))
