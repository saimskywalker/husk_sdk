import 'dart:convert';

import '../domain/report.dart';

/// The findings of [section] that a report shows: `check` ([strict]) keeps
/// warnings and errors, `doctor` keeps all.
List<Finding> visibleFindings(Section section, {required bool strict}) => strict
    ? section.findings
          .where((f) => f.level.index >= Level.warning.index)
          .toList()
    : section.findings;

/// The number of findings at [level] in [sections], shown or not.
int countLevel(List<Section> sections, Level level) => [
  for (final s in sections)
    for (final f in s.findings)
      if (f.level == level) f,
].length;

/// The text report of `doctor` or `check` ([strict]), under [heading].
///
/// Findings quote vendor files (manifest attributes, plist strings, file
/// names), so every line goes through [safeLine].
String renderText(
  List<Section> sections, {
  required String heading,
  required bool strict,
}) {
  final b = StringBuffer()..writeln(safeLine(heading));
  for (final s in sections) {
    final shown = visibleFindings(s, strict: strict);
    if (shown.isEmpty) continue;
    b
      ..writeln()
      ..writeln(safeLine(s.title));
    for (final f in shown) {
      b.writeln(safeLine('  ${_tag(f.level)} ${f.message}'));
      for (final d in f.detail) {
        b.writeln(safeLine('         $d'));
      }
    }
  }
  final errors = countLevel(sections, Level.error);
  final warnings = countLevel(sections, Level.warning);
  b
    ..writeln()
    ..write(
      '$errors error${errors == 1 ? '' : 's'}, '
      '$warnings warning${warnings == 1 ? '' : 's'}.',
    );
  return b.toString();
}

/// The JSON report: `schemaVersion` 1, the visible sections, and
/// [exitCode], the code `check` would use. JSON escapes control
/// characters, and `##[` (see [safeLine]) is escaped, so the encoded report
/// is a single safe line.
String renderJson(
  List<Section> sections, {
  required bool strict,
  required int exitCode,
}) => jsonEncode({
  'schemaVersion': 1,
  'sections': [
    for (final s in sections)
      if (visibleFindings(s, strict: strict).isNotEmpty)
        {
          'title': s.title,
          'findings': [
            for (final f in visibleFindings(s, strict: strict))
              {'level': f.level.name, 'message': f.message, 'detail': f.detail},
          ],
        },
  ],
  'exitCode': exitCode,
}).replaceAll('##[', r'\u0023#[');

final _control = RegExp(r'[\x00-\x08\x0a-\x1f\x7f-\x9f  ]');
final _commandStart = RegExp(r'^(\s*):(?=:)');

/// [text] made safe to print as one line of a terminal or CI log.
///
/// Control characters (line breaks, escape sequences) become U+FFFD, so
/// quoted text cannot start a new line or recolour the terminal. A line
/// that would start with `::` after leading whitespace, which the GitHub
/// Actions runner executes as a workflow command (`::error::`,
/// `::add-mask::`, `::stop-commands::`), is broken up with a zero-width
/// space. So is `##[` anywhere, because the runner also executes
/// `##[command]` in the middle of a line.
String safeLine(String text) => text
    .replaceAll(_control, '�')
    .replaceAll('##[', '#\u200b#[')
    .replaceFirstMapped(_commandStart, (m) => '${m[1]}:​');

String _tag(Level level) => switch (level) {
  Level.ok => 'ok   ',
  Level.info => 'info ',
  Level.warning => 'warn ',
  Level.error => 'error',
};
