import 'package:path/path.dart' as p;

import '../domain/names.dart';
import '../domain/project_files.dart';
import '../domain/report.dart';
import '../domain/spec.dart';
import '../formats/gradle.dart';
import '../formats/ios_version.dart';
import '../formats/macho.dart';
import '../generate/templates.dart';
import '../infrastructure/aar.dart';
import '../infrastructure/disk_files.dart';
import '../infrastructure/git.dart';
import '../infrastructure/locate.dart';
import '../infrastructure/plan_writer.dart';
import '../infrastructure/xcframework.dart';

/// Platforms `check --require-sdk` can insist on.
const List<String> platforms = ['ios', 'android'];

/// Builds the `doctor` / `check` report for [spec].
List<Section> diagnose(
  HuskSpec spec, {
  required Map<String, String> env,
  String? from,
  Set<String> requireSdk = const {},
}) {
  final files = DiskProjectFiles(spec.root);
  return [
    if (spec.ios != null) _ios(spec, files, env, from, requireSdk),
    if (spec.android != null) _android(spec, files, env, from, requireSdk),
    _generated(spec, files),
    ?_git(spec),
  ];
}

/// The finding for a vendor binary that was not found.
Finding _notFound(
  HuskSpec spec,
  String platform,
  Map<String, String> env,
  String? from,
  Set<String> requireSdk, {
  required String dropDir,
  String also = '',
}) => Finding(
  requireSdk.contains(platform) ? Level.error : Level.info,
  'not found: builds use the ${spec.shim} stub',
  detail: [
    'looked in ${from != null ? '--from' : '\$${spec.envVar}'}'
        '${(from ?? env[spec.envVar]) == null ? ' (not set)' : ''}'
        ' and $dropDir/$also',
  ],
);

Section _ios(
  HuskSpec spec,
  ProjectFiles files,
  Map<String, String> env,
  String? from,
  Set<String> requireSdk,
) {
  final ios = spec.ios!;
  final s = Section('iOS: ${ios.xcframework}');
  final found = locateXcframework(spec, env, from: from);
  var slices = const <XcSlice>[];
  if (found == null) {
    s.findings.add(
      _notFound(spec, 'ios', env, from, requireSdk, dropDir: ios.dropDir),
    );
  } else {
    final info = inspectXcframework(found.path);
    final version = info.version;
    slices = info.slices;
    final linkage = {for (final sl in info.slices) sl.linkage}
      ..remove(Linkage.unknown);
    s.add(
      Level.ok,
      'found via ${found.via}',
      detail: [
        displayPath(found.path, from: spec.root),
        'version ${version ?? 'unknown'}'
            '${linkage.length == 1 ? ', ${linkage.single.name}' : ''}',
        for (final sl in info.slices)
          '${sl.identifier.padRight(30)} ${sl.platformLabel.padRight(15)} '
              '${sl.architectures.join(' ')}'
              '${sl.minimumOsVersion == null ? '' : ', min OS ${sl.minimumOsVersion}'}',
      ],
    );
    s.findings.addAll(info.findings);
    if (ios.podspec != null && !found.via.startsWith(ios.dropDir)) {
      s.add(
        Level.info,
        'CocoaPods builds read only ${ios.dropDir}/; run '
        '`dart run husk_sdk link` to copy it there',
      );
    }
    _compareVersion(s, spec, version);
    if (linkage.contains(Linkage.dynamic)) {
      s.add(
        Level.info,
        'dynamic framework: SwiftPM and CocoaPods embed it; device builds '
        'need it signed',
      );
    }
  }
  // Native mode generates the whole Package.swift and has no channel.
  if (spec.isNative) return s;
  if (files.fileExists(ios.manifest)) {
    final text = files.readText(ios.manifest) ?? '';
    if (!text.contains('name: "${ios.target}"')) {
      s.add(
        Level.warning,
        '${ios.manifest} has no target named "${ios.target}"; set ios.target',
      );
    }
    _compareMinOs(s, ios.manifest, swiftPackageIosTarget(text), slices);
  } else if (ios.podspec == null) {
    s.add(Level.error, 'neither ${ios.manifest} nor a podspec exists');
  } else {
    s.add(Level.info, 'no ${ios.manifest}: CocoaPods only');
  }
  if (ios.podspec != null && !files.fileExists(ios.podspec!)) {
    s.add(Level.error, '${ios.podspec} does not exist');
  }
  if (ios.podspec case final podspec?) {
    final target = podspecIosTarget(files.readText(podspec) ?? '');
    _compareMinOs(s, podspec, target, slices);
  }
  _wiring(
    s,
    spec,
    dir: pluginSourceDir(spec),
    extensions: const ['.swift'],
    call: '${channelType(spec)}.register(with:',
    display: '${channelType(spec)}.register(with: registrar)',
    skip: '${channelType(spec)}.swift',
  );
  return s;
}

Section _android(
  HuskSpec spec,
  ProjectFiles files,
  Map<String, String> env,
  String? from,
  Set<String> requireSdk,
) {
  final android = spec.android!;
  final maven = android.maven;
  final s = Section(
    'Android: ${maven == null ? android.aar : maven.coordinates}',
  );
  final build = gradleBuildFile(spec, files);
  if (maven != null) {
    final url = env[maven.urlEnv];
    s.add(
      url == null && requireSdk.contains('android') ? Level.error : Level.info,
      url == null
          ? '\$${maven.urlEnv} not set: builds use the stub unless the Gradle '
                'property ${maven.urlProperty} is set'
          : 'repository from \$${maven.urlEnv}: ${redactUrl(url)}',
    );
  } else {
    final found = locateAar(spec, env, from: from);
    if (found == null) {
      s.findings.add(
        _notFound(
          spec,
          'android',
          env,
          from,
          requireSdk,
          dropDir: android.dropDir,
          also: '; Gradle also reads the property ${spec.gradleProperty}',
        ),
      );
    } else {
      final (located, others) = found;
      final info = inspectAar(located.path);
      s.add(
        Level.ok,
        'found via ${located.via}',
        detail: [
          displayPath(located.path, from: spec.root),
          'version ${info.version ?? 'unknown'}'
              '${info.manifestPackage == null ? '' : ', package ${info.manifestPackage}'}'
              '${info.minSdk == null ? '' : ', minSdk ${info.minSdk}'}',
          if (info.abis.isNotEmpty) 'native code for ${info.abis.join(' ')}',
        ],
      );
      s.findings.addAll(info.findings);
      if (others.isNotEmpty) {
        s.add(
          Level.warning,
          '${others.length + 1} files match ${android.aar}; Gradle uses the '
          'last by name',
          detail: [for (final o in others) 'ignored ${p.basename(o)}'],
        );
      }
      _compareVersion(s, spec, info.version);
      _compareMinSdk(s, build, files.readText(build), info.minSdk);
    }
  }
  if (!files.fileExists(build)) {
    s.add(Level.error, '$build does not exist');
  }
  if (spec.isNative) return s;
  _wiring(
    s,
    spec,
    dir: '${android.moduleDir}/${android.sourceDir}',
    extensions: const ['.kt', '.java'],
    call: '${channelType(spec)}.attach(',
    display: '${channelType(spec)}.attach(binding.binaryMessenger)',
    skip: '${channelType(spec)}.kt',
  );
  return s;
}

void _compareVersion(Section s, HuskSpec spec, String? found) {
  final expected = spec.version;
  if (expected == null || found == null) return;
  if (found == expected) {
    s.add(Level.ok, 'version matches husk.yaml ($expected)');
  } else {
    s.add(
      Level.error,
      'version $found does not match sdk.version $expected in husk.yaml',
    );
  }
}

/// Warns when the AAR needs a higher API level than the module's build file
/// declares. The manifest merger would otherwise fail the app build later,
/// with a message that does not point here. Values that are not plain
/// numbers are not compared.
void _compareMinSdk(
  Section s,
  String build,
  String? buildText,
  String? aarMinSdk,
) {
  final needed = apiLevel(aarMinSdk);
  final declared = buildText == null ? null : gradleMinSdk(buildText);
  if (needed == null || declared == null || needed <= declared) return;
  s.add(
    Level.warning,
    'the AAR needs minSdk $needed, but $build sets minSdk $declared',
    detail: [
      'the Android manifest merger fails the app build; raise minSdk in '
          '$build to $needed or use an SDK release that supports $declared',
    ],
  );
}

/// Warns when an iOS slice needs a newer iOS than [file] declares. Mac
/// Catalyst slices are skipped: their minimum is not an iOS version.
void _compareMinOs(
  Section s,
  String file,
  String? declared,
  List<XcSlice> slices,
) {
  if (declared == null) return;
  final above = [
    for (final sl in slices)
      if (sl.platform == 'ios' && sl.variant != 'maccatalyst')
        if (normalizeOsVersion(sl.minimumOsVersion) case final needed?)
          if (compareOsVersions(needed, declared) > 0) (sl.identifier, needed),
  ];
  if (above.isEmpty) return;
  final needed = above
      .map((e) => e.$2)
      .reduce((a, b) => compareOsVersions(a, b) >= 0 ? a : b);
  s.add(
    Level.warning,
    'the xcframework needs iOS $needed, but $file sets iOS $declared',
    detail: [
      for (final (id, version) in above) '$id has MinimumOSVersion $version',
      'the build may warn, and the app may not run on an iOS older than '
          '$needed; raise the target in $file to $needed or use an SDK '
          'release that supports $declared',
    ],
  );
}

void _wiring(
  Section s,
  HuskSpec spec, {
  required String dir,
  required List<String> extensions,
  required String call,
  required String display,
  required String skip,
}) {
  final found = findFileContaining(
    spec.root,
    dir,
    extensions: extensions,
    text: call,
    skip: skip,
  );
  if (found != null) {
    s.add(Level.ok, 'channel registered in $found');
    return;
  }
  s.add(
    Level.error,
    'nothing calls $display under $dir/, so the Dart side always '
    'reports the SDK as unavailable',
  );
}

Section _generated(HuskSpec spec, ProjectFiles files) {
  final s = Section('Generated files');
  const regenerate = '(run `dart run husk_sdk generate`)';
  for (final o in applyPlan(spec.root, planFiles(spec, files), dryRun: true)) {
    final (level, message) = switch (o.status) {
      FileStatus.unchanged => (Level.ok, 'up to date: ${o.path}'),
      FileStatus.created => (Level.error, 'missing: ${o.path} $regenerate'),
      FileStatus.updated => (Level.error, 'out of date: ${o.path} $regenerate'),
      FileStatus.failed => (Level.error, '${o.path}: ${o.message}'),
    };
    s.add(level, message);
  }
  return s;
}

/// Reports vendor binaries tracked by git. Returns null outside a git
/// work tree or without git.
Section? _git(HuskSpec spec) {
  final tracked = trackedFiles(spec.root);
  if (tracked == null) return null;
  final aar = spec.android?.aar;
  final aarPattern = aar == null ? null : RegExp(globToRegExpSource(aar));
  final xcName = spec.ios?.xcframework;
  final hits = <String>{};
  for (final f in tracked) {
    final parts = f.split('/');
    if (parts.contains(dropDirName) && parts.length > 1) {
      hits.add(f);
    } else if (xcName != null && parts.contains(xcName)) {
      hits.add('${parts.sublist(0, parts.indexOf(xcName) + 1).join('/')}/');
    } else if (aarPattern != null && aarPattern.hasMatch(parts.last)) {
      hits.add(f);
    }
  }
  final s = Section('Git');
  if (hits.isEmpty) {
    s.add(Level.ok, 'no vendor binaries are tracked');
  } else {
    s.add(
      Level.error,
      'vendor binaries are tracked by git; remove them with `git rm --cached`',
      detail: hits.toList()..sort(),
    );
  }
  return s;
}

/// The scheme, host and port of [url]. A repository URL from the
/// environment can carry a user name, a token in the path or query, or a
/// password, and reports end up in CI logs.
String redactUrl(String url) {
  final uri = Uri.tryParse(url.trim());
  if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
    return '(set, not shown)';
  }
  return '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}'
      '${uri.path.length > 1 || uri.hasQuery || uri.userInfo.isNotEmpty ? ' (rest not shown)' : ''}';
}
