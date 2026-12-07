import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../generate/plan.dart';
import 'disk_files.dart';

/// What happened (or would happen) to one planned file.
enum FileStatus {
  /// Content already matched.
  unchanged,

  /// File was created.
  created,

  /// File was rewritten.
  updated,

  /// The file could not be updated; see [FileOutcome.message].
  failed,
}

/// Result of applying one [PlannedFile].
class FileOutcome {
  /// Creates an outcome.
  FileOutcome(this.path, this.status, [this.message]);

  /// Path relative to the project root.
  final String path;

  /// What happened.
  final FileStatus status;

  /// Error text for [FileStatus.failed].
  final String? message;
}

/// Applies [files] under [root].
///
/// With [dryRun] nothing is written and the outcomes say what would change.
/// Files are only touched when their content changes, so timestamps (and
/// incremental native builds) are left alone on a no-op run. Line endings
/// of an existing file are kept, so a CRLF checkout stays CRLF.
List<FileOutcome> applyPlan(
  String root,
  List<PlannedFile> files, {
  bool dryRun = false,
  bool force = false,
}) => [for (final f in files) _apply(root, f, dryRun: dryRun, force: force)];

FileOutcome _apply(
  String root,
  PlannedFile planned, {
  required bool dryRun,
  required bool force,
}) {
  final file = File(p.joinAll([root, ...p.posix.split(planned.path)]));
  final exists =
      FileSystemEntity.typeSync(file.path) != FileSystemEntityType.notFound;
  final String? raw;
  try {
    raw = exists ? utf8.decode(readBoundedBytes(file.path)) : null;
  } on FileSystemException catch (e) {
    return FileOutcome(
      planned.path,
      FileStatus.failed,
      'cannot read: ${e.message}',
    );
  } on FormatException {
    return FileOutcome(
      planned.path,
      FileStatus.failed,
      'cannot read: not UTF-8 text',
    );
  }
  final crlf = raw != null && raw.contains('\r\n');
  final existing = raw?.replaceAll('\r\n', '\n');
  final String next;
  try {
    next = planned.apply(existing, force: force);
  } on PlanException catch (e) {
    return FileOutcome(planned.path, FileStatus.failed, e.message);
  }
  if (next == existing) return FileOutcome(planned.path, FileStatus.unchanged);
  if (!dryRun) {
    file.parent.createSync(recursive: true);
    // writeAsString truncates in place, so an existing file keeps its
    // permissions; new files get the process umask.
    file.writeAsStringSync(crlf ? next.replaceAll('\n', '\r\n') : next);
  }
  return FileOutcome(
    planned.path,
    exists ? FileStatus.updated : FileStatus.created,
  );
}
