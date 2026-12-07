import 'dart:convert';
import 'dart:io';

/// The files git tracks under [root], `/`-separated and relative to it, or
/// null outside a git work tree or without git.
///
/// File names that are not UTF-8 (possible on Linux) are decoded with
/// U+FFFD in place of the bad bytes instead of failing.
List<String>? trackedFiles(String root) {
  final ProcessResult result;
  try {
    result = Process.runSync(
      'git',
      ['ls-files', '-z', '--', '.'],
      workingDirectory: root,
      stdoutEncoding: null,
    );
  } on ProcessException {
    return null;
  }
  if (result.exitCode != 0) return null;
  return utf8
      .decode(result.stdout as List<int>, allowMalformed: true)
      .split('\x00')
      .where((f) => f.isNotEmpty)
      .toList();
}
