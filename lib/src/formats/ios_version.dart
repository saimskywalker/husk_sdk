final _version = RegExp(r'^(\d{1,4})(?:\.(\d{1,4}))?(?:\.(\d{1,4}))?$');

// `.iOS("13.0")` or `.iOS(.v13)`. `[.iOS]` in a `.when(platforms:)`
// condition has no parentheses.
final _swiftTarget = RegExp(r'\.iOS\s*\(\s*([^)]*?)\s*\)');
final _swiftConstant = RegExp(r'^\.v(\d+)(?:_(\d+))?$');
final _swiftComment = RegExp(r'/\*[\s\S]*?\*/|(?<!:)//.*');

// `s.platform = :ios, '13.0'`, `s.ios.deployment_target = '13.0'` or
// `s.platforms = { :ios => '13.0' }`.
final _podTarget = RegExp(
  r'(?:\.platform\s*=\s*:ios\s*,'
  r'|\.ios\.deployment_target\s*='
  r'|\.platforms\s*=\s*\{[^}]*?(?::ios\s*=>|\bios:))'
  r'\s*([^\s,;}]+)',
);
final _rubyComment = RegExp(r'#(?!\{).*');
final _quoted = RegExp(r'''^(["'])(.*)\1$''');

/// [value] as `major.minor`, or `major.minor.patch` when the patch is not
/// zero. Returns null when it is not a plain version number.
String? normalizeOsVersion(String? value) {
  final m = value == null ? null : _version.firstMatch(value.trim());
  if (m == null) return null;
  final [major, minor, patch] = [
    for (var i = 1; i <= 3; i++) int.parse(m[i] ?? '0'),
  ];
  return patch == 0 ? '$major.$minor' : '$major.$minor.$patch';
}

/// Compares two versions that [normalizeOsVersion] returned.
int compareOsVersions(String a, String b) {
  final x = a.split('.').map(int.parse).toList();
  final y = b.split('.').map(int.parse).toList();
  for (var i = 0; i < 3; i++) {
    final c = (i < x.length ? x[i] : 0).compareTo(i < y.length ? y[i] : 0);
    if (c != 0) return c;
  }
  return 0;
}

/// The iOS deployment target a `Package.swift` sets in `platforms:`,
/// normalized. Returns null when it sets none, sets a value that is not a
/// plain version, or sets different ones.
String? swiftPackageIosTarget(String text) => _single([
  for (final m in _swiftTarget.allMatches(text.replaceAll(_swiftComment, '')))
    switch (_swiftConstant.firstMatch(m[1]!)) {
      final c? => normalizeOsVersion('${c[1]}.${c[2] ?? 0}'),
      null => _unquoted(m[1]!),
    },
]);

/// The iOS deployment target a podspec sets, normalized. Returns null in the
/// same cases as [swiftPackageIosTarget].
String? podspecIosTarget(String text) => _single([
  for (final m in _podTarget.allMatches(text.replaceAll(_rubyComment, '')))
    _unquoted(m[1]!),
]);

String? _unquoted(String literal) =>
    normalizeOsVersion(_quoted.firstMatch(literal)?[2]);

String? _single(List<String?> values) {
  final distinct = values.toSet();
  return distinct.length == 1 ? distinct.single : null;
}
