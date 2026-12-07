import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../domain/names.dart';
import '../domain/project_files.dart';

/// Largest file husk_sdk reads: property lists, manifests, build files and
/// sources. Anything bigger is reported instead of read.
const int maxReadBytes = 8 * 1024 * 1024;

/// [ProjectFiles] backed by the project directory [root] on disk.
class DiskProjectFiles implements ProjectFiles {
  /// Reads the project at [root], an absolute path.
  DiskProjectFiles(this.root);

  /// Absolute, normalized project directory.
  final String root;

  String _native(String relative) =>
      p.normalize(p.join(root, p.joinAll(p.posix.split(relative))));

  @override
  bool fileExists(String relative) =>
      FileSystemEntity.isFileSync(_native(relative));

  @override
  bool directoryExists(String relative) =>
      FileSystemEntity.isDirectorySync(_native(relative));

  @override
  String? readText(String relative) {
    try {
      return readTextFile(_native(relative));
    } on FileSystemException {
      return null;
    }
  }
}

/// Reads a regular file of at most [maxReadBytes].
///
/// With [within], the file's real path (symbolic links resolved) must be
/// inside the real path of that directory. Throws [FileSystemException] for
/// a missing, special (FIFO, device), oversized or out-of-bounds file, so a
/// crafted bundle can neither hang the reader nor make it read elsewhere.
Uint8List readBoundedBytes(String path, {String? within}) {
  if (within != null && !isInsideReal(path, within)) {
    throw FileSystemException(
      'leads outside ${p.basename(within)} through a symbolic link',
      path,
    );
  }
  final stat = FileStat.statSync(path);
  if (stat.type == FileSystemEntityType.notFound) {
    throw FileSystemException('does not exist', path);
  }
  if (stat.type != FileSystemEntityType.file) {
    throw FileSystemException('is not a regular file', path);
  }
  if (stat.size > maxReadBytes) {
    throw FileSystemException(
      'is larger than ${maxReadBytes ~/ (1024 * 1024)} MB',
      path,
    );
  }
  final raf = File(path).openSync();
  try {
    // The size can change between the stat and the read.
    final bytes = raf.readSync(maxReadBytes + 1);
    if (bytes.length > maxReadBytes) {
      throw FileSystemException('grew while it was read', path);
    }
    return bytes;
  } finally {
    raf.closeSync();
  }
}

/// [readBoundedBytes] decoded as UTF-8, invalid bytes replaced by U+FFFD.
/// For files that are only searched, never parsed.
String readTextFile(String path) =>
    utf8.decode(readBoundedBytes(path), allowMalformed: true);

/// Whether [path] exists and, with symbolic links resolved, is [root] or
/// inside it.
bool isInsideReal(String path, String root) {
  try {
    final realRoot = Directory(root).resolveSymbolicLinksSync();
    final real = File(path).resolveSymbolicLinksSync();
    return real == realRoot || p.isWithin(realRoot, real);
  } on FileSystemException {
    return false;
  }
}

/// The first file under [dir] (project-relative) with one of [extensions]
/// that contains [text], skipping files named [skip]. Returns its
/// project-relative path, or null.
///
/// Symbolic links are not followed, and files that cannot be read (special
/// or oversized files) are skipped.
String? findFileContaining(
  String root,
  String dir, {
  required List<String> extensions,
  required String text,
  required String skip,
}) {
  final start = Directory(p.join(root, p.joinAll(p.posix.split(dir))));
  if (!start.existsSync()) return null;
  for (final e in start.listSync(recursive: true, followLinks: false)) {
    if (e is! File ||
        !extensions.contains(p.extension(e.path)) ||
        p.basename(e.path) == skip) {
      continue;
    }
    try {
      if (readTextFile(e.path).contains(text)) {
        return displayPath(e.path, from: root);
      }
    } on FileSystemException {
      continue;
    }
  }
  return null;
}
