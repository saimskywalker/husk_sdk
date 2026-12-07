import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// The layers under lib/src, in order: a folder may import from itself and
/// from folders listed before it, never from one listed after it.
const _layers = [
  'formats',
  'domain',
  'generate',
  'infrastructure',
  'application',
  'reporting',
  'cli',
];

/// Folders whose code never touches the file system, processes or the
/// network. `application` reaches the disk only through `infrastructure`.
const _pure = {'formats', 'domain', 'generate', 'application', 'reporting'};

final _directive = RegExp(r"^(?:import|export)\s+'([^']+)'", multiLine: true);

Map<String, String> _sources() => {
  for (final file in Directory('lib/src').listSync(recursive: true))
    if (file is File && file.path.endsWith('.dart'))
      p.relative(file.path, from: 'lib/src'): file.readAsStringSync(),
};

String? _layerOf(String relative) {
  final parts = p.split(relative);
  return parts.length > 1 && _layers.contains(parts.first) ? parts.first : null;
}

void main() {
  final sources = _sources();
  Iterable<String> importsOf(String file) =>
      _directive.allMatches(sources[file]!).map((m) => m.group(1)!);

  test('every folder under lib/src is a known layer', () {
    final folders = {
      for (final file in sources.keys)
        if (p.split(file).length > 1) p.split(file).first,
    };
    expect(folders.difference(_layers.toSet()), isEmpty);
  });

  test('layers only import from the layers below them', () {
    final violations = <String>[];
    for (final file in sources.keys) {
      final from = _layerOf(file);
      if (from == null) continue;
      for (final uri in importsOf(file)) {
        if (uri.startsWith('package:') || uri.startsWith('dart:')) continue;
        final target = p.normalize(p.join(p.dirname(file), uri));
        final to = _layerOf(target);
        if (to != null && _layers.indexOf(to) > _layers.indexOf(from)) {
          violations.add('$file imports $target');
        }
      }
    }
    expect(violations, isEmpty);
  });

  test('pure layers do no I/O', () {
    final violations = [
      for (final file in sources.keys)
        if (_pure.contains(_layerOf(file)))
          for (final uri in importsOf(file))
            if (uri == 'dart:io' ||
                uri.startsWith('package:http') ||
                uri.startsWith('package:archive/archive_io'))
              '$file: $uri',
    ];
    expect(violations, isEmpty);
  });

  test('only infrastructure/git.dart starts a process', () {
    final hits = [
      for (final MapEntry(key: file, value: text) in sources.entries)
        if (RegExp(r'\bProcess\.(run|start)').hasMatch(text)) file,
    ];
    expect(hits, [p.join('infrastructure', 'git.dart')]);
  });

  test('nothing in lib or bin opens a network connection', () {
    final network = RegExp(
      r'\b(HttpClient|Socket|RawSocket|WebSocket|HttpServer|SecureSocket)\b',
    );
    final hits = [
      for (final dir in ['lib', 'bin'])
        for (final file in Directory(dir).listSync(recursive: true))
          if (file is File &&
              file.path.endsWith('.dart') &&
              network.hasMatch(file.readAsStringSync()))
            file.path,
    ];
    expect(hits, isEmpty);
  });
}
