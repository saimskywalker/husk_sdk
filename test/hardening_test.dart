// Hostile or broken input: a vendor binary, a cloned project or a CI
// environment must not make husk_sdk hang, crash, read or write outside
// where it should, or print secrets and workflow commands into a log.
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:husk_sdk/husk_sdk.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'support.dart';

/// An AAR whose manifest is [manifest].
void _aar(String path, String manifest) {
  final archive = Archive()
    ..addFile(ArchiveFile.bytes('AndroidManifest.xml', manifest.codeUnits))
    ..addFile(ArchiveFile.bytes('classes.jar', [0x50, 0x4b, 0x05, 0x06]));
  File(path)
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(ZipEncoder().encode(archive));
}

/// A binary plist in which object i is a two-element array that names
/// object i + 1 twice, [levels] deep: a few hundred bytes that decode to
/// 2^levels values.
Uint8List _sharedBplist(int levels) {
  final objects = [
    for (var i = 0; i < levels - 1; i++) [0xA2, i + 1, i + 1],
    [0x51, 0x78],
  ];
  final body = BytesBuilder()..add('bplist00'.codeUnits);
  final offsets = <int>[];
  for (final o in objects) {
    offsets.add(body.length);
    body.add(o);
  }
  final table = body.length;
  for (final o in offsets) {
    body.add([o >> 8, o & 0xff]);
  }
  final trailer = ByteData(32)
    ..setUint8(6, 2)
    ..setUint8(7, 1)
    ..setUint64(8, objects.length)
    ..setUint64(16, 0)
    ..setUint64(24, table);
  body.add(trailer.buffer.asUint8List());
  return body.toBytes();
}

final _workflowCommand = RegExp(r'^\s*::', multiLine: true);

/// A path that starts at the file system root, anywhere in the text.
final _absolutePath = RegExp(r'(^|[\s(])/', multiLine: true);

void main() {
  group('vendor files', () {
    test('a binary plist with shared children fails fast', () {
      final watch = Stopwatch()..start();
      expect(() => parsePlist(_sharedBplist(60)), throwsFormatException);
      expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
    });

    test('check reports an xcframework Info.plist that expands too far', () {
      final root = fakePlugin();
      CliRun(root, ['generate']);
      final from = tempDir().path;
      File(p.join(from, 'AcmeWidgetSDK.xcframework', 'Info.plist'))
        ..createSync(recursive: true)
        ..writeAsBytesSync(_sharedBplist(60));
      final run = CliRun(root, ['check', '--from', from]);
      expect(run.exitCode, exitProblems, reason: '$run');
      expect(run.out, contains('expands too far'));
    });

    test('an oversized Info.plist is reported, not read', () {
      final root = fakePlugin();
      final from = tempDir().path;
      final plist = File(
        p.join(from, 'AcmeWidgetSDK.xcframework', 'Info.plist'),
      )..createSync(recursive: true);
      plist.openSync(mode: FileMode.write)
        ..setPositionSync(maxReadBytes + 1)
        ..writeByteSync(0x20)
        ..closeSync();
      final run = CliRun(root, ['doctor', '--from', from]);
      expect(run.out, contains('Info.plist is larger than 8 MB'));
    });

    test('a FIFO in an xcframework or in place of an AAR does not block', () {
      if (Platform.isWindows) return;
      final root = fakePlugin();
      final from = tempDir().path;
      Directory(p.join(from, 'AcmeWidgetSDK.xcframework')).createSync();
      for (final fifo in [
        p.join(from, 'AcmeWidgetSDK.xcframework', 'Info.plist'),
        p.join(from, 'acme-widget-3.2.0.aar'),
      ]) {
        expect(Process.runSync('mkfifo', [fifo]).exitCode, 0);
      }
      final run = CliRun(root, ['doctor', '--from', from]);
      expect(run.out, contains('Info.plist is not a regular file'));
      expect(run.out, contains('error not a regular file'));
    });

    test('a slice that links outside the xcframework is not read', () {
      if (Platform.isWindows) return;
      final root = fakePlugin();
      final outside = tempDir().path;
      fakeXcframework(
        p.join(outside, 'Other.xcframework'),
        version: 'SECRET-OUTSIDE',
      );
      final from = tempDir().path;
      final xc = p.join(from, 'AcmeWidgetSDK.xcframework');
      fakeXcframework(xc);
      final slice = p.join(xc, 'ios-arm64', 'AcmeWidgetSDK.framework');
      Directory(slice).deleteSync(recursive: true);
      Link(slice).createSync(
        p.join(
          outside,
          'Other.xcframework',
          'ios-arm64',
          'AcmeWidgetSDK.framework',
        ),
      );
      final run = CliRun(root, ['doctor', '--from', from]);
      expect(run.out, isNot(contains('SECRET-OUTSIDE')));
      expect(run.out, contains('leads outside the xcframework'));
    });

    test('quoted vendor text cannot run GitHub workflow commands', () {
      final root = fakePlugin();
      CliRun(root, ['generate']);
      final from = tempDir().path;
      _aar(p.join(from, 'acme-widget-3.2.0.aar'), '''
<manifest xmlns:android="http://schemas.android.com/apk/res/android"
    package="com.acme.widget"
    android:versionName="3.2.0&#10;::add-mask::x&#10;::error title=Fake::y"/>
''');
      fakeXcframework(
        p.join(from, 'AcmeWidgetSDK.xcframework'),
        version: '3.2.0\n::stop-commands::z',
      );
      for (final command in ['doctor', 'check']) {
        final run = CliRun(root, [command, '--from', from]);
        expect(run.out, contains('add-mask'), reason: '$run');
        expect(run.out, isNot(matches(_workflowCommand)), reason: '$run');
        expect(run.out, isNot(contains('\x1b')));
      }
    });
  });

  group('privacy', () {
    test('a Maven URL from the environment is shown without credentials', () {
      final root = fakePlugin(
        spec:
            'sdk: {name: AcmeWidgetSDK}\n'
            'android:\n  maven:\n    coordinates: com.example:widget:3.2.0\n',
      );
      final run = CliRun(
        root,
        ['doctor'],
        environment: {
          'ACME_WIDGET_SDK_MAVEN_URL':
              'https://ci-user:not-a-real-token@maven.example.com/t0ken/?key=abc',
        },
      );
      expect(run.out, contains('https://maven.example.com'));
      for (final secret in ['ci-user', 'not-a-real-token', 't0ken', 'abc']) {
        expect(run.out, isNot(contains(secret)));
      }
    });

    test('messages do not carry the absolute project path', () {
      final empty = tempDir().path;
      final missing = CliRun(empty, ['check']);
      expect(missing.err, contains('No husk.yaml'));
      expect(missing.err, isNot(matches(_absolutePath)));

      final root = fakePlugin();
      final from = tempDir().path;
      fakeAar(p.join(from, 'acme-widget-3.2.0.aar'));
      final link = CliRun(root, ['link', '--from', from]);
      expect(link.exitCode, exitOk, reason: '$link');
      expect('${link.out}${link.err}', isNot(matches(_absolutePath)));
    });
  });

  group('link', () {
    test('does not write through a husk_vendor link that leads outside', () {
      if (Platform.isWindows) return;
      final root = fakePlugin();
      final victim = tempDir().path;
      write(victim, 'acme-widget-1.0.0.aar', 'keep me');
      Link(p.join(root, 'android', 'husk_vendor')).createSync(victim);
      final from = tempDir().path;
      fakeAar(p.join(from, 'acme-widget-3.2.0.aar'));
      final run = CliRun(root, ['link', '--from', from]);
      expect(run.exitCode, exitProblems, reason: '$run');
      expect(run.err, contains('leads outside the project'));
      expect(Directory(victim).listSync().map((e) => p.basename(e.path)), [
        'acme-widget-1.0.0.aar',
      ]);
    });

    test('copies the file behind a symbolically linked AAR', () {
      if (Platform.isWindows) return;
      final root = fakePlugin();
      final from = tempDir().path;
      fakeAar(p.join(from, 'store', 'acme-widget-3.2.0.aar'));
      Link(
        p.join(from, 'acme-widget-3.2.0.aar'),
      ).createSync(p.join('store', 'acme-widget-3.2.0.aar'));
      final run = CliRun(root, ['link', '--from', from]);
      expect(run.exitCode, exitOk, reason: '$run');
      final copy = p.join(
        root,
        'android',
        'husk_vendor',
        'acme-widget-3.2.0.aar',
      );
      expect(FileSystemEntity.isFileSync(copy), isTrue);
      expect(FileSystemEntity.isLinkSync(copy), isFalse);
      expect(
        Directory(p.join(root, 'android', 'husk_vendor')).listSync(),
        hasLength(1),
      );
    });

    test('refuses an xcframework with a link that leads outside it', () {
      if (Platform.isWindows) return;
      for (final target in ['/etc', '../../..']) {
        final root = fakePlugin();
        final from = tempDir().path;
        final xc = p.join(from, 'AcmeWidgetSDK.xcframework');
        fakeXcframework(xc);
        Link(p.join(xc, 'ios-arm64', 'Resources')).createSync(target);
        final run = CliRun(root, ['link', '--from', from]);
        expect(run.err, contains('leads outside AcmeWidgetSDK.xcframework'));
        expect(exists(root, 'ios/acme_widget/husk_vendor'), isFalse);
      }
    });

    test('copyTree refuses a FIFO instead of blocking', () {
      if (Platform.isWindows) return;
      final src = tempDir().path;
      write(src, 'a.txt', 'x');
      Process.runSync('mkfifo', [p.join(src, 'pipe')]);
      expect(
        () => copyTree(src, p.join(tempDir().path, 'copy')),
        throwsA(isA<UnsafeCopyException>()),
      );
    });
  });

  group('broken project files', () {
    test('a file name git cannot decode does not crash check', () async {
      final root = fakePlugin();
      CliRun(root, ['generate']);
      if (Process.runSync('git', [
            'init',
            '-q',
          ], workingDirectory: root).exitCode !=
          0) {
        return;
      }
      final blob = Process.runSync('git', [
        'hash-object',
        '-w',
        'husk.yaml',
      ], workingDirectory: root).stdout.toString().trim();
      // acme-widget-\xff.aar: not UTF-8, which Linux allows in file names.
      // It goes in through the index, as raw bytes on stdin, so neither
      // this file system nor Dart's argument encoding has to accept it.
      final git = await Process.start('git', [
        'update-index',
        '--index-info',
      ], workingDirectory: root);
      git.stdin
        ..add('100644 blob $blob\tacme-widget-'.codeUnits)
        ..add([0xff])
        ..add('.aar\n'.codeUnits);
      await git.stdin.close();
      expect(await git.exitCode, 0);
      final run = CliRun(root, ['check']);
      expect(run.exitCode, exitProblems, reason: '$run');
      expect(run.out, contains('vendor binaries are tracked by git'));
    });

    test('a husk.yaml value cannot run a workflow command in an error', () {
      final root = fakePlugin(
        spec: 'sdk:\n  name: "X\\n::error title=Fake::y"\nios:\n',
      );
      final run = CliRun(root, ['check']);
      expect(run.exitCode, exitUsage, reason: '$run');
      expect(run.err, contains('error title=Fake'));
      expect(run.err, isNot(matches(_workflowCommand)));
    });

    test('a husk.yaml that is not UTF-8 is a spec error', () {
      final root = fakePlugin();
      File(
        p.join(root, 'husk.yaml'),
      ).writeAsBytesSync([...acmeSpec.codeUnits, 0x23, 0xe9, 0x0a]);
      final run = CliRun(root, ['check']);
      expect(run.exitCode, exitUsage, reason: '$run');
      expect(run.err, contains('not UTF-8'));
    });

    test('a deeply nested husk.yaml is a spec error, not a crash', () {
      final root = fakePlugin(spec: 'sdk: ${'[' * 20000}${']' * 20000}\n');
      final run = CliRun(root, ['check']);
      expect(run.exitCode, exitUsage, reason: '$run');
      // Whether 20,000 levels overflow the parser's stack depends on the
      // platform; either way the answer is a spec error.
      expect(
        run.err,
        anyOf(contains('nested too deeply'), contains('sdk: expected a map')),
      );
    });

    test('a FIFO where a generated file goes does not block check', () {
      if (Platform.isWindows) return;
      final root = fakePlugin();
      final manifest = p.join(root, 'ios/acme_widget/Package.swift');
      File(manifest).deleteSync();
      expect(Process.runSync('mkfifo', [manifest]).exitCode, 0);
      final run = CliRun(root, ['check']);
      expect(run.exitCode, exitProblems, reason: '$run');
      expect(run.out, contains('Generated files'));
    });

    test('a Package.swift that is not UTF-8 still gets a report', () {
      final root = fakePlugin();
      CliRun(root, ['generate']);
      final manifest = File(p.join(root, 'ios/acme_widget/Package.swift'));
      manifest.writeAsBytesSync([...manifest.readAsBytesSync(), 0xe9, 0x0a]);
      final run = CliRun(root, ['check']);
      expect(run.out, contains('Generated files'), reason: '$run');
      expect(run.out, contains('Package.swift: cannot read'));
      expect(run.err, isEmpty);
    });
  });
}
