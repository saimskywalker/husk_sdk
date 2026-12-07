// `minSdk = …`, `minSdkVersion(…)`, `minSdk …` or `minSdkVersion …` at the
// start of a line. The value is the rest of the line.
final _minSdk = RegExp(
  r'^[ \t]*minSdk(?:Version)?(?:[ \t]*=[ \t]*|[ \t]*\([ \t]*|[ \t]+)(.*)$',
  multiLine: true,
);
final _trailingComment = RegExp(r'\s*//.*$');
final _plainNumber = RegExp(r'^\d{1,4}$');

/// The `minSdk` a Gradle build file sets, when it is a plain number.
///
/// Reads the Kotlin DSL (`minSdk = 24`, `minSdkVersion(24)`) and Groovy
/// (`minSdk 24`, `minSdkVersion 24`). Returns null when the file sets none,
/// sets a value that is not a plain number (such as
/// `flutter.minSdkVersion`), or sets different values, for example per
/// product flavor: a guess there would be wrong as often as right.
int? gradleMinSdk(String text) {
  final values = <int?>{};
  for (final m in _minSdk.allMatches(text)) {
    var value = m.group(1)!.replaceFirst(_trailingComment, '').trim();
    if (value.endsWith(')')) {
      value = value.substring(0, value.length - 1).trim();
    }
    values.add(_plainNumber.hasMatch(value) ? int.parse(value) : null);
  }
  return values.length == 1 ? values.single : null;
}

/// [value] as an API level, when it is a plain number.
int? apiLevel(String? value) =>
    value != null && _plainNumber.hasMatch(value.trim())
    ? int.parse(value.trim())
    : null;
