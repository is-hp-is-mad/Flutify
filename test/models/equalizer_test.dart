import 'package:flutify_app/models/app_preferences.dart';
import 'package:flutify_app/models/equalizer.dart';
import 'package:flutify_app/services/audio_player_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('默认关闭；开着但没有调整时也不经过均衡器', () {
    expect(Equalizer.defaults.curve, isNull);
    expect(const Equalizer(enabled: true).curve, isNull);
    expect(const Equalizer(preset: EqualizerPreset.rock).curve, isNull);
  });

  test('每个预设都有十个频段，并先降够音量，不会削顶', () {
    for (final preset in EqualizerPreset.values) {
      final equalizer = Equalizer(enabled: true, preset: preset);
      expect(equalizer.gains, hasLength(Equalizer.frequencies.length));
      final curve = equalizer.curve;
      if (curve == null) continue;
      expect(curve.preamp, lessThanOrEqualTo(0));
      for (var f = 20.0; f < 20000; f *= 1.03) {
        expect(
          Equalizer.response(curve.gains, f) + curve.preamp,
          lessThan(0.05),
          reason: '$preset $f',
        );
      }
    }
    expect(
      const Equalizer(
        enabled: true,
        preset: EqualizerPreset.bassReducer,
      ).curve!.preamp,
      0,
      reason: '只减不增时不用降音量',
    );
  });

  test('单个频段的响应就是它的增益，离得远的不受影响', () {
    const gains = [0.0, 0.0, 0.0, 0.0, 0.0, 6.0, 0.0, 0.0, 0.0, 0.0];
    expect(Equalizer.response(gains, 1000), closeTo(6, 0.01));
    expect(Equalizer.response(gains, 60), closeTo(0, 0.1));
  });

  test('动一个频段从正在听的曲线开始，换成自定义；预设之间切换不丢自定义', () {
    const rock = Equalizer(enabled: true, preset: EqualizerPreset.rock);
    final moved = rock.withBand(5, 99);
    expect(moved.preset, EqualizerPreset.custom);
    expect(moved.gains[5], Equalizer.maxGain);
    expect(moved.gains[0], EqualizerPreset.rock.gains![0]);
    final back = moved
        .copyWith(preset: EqualizerPreset.jazz)
        .copyWith(preset: EqualizerPreset.custom);
    expect(back, moved);
  });

  test('随偏好保存；缺失或坏掉的字段用默认值', () {
    final saved = AppPreferences.defaults.copyWith(
      equalizer: const Equalizer(enabled: true).withBand(3, -4.5),
    );
    expect(AppPreferences.decode(saved.encode()).equalizer, saved.equalizer);
    expect(Equalizer.fromJson(null), Equalizer.defaults);
    expect(
      Equalizer.fromJson({
        'enabled': 'yes',
        'preset': 'nope',
        'custom': [1, 2],
      }),
      Equalizer.defaults,
    );
    expect(
      Equalizer.fromJson({'custom': List.filled(10, 40)}).custom,
      List.filled(10, Equalizer.maxGain),
    );
  });

  test('libmpv 滤镜：先降音量，再逐个频段，没动的频段不写', () {
    expect(AudioPlayerService.mpvFilter(null), isEmpty);
    expect(
      AudioPlayerService.mpvFilter(
        const EqualizerCurve(
          gains: [6, 0, 0, 0, 0, -12, 0, 0, 0, 0],
          preamp: -6.05,
        ),
      ),
      'lavfi=[volume=-6.05dB,equalizer=f=31:t=q:w=1.41:g=6.00,'
      'equalizer=f=1000:t=q:w=1.41:g=-12.00]',
    );
  });
}
