import 'package:husk_sdk/src/formats/ios_version.dart';
import 'package:test/test.dart';

void main() {
  test('normalizeOsVersion accepts only plain versions', () {
    expect(normalizeOsVersion('13'), '13.0');
    expect(normalizeOsVersion(' 13.0 '), '13.0');
    expect(normalizeOsVersion('13.0.0'), '13.0');
    expect(normalizeOsVersion('12.4.1'), '12.4.1');
    for (final bad in [null, '', 'v13', '-1', '13.', '1.2.3.4', '99999']) {
      expect(normalizeOsVersion(bad), isNull, reason: bad);
    }
  });

  test('compareOsVersions compares numbers, not text', () {
    expect(compareOsVersions('9.0', '13.0'), isNegative);
    expect(compareOsVersions('13.10', '13.9'), isPositive);
    expect(compareOsVersions('13.0.1', '13.0'), isPositive);
    expect(compareOsVersions('13.0', '13.0'), 0);
  });

  test('swiftPackageIosTarget', () {
    for (final (text, target) in [
      ('platforms: [.iOS("13.0")],', '13.0'),
      ('platforms: [.macOS(.v11), .iOS(.v15)]', '15.0'),
      ('platforms: [\n  .iOS( .v12_4 )\n]', '12.4'),
      ('// .iOS("11.0")\n.iOS("13.0") // was .iOS("12.0")', '13.0'),
      ('/* .iOS("11.0") */ .iOS("13.0")', '13.0'),
      ('url: "https://example.com/x.zip"), .iOS("13.0")', '13.0'),
      ('.when(platforms: [.iOS])', null),
      ('platforms: [.macOS("11.0")]', null),
      ('.iOS(minimum)', null),
      ('.iOS("13.0") .iOS("14.0")', null),
      ('', null),
    ]) {
      expect(swiftPackageIosTarget(text), target, reason: text);
    }
  });

  test('podspecIosTarget', () {
    for (final (text, target) in [
      ("s.platform = :ios, '13.0'", '13.0'),
      ('s.platform         = :ios, "13"', '13.0'),
      ("s.ios.deployment_target = '12.4'", '12.4'),
      ("s.platforms = { :ios => '13.0', :osx => '10.15' }", '13.0'),
      ("s.platforms = { osx: '10.15', ios: '13.0' }", '13.0'),
      ("# s.platform = :ios, '11.0'\ns.platform = :ios, '13.0'", '13.0'),
      ("s.platform = :ios, '13.0'\ns.ios.deployment_target = '13'", '13.0'),
      ('s.platform = :ios', null),
      ("s.osx.deployment_target = '10.15'", null),
      ('s.ios.deployment_target = min_ios', null),
      ("s.platform = :ios, '13.0'\ns.ios.deployment_target = '14.0'", null),
      ('', null),
    ]) {
      expect(podspecIosTarget(text), target, reason: text);
    }
  });
}
