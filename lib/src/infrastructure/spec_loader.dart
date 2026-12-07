import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../domain/spec.dart';
import 'disk_files.dart';

/// Reads and validates `husk.yaml` from [projectDir], reading the defaults
/// that depend on the project from disk.
HuskSpec loadSpec(String projectDir) {
  final root = p.normalize(p.absolute(projectDir));
  final path = p.join(root, specFileName);
  if (FileSystemEntity.typeSync(path) == FileSystemEntityType.notFound) {
    throw SpecException(
      'No $specFileName in ${_shown(root)}. '
      'Run `dart run husk_sdk init --sdk <Name>` to create one.',
    );
  }
  final String text;
  try {
    text = utf8.decode(readBoundedBytes(path));
  } on FileSystemException catch (e) {
    throw SpecException('$specFileName: ${e.message}');
  } on FormatException {
    throw SpecException('$specFileName: not UTF-8 text');
  }
  return parseSpec(text, root: root);
}

/// Parses [yamlText] as a spec for the project at [root], reading the
/// defaults that depend on the project from disk.
HuskSpec parseSpec(String yamlText, {required String root}) {
  final absolute = p.normalize(p.absolute(root));
  return HuskSpec.fromYaml(
    yamlText,
    root: absolute,
    files: DiskProjectFiles(absolute),
  );
}

/// [path] relative to the working directory, so messages do not carry the
/// home directory.
String _shown(String path) {
  final relative = p.relative(path);
  return relative == '.' ? 'the current directory' : relative;
}
