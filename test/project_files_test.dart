// The spec and the generated file plan read the project only through
// ProjectFiles, so they can run on a project held in memory.
import 'package:husk_sdk/husk_sdk.dart';
import 'package:test/test.dart';

class _MemoryFiles implements ProjectFiles {
  _MemoryFiles(this.files);

  final Map<String, String> files;

  @override
  bool fileExists(String relative) => files.containsKey(relative);

  @override
  bool directoryExists(String relative) =>
      files.keys.any((f) => f.startsWith('$relative/'));

  @override
  String? readText(String relative) => files[relative];
}

void main() {
  final project = _MemoryFiles({
    'pubspec.yaml': 'name: acme_widget\n',
    'ios/acme_widget.podspec': 'Pod::Spec.new do |s|\nend\n',
    'android/build.gradle': "android {\n    namespace 'com.example.acme'\n}\n",
  });

  test('fromYaml takes its defaults from ProjectFiles', () {
    final spec = HuskSpec.fromYaml(
      'sdk: {name: AcmeWidgetSDK}\nios:\nandroid:\n',
      root: '/nowhere',
      files: project,
    );
    expect(spec.plugin, 'acme_widget');
    expect(spec.ios!.podspec, 'ios/acme_widget.podspec');
    expect(spec.android!.kotlinPackage, 'com.example.acme');
  });

  test('planFiles follows the build files that exist', () {
    final spec = HuskSpec.fromYaml(
      'sdk: {name: AcmeWidgetSDK}\nios:\nandroid:\n',
      root: '/nowhere',
      files: project,
    );
    final paths = planFiles(spec, project).map((f) => f.path);
    expect(paths, contains('android/build.gradle'));
    expect(paths, isNot(contains('android/build.gradle.kts')));
    expect(paths, contains('ios/acme_widget.podspec'));
    expect(paths, isNot(contains('.pubignore')));
  });

  test('redactUrl keeps only the scheme, host and port', () {
    expect(
      redactUrl('https://u:p@maven.example.com:8443/x/y?k=v'),
      'https://maven.example.com:8443 (rest not shown)',
    );
    expect(redactUrl('https://maven.example.com'), 'https://maven.example.com');
    expect(redactUrl('not a url'), '(set, not shown)');
  });

  test('safeLine keeps a quoted value on one line and out of the runner', () {
    expect(safeLine('a\nb\x1b[31m'), 'a�b�[31m');
    expect(safeLine('   ::error::x'), '   :​:error::x');
    expect(safeLine('version 1::2'), 'version 1::2');
    expect(safeLine('\u00a0\u3000::error::x'), isNot(contains('::error')));
  });

  test('safeLine breaks up ##[command] anywhere in a line', () {
    expect(safeLine('version ##[error]x'), 'version #\u200b#[error]x');
    expect(safeLine('###[a]##[b]'), isNot(contains('##[')));
    expect(safeLine('issue #1 ##2 [x]'), 'issue #1 ##2 [x]');
  });
}
