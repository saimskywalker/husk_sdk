import 'package:husk_sdk/src/formats/gradle.dart';
import 'package:test/test.dart';

void main() {
  group('gradleMinSdk', () {
    test('reads the Kotlin DSL and Groovy forms', () {
      for (final line in [
        'minSdk = 24',
        'minSdk=24',
        'minSdkVersion(24)',
        'minSdkVersion = 24',
        'minSdk 24',
        'minSdkVersion 24',
        'minSdk = 24 // the vendor needs 24',
        '\tminSdkVersion 24\r',
      ]) {
        expect(
          gradleMinSdk('android {\n  defaultConfig {\n    $line\n  }\n}\n'),
          24,
          reason: line,
        );
      }
    });

    test('returns null when it cannot tell', () {
      for (final text in [
        '',
        'android { namespace = "com.example" }',
        'minSdk = flutter.minSdkVersion',
        'minSdkVersion flutter.minSdkVersion',
        'minSdk = libs.versions.minSdk.get().toInt()',
        'minSdkPreview = "S"',
        '// minSdk = 24',
        'minSdk = -1',
        'minSdk = 99999999999999999999',
        // Different values, for example per flavor.
        'defaultConfig { }\nminSdk = 21\nminSdk = 26',
        'minSdk = flutter.minSdkVersion\nminSdk = 26',
      ]) {
        expect(gradleMinSdk(text), isNull, reason: text);
      }
    });

    test('the same value set twice is still that value', () {
      expect(gradleMinSdk('minSdk = 23\nminSdkVersion 23'), 23);
    });
  });

  test('apiLevel accepts only plain numbers', () {
    expect(apiLevel('21'), 21);
    expect(apiLevel(' 21 '), 21);
    for (final bad in [null, '', 'S', '21.0', '-1', '\${minSdk}']) {
      expect(apiLevel(bad), isNull, reason: bad);
    }
  });
}
