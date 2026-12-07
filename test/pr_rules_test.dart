// The PR rules workflow prints file names and diff lines from the pull
// request. Run its lint suppression step on a crafted file list and check
// that nothing from the PR reaches the log as a workflow command.
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

import 'support.dart';

bool _has(String tool) =>
    Process.runSync('sh', ['-c', 'command -v $tool']).exitCode == 0;

void main() {
  test('the lint suppression step cannot run PR text as a command', () {
    if (Platform.isWindows || !['bash', 'jq', 'openssl'].every(_has)) return;
    final workflow =
        loadYaml(File('.github/workflows/pr-rules.yml').readAsStringSync())
            as YamlMap;
    final jobs = workflow['jobs'] as YamlMap;
    final steps = (jobs['rules'] as YamlMap)['steps'] as YamlList;
    final step = steps.cast<YamlMap>().firstWhere(
      (s) => '${s['name']}'.startsWith('No lint suppressions'),
    );
    final temp = tempDir().path;
    File(p.join(temp, 'files.json')).writeAsStringSync(
      jsonEncode([
        {
          'filename': 'lib/::error title=Fake::from-a-name.dart',
          // Split so this file's own diff does not trip the step it tests.
          'patch':
              '+// '
              'ignore: x\n+::warning::from-a-line // '
              'ignore: y',
        },
      ]),
    );
    final run = Process.runSync(
      'bash',
      ['-c', step['run'] as String],
      environment: {'RUNNER_TEMP': temp},
    );
    expect(run.exitCode, 1, reason: '${run.stdout}${run.stderr}');

    final lines = LineSplitter.split(run.stdout as String).toList();
    final stop = lines.indexWhere((l) => l.startsWith('::stop-commands::'));
    expect(stop, greaterThan(0), reason: lines.join('\n'));
    final token = lines[stop].substring('::stop-commands::'.length);
    expect(token, hasLength(32));
    final resume = lines.indexOf('::$token::');
    expect(resume, greaterThan(stop));
    // Every line outside the stopped region that looks like a command is
    // the step's own.
    for (final (i, line) in lines.indexed) {
      if (i >= stop && i <= resume) continue;
      if (line.trimLeft().startsWith('::')) {
        expect(
          line,
          startsWith('::error title=Lint suppression::'),
          reason: 'line $i: $line',
        );
      }
    }
    final quoted = lines.sublist(stop + 1, resume).join('\n');
    expect(quoted, contains('from-a-name'));
    expect(quoted, contains('from-a-line'));
  });
}
