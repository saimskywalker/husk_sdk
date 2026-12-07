import 'dart:io';

import 'package:path/path.dart' as p;

import '../domain/names.dart';
import '../domain/spec.dart';
import 'disk_files.dart';
import 'locate.dart';

/// One binary copied (or removed) by `link` / `unlink`.
class LinkResult {
  /// Creates a result.
  LinkResult(this.platform, this.message, {this.ok = true});

  /// `ios` or `android`.
  final String platform;

  /// What happened.
  final String message;

  /// False when the binary was not found.
  final bool ok;
}

/// Copies the vendor binaries from [from] (or the spec's environment
/// variable) into the git-ignored drop directories.
///
/// The xcframework is copied with its symbolic links intact (macOS
/// framework bundles rely on them) into a temporary sibling first and then
/// renamed into place, so an interrupted copy never leaves a half-written
/// framework that the build would pick up. A binary that is itself a
/// symbolic link is copied from what it points to.
///
/// Nothing is copied when a drop directory leads outside the project
/// through a symbolic link, or when the xcframework holds a symbolic link
/// that leads outside it or a special file; see [copyTree].
List<LinkResult> link(
  HuskSpec spec, {
  required Map<String, String> env,
  String? from,
}) => [
  if (spec.ios case final ios?) _linkXcframework(spec, ios, env, from),
  if (spec.android case final android?)
    android.aar == null
        ? LinkResult(
            'android',
            'uses Maven (${android.maven!.coordinates}); nothing to copy',
          )
        : _linkAar(spec, android, env, from),
];

LinkResult _linkXcframework(
  HuskSpec spec,
  IosSpec ios,
  Map<String, String> env,
  String? from,
) {
  final found = locateXcframework(spec, env, from: from, includeDropDir: false);
  if (found == null) {
    return LinkResult(
      'ios',
      '${ios.xcframework} not found in ${_where(spec, env, from)}',
      ok: false,
    );
  }
  if (_escapes(spec, ios.dropDir) case final problem?) {
    return LinkResult('ios', problem, ok: false);
  }
  try {
    _replaceWith(
      _checkedSource(found.path),
      p.join(spec.resolve(ios.dropDir), ios.xcframework),
    );
  } on UnsafeCopyException catch (e) {
    return LinkResult('ios', 'not copied: ${e.message}', ok: false);
  }
  return LinkResult('ios', 'copied ${_show(found.path)} -> ${ios.dropDir}/');
}

LinkResult _linkAar(
  HuskSpec spec,
  AndroidSpec android,
  Map<String, String> env,
  String? from,
) {
  final found = locateAar(spec, env, from: from, includeDropDir: false);
  if (found == null) {
    return LinkResult(
      'android',
      'no file matching ${android.aar} in ${_where(spec, env, from)}',
      ok: false,
    );
  }
  final source = found.$1.path;
  if (_escapes(spec, android.dropDir) case final problem?) {
    return LinkResult('android', problem, ok: false);
  }
  final drop = spec.resolve(android.dropDir);
  final String checked;
  try {
    checked = _checkedSource(source);
  } on UnsafeCopyException catch (e) {
    return LinkResult('android', 'not copied: ${e.message}', ok: false);
  }
  // Drop older copies so Gradle cannot pick a stale version.
  for (final old in matchingAars(spec, drop)) {
    File(old).deleteSync();
  }
  _replaceWith(checked, p.join(drop, p.basename(source)));
  return LinkResult(
    'android',
    'copied ${_show(source)} -> ${android.dropDir}/',
  );
}

/// Deletes Swift Package Manager's manifest cache under the user's home
/// directory (from [env]) and returns its path, or null when there is none
/// or the host is not macOS.
///
/// SwiftPM keys cached manifest evaluations on the manifest text and the
/// environment, so a manifest that looks for a binary on disk keeps its old
/// answer after the binary is added or removed. The cache is rebuilt on
/// the next resolution.
String? clearSwiftPmManifestCache(Map<String, String> env) {
  final home = env['HOME'];
  if (!Platform.isMacOS || home == null || home.isEmpty) return null;
  final dir = Directory(
    p.join(home, 'Library', 'Caches', 'org.swift.swiftpm', 'manifests'),
  );
  if (!dir.existsSync()) return null;
  dir.deleteSync(recursive: true);
  return dir.path;
}

/// Deletes the drop directories. Returns the ones that existed.
List<String> unlink(HuskSpec spec) {
  final removed = <String>[];
  for (final dir in [spec.ios?.dropDir, spec.android?.dropDir].nonNulls) {
    final d = Directory(spec.resolve(dir));
    if (!d.existsSync()) continue;
    d.deleteSync(recursive: true);
    removed.add(dir);
  }
  return removed;
}

/// A problem message when the drop directory [relative], or the deepest
/// part of it that exists, resolves to a place outside the project. A
/// committed `husk_vendor` symbolic link would otherwise make `link` write
/// (and remove older AARs) wherever it points.
String? _escapes(HuskSpec spec, String relative) {
  var existing = spec.resolve(relative);
  while (FileSystemEntity.typeSync(existing, followLinks: false) ==
      FileSystemEntityType.notFound) {
    existing = p.dirname(existing);
  }
  return isInsideReal(existing, spec.root)
      ? null
      : '$relative/ leads outside the project through a symbolic link; '
            'remove the link and run link again';
}

/// [path] relative to the working directory, `/`-separated, so messages
/// carry no home directory.
String _show(String path) => displayPath(path, from: Directory.current.path);

String _where(HuskSpec spec, Map<String, String> env, String? from) {
  if (from != null) return _show(p.absolute(from));
  final value = env[spec.envVar];
  return value == null || value.isEmpty
      ? '(no --from and \$${spec.envVar} is not set)'
      : '\$${spec.envVar}';
}

/// Copies [checked], a result of [_checkedSource], to [target].
void _replaceWith(String checked, String target) {
  final parent = Directory(p.dirname(target))..createSync(recursive: true);
  final temp = p.join(parent.path, '.${p.basename(target)}.husk-tmp');
  _delete(temp);
  _copy(checked, temp);
  _delete(target);
  final type = FileSystemEntity.typeSync(temp, followLinks: false);
  if (type == FileSystemEntityType.directory) {
    Directory(temp).renameSync(target);
  } else {
    File(temp).renameSync(target);
  }
}

void _delete(String path) {
  switch (FileSystemEntity.typeSync(path, followLinks: false)) {
    case FileSystemEntityType.notFound:
      break;
    case FileSystemEntityType.directory:
      Directory(path).deleteSync(recursive: true);
    case FileSystemEntityType.link:
      Link(path).deleteSync();
    default:
      File(path).deleteSync();
  }
}

/// Thrown by [copyTree] for a tree that must not be copied.
class UnsafeCopyException implements Exception {
  /// Creates the exception.
  UnsafeCopyException(this.message);

  /// What is wrong, naming the offending entry inside the tree.
  final String message;

  @override
  String toString() => message;
}

/// Copies [from] to [to] recursively. When [from] itself is a symbolic
/// link, what it points to is copied.
///
/// Symbolic links inside the tree are recreated as links on macOS and
/// Linux. On Windows, where creating links usually needs extra privileges,
/// the link target is copied instead. File permission bits travel with each
/// file copy.
///
/// Throws [UnsafeCopyException], before anything is written, when the tree
/// holds a symbolic link that is absolute or leads outside the tree (a
/// build would then pick up files from elsewhere on the machine), or a
/// special file such as a FIFO, which would block the copy.
void copyTree(String from, String to) => _copy(_checkedSource(from), to);

/// [from], or what it points to when it is a symbolic link, after checking
/// that the tree may be copied.
String _checkedSource(String from) {
  final source = FileSystemEntity.isLinkSync(from)
      ? Link(from).resolveSymbolicLinksSync()
      : from;
  _checkTree(source, source);
  return source;
}

void _checkTree(String path, String root) {
  final shown = p.relative(path, from: p.dirname(root));
  switch (FileSystemEntity.typeSync(path, followLinks: false)) {
    case FileSystemEntityType.link:
      final target = Link(path).targetSync();
      final resolved = p.normalize(p.join(p.dirname(path), target));
      if (p.isAbsolute(target) ||
          (resolved != root && !p.isWithin(root, resolved))) {
        throw UnsafeCopyException(
          '$shown is a symbolic link that leads outside ${p.basename(root)}',
        );
      }
    case FileSystemEntityType.directory:
      for (final child in Directory(path).listSync(followLinks: false)) {
        _checkTree(child.path, root);
      }
    case FileSystemEntityType.file:
      break;
    case FileSystemEntityType.notFound:
      throw FileSystemException('does not exist', path);
    default:
      throw UnsafeCopyException('$shown is not a regular file');
  }
}

void _copy(String from, String to) {
  switch (FileSystemEntity.typeSync(from, followLinks: false)) {
    case FileSystemEntityType.link:
      if (Platform.isWindows) {
        _copy(Link(from).resolveSymbolicLinksSync(), to);
      } else {
        Link(to).createSync(Link(from).targetSync());
      }
    case FileSystemEntityType.directory:
      Directory(to).createSync(recursive: true);
      for (final child in Directory(from).listSync(followLinks: false)) {
        _copy(child.path, p.join(to, p.basename(child.path)));
      }
    default:
      File(from).copySync(to);
  }
}
