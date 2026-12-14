// Enforces the dependency direction between the top-level folders of lib/.
//
// See docs/CODE_STANDARDS.md for what each layer is for. A layer may import
// itself and the layers listed for it below, never a layer above it. This
// keeps low-level code reusable and testable on its own, and makes every
// cross-layer dependency an explicit decision.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Layer -> the other layers it may import.
const Map<String, Set<String>> allowedImports = {
  // Generated flutter_rust_bridge bindings.
  'src': {},
  // Platform-neutral foundations: platform checks, Rust core access, plain
  // utilities. No app concepts.
  'core': {'src'},
  // Domain data types.
  'models': {'core', 'src'},
  // Localization, plus localized labels and formatting for models.
  'l10n': {'models', 'core'},
  // Theme, colors, shapes and typography.
  'theme': {'models', 'core'},
  // I/O: network, storage, audio, platform channels, protocols.
  'services': {'l10n', 'models', 'core', 'src'},
  // App state (ChangeNotifiers) built on services.
  'providers': {'services', 'theme', 'l10n', 'models', 'core', 'src'},
  // Screens and widgets.
  'ui': {'providers', 'services', 'theme', 'l10n', 'models', 'core', 'src'},
  // Composition root: creates the providers and wires features together.
  'app': {
    'ui',
    'providers',
    'services',
    'theme',
    'l10n',
    'models',
    'core',
    'src',
  },
  // Self-test mocks and the E2E runner.
  'self_test': {
    'app', 'ui', 'providers', 'services', 'theme', 'l10n', 'models', 'core',
    'src', //
  },
  // Startup: builds the real (or mock) services and launches the app.
  'bootstrap': {
    'self_test', 'app', 'ui', 'providers', 'services', 'theme', 'l10n',
    'models', 'core', 'src', //
  },
};

final _directive = RegExp(
  r'''^\s*(?:import|export|part)\s+['"]([^'"]+)['"]''',
  multiLine: true,
);

const _package = 'package:flutify_app/';

/// The lib/ layer a lib-relative path belongs to, or null for lib/main.dart.
String? _layerOf(String libPath) {
  final parts = libPath.split('/');
  return parts.length > 1 ? parts.first : null;
}

String _normalize(String path) {
  final out = <String>[];
  for (final part in path.split('/')) {
    if (part == '..') {
      if (out.isNotEmpty) out.removeLast();
    } else if (part != '.' && part.isNotEmpty) {
      out.add(part);
    }
  }
  return out.join('/');
}

void main() {
  test('every lib/ file belongs to a known layer', () {
    final unknown = <String>{};
    for (final file in _libFiles()) {
      final layer = _layerOf(file);
      if (layer != null && !allowedImports.containsKey(layer)) {
        unknown.add('lib/$layer');
      }
    }
    expect(
      unknown,
      isEmpty,
      reason: 'Add new top-level folders to allowedImports and the docs.',
    );
  });

  test('layers only import the layers below them', () {
    final violations = <String>[];
    for (final file in _libFiles()) {
      final layer = _layerOf(file);
      if (layer == null) continue;
      final source = File('lib/$file').readAsStringSync();
      for (final match in _directive.allMatches(source)) {
        final target = match[1]!;
        final String resolved;
        if (target.startsWith(_package)) {
          resolved = target.substring(_package.length);
        } else if (target.contains(':')) {
          continue; // dart: or another package.
        } else {
          final dir = file.contains('/')
              ? file.substring(0, file.lastIndexOf('/'))
              : '';
          resolved = _normalize('$dir/$target');
          if (!File('lib/$resolved').existsSync()) {
            violations.add('lib/$file: "$target" does not resolve inside lib/');
            continue;
          }
        }
        final targetLayer = _layerOf(resolved);
        if (targetLayer == null) {
          violations.add('lib/$file imports lib/main.dart');
        } else if (targetLayer != layer &&
            !allowedImports[layer]!.contains(targetLayer)) {
          violations.add('lib/$file ($layer) -> lib/$resolved ($targetLayer)');
        }
      }
    }
    expect(violations, isEmpty, reason: violations.join('\n'));
  });
}

/// Every Dart file under lib/, as a path relative to lib/.
Iterable<String> _libFiles() => Directory('lib')
    .listSync(recursive: true)
    .whereType<File>()
    .map((f) => f.path.replaceAll('\\', '/'))
    .where((p) => p.endsWith('.dart'))
    .map((p) => p.substring('lib/'.length));
