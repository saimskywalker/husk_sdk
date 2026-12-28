import 'dart:convert';
import 'dart:io';

import 'package:husk_sdk/husk_sdk.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

import 'support.dart';

void main() {
  test('--version matches pubspec.yaml and CHANGELOG.md', () {
    final pubspec = loadYaml(File('pubspec.yaml').readAsStringSync()) as Map;
    expect(packageVersion, pubspec['version']);
    expect(
      File('CHANGELOG.md').readAsStringSync(),
      contains('## $packageVersion'),
    );
    final out = StringBuffer();
    expect(runCli(['--version'], out: out), exitOk);
    expect(out.toString().trim(), 'husk_sdk $packageVersion');
  });

  test('usage errors exit 2', () {
    final root = fakePlugin();
    expect(CliRun(root, []).exitCode, exitUsage);
    expect(CliRun(root, ['nope']).exitCode, exitUsage);
    expect(CliRun(root, ['check', '--require-sdk', 'web']).exitCode, exitUsage);
    expect(CliRun(root, ['init']).exitCode, exitUsage);
  });

  test('a missing or invalid husk.yaml exits 2', () {
    final empty = tempDir().path;
    final missing = CliRun(empty, ['check']);
    expect(missing.exitCode, exitUsage);
    expect(missing.err, contains('husk_sdk init'));
    final root = fakePlugin(
      spec: 'sdk: {name: AcmeWidgetSDK}\nios: {bogus: 1}\n',
    );
    expect(CliRun(root, ['check']).exitCode, exitUsage);
  });

  test('subcommand --help', () {
    final run = CliRun(fakePlugin(), ['check', '--help']);
    expect(run.exitCode, exitOk);
    expect(run.out, contains('--require-sdk'));
    expect(run.out, contains('--json'));
  });

  test('init writes a spec that parses and documents the defaults', () {
    final root = fakePlugin();
    File(p.join(root, 'husk.yaml')).deleteSync();
    final run = CliRun(root, [
      'init',
      '--sdk',
      'AcmeWidgetSDK',
      '--sdk-version',
      '3.2.0',
      '--aar',
      'acme-widget-*.aar',
    ]);
    expect(run.exitCode, exitOk, reason: '$run');
    final text = read(root, 'husk.yaml');
    expect(text, contains('#   env: ACME_WIDGET_SDK_DIR'));
    expect(text, contains('# package: com.example.acme_widget'));
    final spec = loadSpec(root);
    expect(spec.android!.aar, 'acme-widget-*.aar');
    expect(CliRun(root, ['init', '--sdk', 'X']).exitCode, exitProblems);
  });

  group('check', () {
    test('passes on a generated project without binaries', () {
      final root = fakePlugin();
      CliRun(root, ['generate']);
      final run = CliRun(root, ['check']);
      expect(run.exitCode, exitOk, reason: '$run');
    });

    test('fails when generated files are stale or missing', () {
      final root = fakePlugin();
      final run = CliRun(root, ['check']);
      expect(run.exitCode, exitProblems);
      expect(run.out, contains('missing: android/husk.gradle'));
      CliRun(root, ['generate']);
      write(root, 'husk.yaml', acmeSpec.replaceFirst('3.2.0', '3.3.0'));
      expect(CliRun(root, ['check']).out, contains('out of date: lib/src/'));
    });

    test('fails when the plugin never registers the channel', () {
      final root = fakePlugin();
      write(
        root,
        'ios/acme_widget/Sources/acme_widget/AcmeWidgetPlugin.swift',
        '// nothing\n',
      );
      CliRun(root, ['generate']);
      final run = CliRun(root, ['check']);
      expect(run.exitCode, exitProblems);
      expect(run.out, contains('AcmeWidgetSDKHuskChannel.register(with:'));
    });

    test('--require-sdk fails until the binary is there', () {
      final root = fakePlugin();
      CliRun(root, ['generate']);
      expect(
        CliRun(root, ['check', '--require-sdk', 'ios']).exitCode,
        exitProblems,
      );
      fakeXcframework(
        p.join(root, 'ios/acme_widget/husk_vendor/AcmeWidgetSDK.xcframework'),
      );
      expect(CliRun(root, ['check', '--require-sdk', 'ios']).exitCode, exitOk);
      expect(
        CliRun(root, [
          'check',
          '--require-sdk',
          'ios',
          '--require-sdk',
          'android',
        ]).exitCode,
        exitProblems,
      );
    });

    test('fails on a version mismatch', () {
      final root = fakePlugin();
      CliRun(root, ['generate']);
      fakeAar(p.join(root, 'android/husk_vendor/acme-widget-3.1.0.aar'));
      final run = CliRun(root, ['check']);
      expect(run.exitCode, exitProblems);
      expect(run.out, contains('version 3.1.0 does not match'));
    });

    group('compares the AAR minSdk with the plugin', () {
      CliRun checkWith({
        required String aar,
        String? plugin,
        bool groovy = false,
      }) {
        final root = fakePlugin(minSdk: plugin, groovy: groovy);
        CliRun(root, ['generate']);
        fakeAar(
          p.join(root, 'android/husk_vendor/acme-widget-3.2.0.aar'),
          minSdk: aar,
        );
        return CliRun(root, ['check']);
      }

      for (final groovy in [false, true]) {
        final file = groovy ? 'build.gradle' : 'build.gradle.kts';
        test('warns when the AAR needs more ($file)', () {
          final run = checkWith(aar: '26', plugin: '21', groovy: groovy);
          expect(run.exitCode, exitOk, reason: '$run');
          expect(
            run.out,
            contains(
              'the AAR needs minSdk 26, but android/$file sets minSdk 21',
            ),
          );
        });

        test('is quiet when the plugin covers it ($file)', () {
          for (final plugin in ['26', '30']) {
            final run = checkWith(aar: '26', plugin: plugin, groovy: groovy);
            expect(run.exitCode, exitOk, reason: '$run');
            expect(run.out, isNot(contains('needs minSdk')));
          }
        });
      }

      test('does not guess a value that is not a plain number', () {
        for (final (aar, plugin) in [
          ('26', 'flutter.minSdkVersion'),
          ('26', null),
          ('S', '21'),
        ]) {
          final run = checkWith(aar: aar, plugin: plugin);
          expect(run.out, isNot(contains('needs minSdk')), reason: '$run');
        }
      });
    });

    group('compares MinimumOSVersion with the deployment target', () {
      const slices = [
        ('ios-arm64', null, ['arm64']),
        ('ios-arm64_x86_64-simulator', 'simulator', ['arm64', 'x86_64']),
      ];
      CliRun run(
        String command, {
        required String? sdk,
        String swift = '"13.0"',
        String pod = '',
        List<(String, String?, List<String>)> slices = slices,
      }) {
        final root = fakePlugin(swiftTarget: swift, podTarget: pod);
        CliRun(root, ['generate']);
        fakeXcframework(
          p.join(root, 'ios/acme_widget/husk_vendor/AcmeWidgetSDK.xcframework'),
          minimumOs: sdk,
          slices: slices,
        );
        return CliRun(root, [command]);
      }

      test('warns for Package.swift and the podspec', () {
        final check = run(
          'check',
          sdk: '15.0',
          swift: '.v14',
          pod: "  s.platform = :ios, '13.0'",
        );
        expect(check.exitCode, exitOk, reason: '$check');
        for (final expected in [
          'needs iOS 15.0, but ios/acme_widget/Package.swift sets iOS 14.0',
          'needs iOS 15.0, but ios/acme_widget.podspec sets iOS 13.0',
          'ios-arm64 has MinimumOSVersion 15.0',
          '2 warnings',
        ]) {
          expect(check.out, contains(expected));
        }
      });

      test('is quiet when the plugin covers it or it cannot tell', () {
        for (final (sdk, swift) in [
          ('13.0', '"13.0"'),
          ('9.0', '"13.0"'),
          ('13', '.v13'),
          ('15.0', 'minimum'),
          ('later', '"13.0"'),
          (null, '"13.0"'),
        ]) {
          final check = run('check', sdk: sdk, swift: swift);
          expect(check.exitCode, exitOk, reason: '$check');
          expect(check.out, isNot(contains('needs iOS')), reason: '$check');
        }
      });

      test('ignores Mac Catalyst slices', () {
        final check = run(
          'check',
          sdk: '15.0',
          slices: [
            ('ios-arm64-maccatalyst', 'maccatalyst', ['arm64']),
          ],
        );
        expect(check.out, isNot(contains('needs iOS')));
      });

      test('doctor shows it for each slice', () {
        final doctor = run('doctor', sdk: '13.0');
        expect(doctor.out, contains(' arm64, min OS 13.0\n'));
        expect(doctor.out, contains(' arm64 x86_64, min OS 13.0\n'));
        expect(run('doctor', sdk: null).out, isNot(contains('min OS')));
      });
    });

    test('fails when a vendor binary is committed', () {
      final git = Process.runSync('git', ['--version']);
      if (git.exitCode != 0) return;
      final root = fakePlugin();
      CliRun(root, ['generate']);
      fakeAar(p.join(root, 'libs/acme-widget-3.2.0.aar'));
      Process.runSync('git', ['init', '-q'], workingDirectory: root);
      Process.runSync('git', ['add', '-A'], workingDirectory: root);
      final run = CliRun(root, ['check']);
      expect(run.exitCode, exitProblems, reason: '$run');
      expect(run.out, contains('libs/acme-widget-3.2.0.aar'));
    });

    test('--json prints sections, findings and the check exit code', () {
      final root = fakePlugin();
      final check = CliRun(root, ['check', '--json']);
      expect(check.exitCode, exitProblems, reason: '$check');
      expect(check.err, isEmpty);
      final checkJson = jsonDecode(check.out) as Map<String, dynamic>;
      expect(checkJson.keys.first, 'schemaVersion');
      expect(checkJson['schemaVersion'], 1);
      expect(checkJson['exitCode'], exitProblems);
      final findings = [
        for (final section in checkJson['sections'] as List<dynamic>)
          for (final finding
              in (section as Map<String, dynamic>)['findings'] as List<dynamic>)
            finding as Map<String, dynamic>,
      ];
      expect(findings, isNotEmpty);
      expect(
        findings.map((f) => f['level']),
        everyElement(isIn(['warning', 'error'])),
      );
      expect(
        findings.map((f) => f['message']),
        contains(contains('missing: android/husk.gradle')),
      );
      expect(findings.first['detail'], isA<List<dynamic>>());

      final doctor = CliRun(root, ['doctor', '--json']);
      expect(doctor.exitCode, exitOk, reason: '$doctor');
      final doctorJson = jsonDecode(doctor.out) as Map<String, dynamic>;
      expect(doctorJson['exitCode'], exitProblems);
      final doctorLevels = [
        for (final section in doctorJson['sections'] as List<dynamic>)
          for (final finding
              in (section as Map<String, dynamic>)['findings'] as List<dynamic>)
            (finding as Map<String, dynamic>)['level'],
      ];
      expect(doctorLevels, contains('info'));
    });
  });

  group('link and unlink', () {
    test('copy from --from or the env variable, then remove', () {
      final root = fakePlugin();
      final vendor = tempDir().path;
      fakeXcframework(p.join(vendor, 'AcmeWidgetSDK.xcframework'));
      fakeAar(p.join(vendor, 'acme-widget-3.1.0.aar'));
      fakeAar(p.join(vendor, 'acme-widget-3.2.0.aar'));
      write(root, 'android/husk_vendor/acme-widget-3.0.0.aar', 'old');

      final run = CliRun(root, ['link', '--from', vendor]);
      expect(run.exitCode, exitOk, reason: '$run');
      expect(
        exists(
          root,
          'ios/acme_widget/husk_vendor/AcmeWidgetSDK.xcframework/Info.plist',
        ),
        isTrue,
      );
      expect(
        Directory(
          p.join(root, 'android/husk_vendor'),
        ).listSync().map((e) => p.basename(e.path)),
        ['acme-widget-3.2.0.aar'],
      );

      CliRun(root, ['generate']);
      final doctor = CliRun(root, ['doctor']);
      expect(doctor.out, contains('found via ios/acme_widget/husk_vendor/'));
      expect(doctor.out, contains('version 3.2.0, static'));

      expect(CliRun(root, ['unlink']).exitCode, exitOk);
      expect(exists(root, 'ios/acme_widget/husk_vendor'), isFalse);
      expect(exists(root, 'android/husk_vendor'), isFalse);

      final viaEnv = CliRun(
        root,
        ['link'],
        environment: {'ACME_WIDGET_SDK_DIR': vendor},
      );
      expect(viaEnv.exitCode, exitOk, reason: '$viaEnv');
    });

    test('--clear-swiftpm-cache deletes only the manifest cache', () {
      if (!Platform.isMacOS) return;
      final root = fakePlugin();
      final home = tempDir().path;
      final caches = p.join(home, 'Library/Caches/org.swift.swiftpm');
      write(caches, 'manifests/manifest.db', 'x');
      write(caches, 'other/keep', 'x');
      final run = CliRun(
        root,
        ['unlink', '--clear-swiftpm-cache'],
        environment: {'HOME': home},
      );
      expect(run.out, contains('Nothing to remove'));
      fakeXcframework(
        p.join(root, 'ios/acme_widget/husk_vendor/AcmeWidgetSDK.xcframework'),
      );
      final again = CliRun(
        root,
        ['unlink', '--clear-swiftpm-cache'],
        environment: {'HOME': home},
      );
      expect(again.out, contains('Cleared the Swift Package Manager'));
      expect(Directory(p.join(caches, 'manifests')).existsSync(), isFalse);
      expect(File(p.join(caches, 'other/keep')).existsSync(), isTrue);
    });

    test('nothing to copy exits 1', () {
      final root = fakePlugin();
      expect(
        CliRun(root, ['link', '--from', tempDir().path]).exitCode,
        exitProblems,
      );
    });

    test('symlinks and permission bits survive the copy', () {
      if (Platform.isWindows) return;
      final src = tempDir().path;
      write(src, 'Versions/A/Tool', '#!/bin/sh\n');
      Process.runSync('chmod', ['755', p.join(src, 'Versions/A/Tool')]);
      Link(p.join(src, 'Versions/Current')).createSync('A');
      final dst = p.join(tempDir().path, 'copy');
      copyTree(src, dst);
      expect(Link(p.join(dst, 'Versions/Current')).targetSync(), 'A');
      expect(
        File(p.join(dst, 'Versions/A/Tool')).statSync().modeString(),
        'rwxr-xr-x',
      );
    });
  });

  test('a vendor version cannot run a ##[command] in a CI log', () {
    const version = '3.2.0 ##[error]fake';
    final root = fakePlugin();
    fakeXcframework(
      p.join(root, 'ios/acme_widget/husk_vendor/AcmeWidgetSDK.xcframework'),
      version: version,
    );
    final text = CliRun(root, ['doctor']);
    expect(text.out, contains('[error]fake'));
    expect(text.out, isNot(contains('##[')));
    final json = CliRun(root, ['doctor', '--json']);
    expect(json.out, isNot(contains('##[')));
    expect('${jsonDecode(json.out)}', contains(version));
    for (final args in [
      ['##[error]x'],
      ['doctor', '--##[error]x'],
    ]) {
      expect(CliRun(root, args).err, isNot(contains('##[')));
    }
    expect(
      CliRun('$root/##[error]x', ['doctor']).err,
      allOf(contains('does not exist'), isNot(contains('##['))),
    );
  });

  group('output that is already closed is a failure, not a crash:', () {
    // `sleep` keeps the writer behind the reader, so the pipe is closed by
    // the time the tool prints.
    for (final (name, redirect, args, code) in [
      ('--version', '', ['--version'], exitProblems),
      ('doctor', '', ['doctor'], exitProblems),
      ('doctor --json', '', ['doctor', '--json'], exitProblems),
      ('bad arguments', '2>&1 >/dev/null', ['nope'], exitUsage),
    ]) {
      test('$name exits $code', () async {
        final root = fakePlugin();
        final result = await Process.run('bash', [
          '-c',
          '{ sleep 1; "\$@" $redirect; echo "exit \$?" >&3; } 3>"\$0" | true; '
              'cat "\$0"',
          p.join(tempDir().path, 'code'),
          Platform.resolvedExecutable,
          File('bin/husk_sdk.dart').absolute.path,
          '-C',
          root,
          ...args,
        ]).timeout(const Duration(minutes: 1));
        expect(result.stdout, 'exit $code\n', reason: '${result.stderr}');
        expect(result.stderr, isNot(contains('Unhandled exception')));
      });
    }
  }, testOn: '!windows');
}
