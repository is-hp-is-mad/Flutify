import '../core/constants/app_info.dart';

/// Update channels. Later channels also receive releases from earlier ones:
/// stable users only get stable, beta users get beta and stable, and
/// self-test users get everything.
enum UpdateChannel { release, beta, selfTest }

/// The old v0.01 … v0.06 tags represent app versions 0.0.1 … 0.0.6.
/// Keep that convention for two-component 0.xx tags; new releases can use SemVer.
class UpdateVersion implements Comparable<UpdateVersion> {
  final List<int> numbers;
  final String? stage;
  final int stageNumber;
  const UpdateVersion(this.numbers, this.stage, this.stageNumber);

  /// Effective version number: incremented by CI on every build, one sequence
  /// shared by all three channels, written in the third tag segment
  /// (v0.18.151 / v0.18.140-beta / v0.18.135-selftest). It is 0 for old
  /// two-segment tags.
  int get build => numbers[2];

  UpdateChannel get channel => switch (stage) {
    null => UpdateChannel.release,
    'selftest' => UpdateChannel.selfTest,
    _ => UpdateChannel.beta,
  };

  /// Whether [current] can update to this release. Upgrade only, never
  /// downgrade: the base version (first two segments) must not be lower and
  /// the effective version number must be higher; old tags where neither side
  /// has an effective version number keep the original comparison.
  bool isUpgradeFrom(UpdateVersion current) {
    // Compared as a pair: v1.0 is above v0.19, although 0 < 19
    final major = numbers[0].compareTo(current.numbers[0]);
    final base = major != 0 ? major : numbers[1].compareTo(current.numbers[1]);
    if (base < 0) return false;
    if (build != current.build) return build > current.build;
    return compareTo(current) > 0;
  }

  /// Whether [tag] is a self-test channel tag (only `-selftest` tags are).
  static bool isSelfTestTag(String tag) =>
      parse(tag)?.channel == UpdateChannel.selfTest;

  /// Whether the running build was published on the self-test channel.
  static bool get isSelfTestBuild => isSelfTestTag(AppInfo.releaseTag);

  static UpdateVersion? parse(String tag) {
    final match = RegExp(
      r'^v?(\d+)\.(\d+)(?:\.(\d+))?(?:-(alpha|beta|rc|selftest)(?:[.-]?(\d+))?)?(?:\+[\w.-]+)?$',
    ).firstMatch(tag);
    if (match == null) return null;
    // v0.15 = 0.15.0, v0.16.1 = 0.16.1: two- and three-segment versions are
    // compared by the same rule, otherwise v0.17 would be treated as older
    // than v0.16.1
    return UpdateVersion(
      [int.parse(match[1]!), int.parse(match[2]!), int.parse(match[3] ?? '0')],
      match[4],
      int.parse(match[5] ?? '0'),
    );
  }

  @override
  int compareTo(UpdateVersion other) {
    for (var i = 0; i < 3; i++) {
      final order = numbers[i].compareTo(other.numbers[i]);
      if (order != 0) return order;
    }
    const stages = {'selftest': -1, 'alpha': 0, 'beta': 1, 'rc': 2, null: 3};
    final order = stages[stage]!.compareTo(stages[other.stage]!);
    return order != 0 ? order : stageNumber.compareTo(other.stageNumber);
  }
}

enum UpdateMode { manual, automatic, disabled }

enum UpdatePlatform { windowsPortable, windowsInstaller, android, unsupported }

class UpdateTarget {
  final UpdatePlatform platform;
  final String architecture;
  const UpdateTarget(this.platform, this.architecture);

  List<String> get suffixes => switch (platform) {
    UpdatePlatform.windowsPortable => ['windows-$architecture.zip'],
    UpdatePlatform.windowsInstaller => ['windows-$architecture-setup.exe'],
    UpdatePlatform.android => [
      'android-$architecture.apk',
      'android-universal.apk',
    ],
    UpdatePlatform.unsupported => [],
  };
}

class UpdateAsset {
  final String name;
  final Uri url;
  final int size;
  const UpdateAsset(this.name, this.url, this.size);

  static UpdateAsset? fromJson(Map<String, dynamic> json) {
    final name = json['name'];
    final size = json['size'];
    final url = Uri.tryParse(json['browser_download_url'] as String? ?? '');
    if (name is! String ||
        size is! int ||
        size <= 0 ||
        url == null ||
        url.scheme != 'https' ||
        url.host != 'github.com' ||
        !url.path.startsWith('/is-hp-is-mad/Flutify/releases/download/') ||
        !RegExp(r'^[a-zA-Z0-9._-]+$').hasMatch(name)) {
      return null;
    }
    return UpdateAsset(name, url, size);
  }
}

class UpdateRelease {
  final String tag;
  final String notes;
  final Uri page;
  final UpdateVersion version;
  final List<UpdateAsset> assets;
  const UpdateRelease({
    required this.tag,
    required this.notes,
    required this.page,
    required this.version,
    required this.assets,
  });

  static UpdateRelease? fromJson(Map<String, dynamic> json) {
    if (json['draft'] == true) return null;
    final tag = json['tag_name'] as String? ?? '';
    final version = UpdateVersion.parse(tag);
    if (version == null) return null;
    return UpdateRelease(
      tag: tag,
      notes: json['body'] as String? ?? '',
      page: Uri.https('github.com', '/is-hp-is-mad/Flutify/releases/tag/$tag'),
      version: version,
      assets: [
        for (final item in json['assets'] as List? ?? [])
          if (item is Map<String, dynamic>) ?UpdateAsset.fromJson(item),
      ],
    );
  }

  UpdateAsset? assetFor(UpdateTarget target) {
    for (final suffix in target.suffixes) {
      for (final asset in assets) {
        if (asset.name == 'Flutify-$tag-$suffix') return asset;
      }
    }
    return null;
  }

  UpdateAsset? get checksums {
    for (final asset in assets) {
      if (asset.name == 'SHA256SUMS.txt') return asset;
    }
    return null;
  }
}
