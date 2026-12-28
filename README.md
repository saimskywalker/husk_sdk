# husk_sdk

**Build a Flutter plugin, or a plain iOS or Android app, with or without a
closed-source native SDK.**

Some native SDKs come as a binary you may not commit, publish or download in
CI: an `.xcframework` for iOS and an `.aar` (or a private Maven artifact) for
Android. The project still has to build for contributors, forks and CI that
do not have it, and link the real SDK on the machines that do. husk_sdk is a
Dart command that reads a small `husk.yaml` and generates the SwiftPM,
CocoaPods, Gradle, Swift, Kotlin and Dart wiring for both cases, plus a
`check` for CI. The native build decides on the machine that runs it, so the
generated files are committed once and the vendor binary never is.

[![pub version](https://img.shields.io/pub/v/husk_sdk.svg)](https://pub.dev/packages/husk_sdk)
[![pub points](https://img.shields.io/pub/points/husk_sdk)](https://pub.dev/packages/husk_sdk/score)
[![CI](https://github.com/saimskywalker/husk_sdk/actions/workflows/ci.yml/badge.svg)](https://github.com/saimskywalker/husk_sdk/actions/workflows/ci.yml)
[![Dart](https://img.shields.io/badge/dart-%E2%89%A5%203.8-0175C2?logo=dart)](https://dart.dev/get-dart)
[![license: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](https://github.com/saimskywalker/husk_sdk/blob/main/LICENSE)

![iOS](https://img.shields.io/badge/iOS-xcframework%20%C2%B7%20SwiftPM%20%C2%B7%20CocoaPods-black?logo=apple)
![Android](https://img.shields.io/badge/Android-AAR%20%C2%B7%20Maven-3DDC84?logo=android&logoColor=white)
![runs offline](https://img.shields.io/badge/network-none-success)

![husk_sdk in a terminal: check fails because the SDK is missing, link copies the xcframework and the AAR, check passes](https://raw.githubusercontent.com/saimskywalker/husk_sdk/main/doc/images/terminal.png)

<sub>`check` and `link` on [example/acme_widget](https://github.com/saimskywalker/husk_sdk/tree/main/example/acme_widget), a plugin that wraps an invented SDK.</sub>

[Install](#install) · [What it generates](#what-it-generates) · [Commands](#commands) · [husk.yaml](#huskyaml) · [CI](#in-ci) · [Your data](#your-data) · [Upgrading to 0.3](#upgrading-to-03) · [Contributing](#contributing)

## Install

In the plugin (or app) that wraps the SDK:

```bash
dart pub add --dev husk_sdk
dart run husk_sdk init --sdk AcmeWidgetSDK --sdk-version 3.2.0 --aar 'acme-widget-*.aar'
dart run husk_sdk generate
```

Needs Dart 3.8 or newer; CI tests 3.8.0 and a current stable on Linux. The
generated files target Flutter's plugin layout (Swift Package Manager and/or
CocoaPods, Android Gradle Plugin with Kotlin) or, in
[native mode](#native-apps-no-flutter), an app with a local Swift package and
an Android app module.

On a plugin made with `flutter create --template=plugin`, those two commands
print:

```text
Wrote husk.yaml.
Next: dart run husk_sdk generate
husk_sdk generate: AcmeWidgetSDK
  updated      ios/acme_widget/Package.swift
  created      ios/acme_widget/Sources/AcmeWidgetSDKHusk/AcmeWidgetSDKHusk.swift
  created      ios/acme_widget/Sources/acme_widget/AcmeWidgetSDKHuskChannel.swift
  updated      ios/acme_widget.podspec
  created      android/husk.gradle
  updated      android/build.gradle.kts
  created      android/src/main/kotlin/com/example/acme_widget/AcmeWidgetSDKHuskChannel.kt
  created      android/src/husk/linked/kotlin/com/example/acme_widget/AcmeWidgetSDKHusk.kt
  created      android/src/husk/stub/kotlin/com/example/acme_widget/AcmeWidgetSDKHusk.kt
  created      lib/src/acme_widget_sdk_husk.g.dart
  updated      .gitignore

Wire the generated channel into the plugin class:
  iOS:     call AcmeWidgetSDKHuskChannel.register(with: registrar) in register(with:)
  Android: call AcmeWidgetSDKHuskChannel.attach(binding.binaryMessenger) in onAttachedToEngine (and detach in onDetachedFromEngine)
```

Add those two calls, commit everything, and the plugin builds without the
SDK. Running `generate` again changes nothing.

## What it generates

| Piece | With the binary | Without it |
|---|---|---|
| **SwiftPM**: a block in `Package.swift` | adds a `binaryTarget` and defines `HUSK_ACMEWIDGETSDK` | builds the `AcmeWidgetSDKHusk` stub target |
| **CocoaPods**: a block in the podspec | sets `vendored_frameworks` | nothing |
| **Gradle**: `husk.gradle`, applied from the build file | depends on the AAR (or Maven artifact), compiles `src/husk/linked/kotlin` | compiles `src/husk/stub/kotlin` |
| **Dart**: `AcmeWidgetSdkHusk.isAvailable()` | `true` | `false`, also on web, desktop and in widget tests |

Write code that touches the vendor API behind the compilation condition in
Swift, and in the `linked`/`stub` twin directories in Kotlin, which has no
`#if`:

```swift
#if HUSK_ACMEWIDGETSDK
import AcmeWidgetSDK
#endif
```

```kotlin
// src/husk/linked/kotlin/com/example/acme_widget/AcmeGreeter.kt
internal object AcmeGreeter {
    fun greeting(name: String): String? = com.acme.widget.AcmeWidget.greeting(name)
}
// src/husk/stub/kotlin/com/example/acme_widget/AcmeGreeter.kt
internal object AcmeGreeter {
    fun greeting(name: String): String? = null
}
```

In widget tests, mock the `<plugin>/husk` channel and call
`AcmeWidgetSdkHusk.resetForTesting()` between tests. Files husk_sdk owns
start with `// GENERATED by husk_sdk`; edits to your files stay between
`BEGIN husk_sdk` and `END husk_sdk` markers, and CRLF files stay CRLF.
[doc/how-it-works.md](https://github.com/saimskywalker/husk_sdk/blob/main/doc/how-it-works.md) explains each file.

### Getting the binary to the build

The first place that has it wins:

| | iOS, SwiftPM | iOS, CocoaPods | Android |
|---|---|---|---|
| 1 | | | Gradle property (`-P acmeWidgetSdkDir=...`) |
| 2 | `$ACME_WIDGET_SDK_DIR` | | `$ACME_WIDGET_SDK_DIR` |
| 3 | `ios/<plugin>/husk_vendor/` | `ios/<plugin>/husk_vendor/` | `android/husk_vendor/` |

`link` copies the binaries into the git-ignored `husk_vendor/` folders, which
every build reads; `unlink` removes them; `HUSK_SDK_DISABLE=1` forces the
stub. After either, Swift Package Manager may reuse a cached manifest (pass
`--clear-swiftpm-cache`) and CocoaPods needs `pod install`; see
[doc/traps.md](https://github.com/saimskywalker/husk_sdk/blob/main/doc/traps.md).

### Native apps (no Flutter)

`init --native` writes `mode: native`. `generate` then writes a standalone
Swift package, `ios/AcmeWidgetSDKHusk/Package.swift` (add it to the app as a
local package; `AcmeWidgetSDKHusk.isAvailable` answers in Swift), and
`android/app/husk.gradle` for the app module (`AcmeWidgetSDKHusk.IS_AVAILABLE`
in Kotlin). There is no channel or Dart class, so `plugin`, `channel`, `dart`,
`ios.podspec`, `ios.target` and `android.source_dir` do not apply. Apply
`husk.gradle` to an app module, not a library that is packaged as an AAR. A
Maven SDK adds its repository to the project, which settings with
`FAIL_ON_PROJECT_REPOS` refuse; declare it under
`dependencyResolutionManagement` instead.
[example/native_app](https://github.com/saimskywalker/husk_sdk/tree/main/example/native_app)
builds both ways in CI.

## Commands

```text
dart run husk_sdk [-C <dir>] <command> [options]
```

| Command | What it does | Exit codes |
|---|---|---|
| `init --sdk <Name>` | Writes a commented `husk.yaml`. `--sdk-version`, `--aar`, `--android-package`, `--[no-]ios`, `--[no-]android`, `--native`, `--force`. | `0`, `1` if it exists, `2` |
| `generate` | Writes or updates the generated files. `--dry-run`, `--force` (overwrite files without the generated header). | `0`, `1` if a file cannot be updated, `2` |
| `link` | Copies the binaries into `husk_vendor/`. `--from <dir>`, `--clear-swiftpm-cache`. | `0`, `1` when no platform was linked, `2` |
| `unlink` | Deletes the `husk_vendor/` folders. `--clear-swiftpm-cache`. | `0`, `2` |
| `doctor` | Prints everything it found. `--from <dir>`, `--json`. | `0`, `2` |
| `check` | Prints warnings and errors. `--from <dir>`, `--require-sdk ios\|android` (repeatable), `--json`. | `0` fine, `1` errors, `2` |

`2` always means bad arguments, a missing project directory or an invalid
`husk.yaml`. Any command exits `1` when a file it needs cannot be read or
written, or when its output is closed early (`doctor | head -1`), unless it
already failed with `2`. `--version` prints the version.

`check` fails when a generated file is missing or out of date, a plugin class
does not call the generated channel, a binary it found is broken (no device
or simulator slice, no `AndroidManifest.xml`) or its version differs from
`sdk.version`, or a vendor binary is tracked by git. It warns when the AAR
needs a higher `minSdk` than the plugin's build file sets, or a slice of the
xcframework a newer iOS than `Package.swift` or the podspec. `doctor` also
shows what it found; the iOS part, with the SDK linked in the example:

```text
iOS: AcmeWidgetSDK.xcframework
  ok    found via ios/acme_widget/husk_vendor/
         ios/acme_widget/husk_vendor/AcmeWidgetSDK.xcframework
         version 3.2.0, static
         ios-arm64                      ios             arm64, min OS 13.0
         ios-arm64_x86_64-simulator     ios simulator   arm64 x86_64, min OS 13.0
  ok    version matches husk.yaml (3.2.0)
  ok    channel registered in ios/acme_widget/Sources/acme_widget/AcmeWidgetPlugin.swift

```

`--json` prints the same report as one line:
`{"schemaVersion":1,"sections":[{"title","findings":[{"level","message","detail"}]}],"exitCode"}`,
where `exitCode` is what `check` would return.

## husk.yaml

Only `sdk.name` is required. Every other value below is the default for this
SDK name and plugin; `init` writes them as comments.

```yaml
mode: plugin                   # or native: a plain iOS/Android app
sdk:
  name: AcmeWidgetSDK          # Swift module name; required
  version: 3.2.0               # optional; check fails on a mismatch
plugin: acme_widget            # default: pubspec name
shim: AcmeWidgetSDKHusk        # generated Swift/Kotlin type and SwiftPM target
channel: acme_widget/husk      # method channel used by isAvailable()
binary:
  env: ACME_WIDGET_SDK_DIR     # directory with the vendor files
  gradle_property: acmeWidgetSdkDir
ios:                           # omit to skip iOS
  xcframework: AcmeWidgetSDK.xcframework
  package_dir: ios/acme_widget # holds Package.swift
  podspec: ios/acme_widget.podspec   # null to skip CocoaPods
  target: acme_widget          # the plugin's SwiftPM target
android:                       # omit to skip Android
  aar: 'acme-widget-*.aar'     # file name or glob; the last match by name wins
  # maven:                     # instead of aar
  #   coordinates: com.acme:widget:3.2.0
  #   url_property: acmeWidgetSdkMavenUrl
  #   url_env: ACME_WIDGET_SDK_MAVEN_URL
  #   username_property: acmeMavenUser
  #   password_property: acmeMavenPassword
  module_dir: android
  package: com.example.acme_widget   # default: namespace in build.gradle(.kts)
  source_dir: src/main/kotlin
dart:
  output: lib/src/acme_widget_sdk_husk.g.dart
  class: AcmeWidgetSdkHusk
```

Paths are relative to `husk.yaml`, may use `/` or `\`, and must stay inside
the project. Unknown keys, and values that would need escaping in generated
Swift, Ruby, Groovy, Kotlin or Dart, are rejected with exit code `2`.

## In CI

A pipeline that fetches the SDK from a private store links it and insists on
it; one without it checks that the generated files are current:

```bash
dart run husk_sdk link --from "$RUNNER_TEMP/vendor"
dart run husk_sdk check --require-sdk ios --require-sdk android
# without the SDK: generated files and wiring only
dart run husk_sdk check
```

This repository's CI builds the example app for Android on every push and
for the iOS simulator on `main`, each without and with the fake SDK, and
checks the built app for the vendor's code (Flutter 3.47.7;
[ci.yml](https://github.com/saimskywalker/husk_sdk/blob/main/.github/workflows/ci.yml)).

## Your data

husk_sdk runs in CI next to SDK credentials and on vendor files you did not
make, so it is careful with both:

- **Offline.** No network requests, no telemetry, no update check. A test
  fails the build if code that opens a connection is added. The only
  process it starts is `git ls-files`, in the project.
- **Writes only** the generated files, `husk.yaml` (`init`) and the
  `husk_vendor/` folders. `link` refuses a `husk_vendor` symbolic link that
  leads outside the project. `--clear-swiftpm-cache` deletes Swift Package
  Manager's manifest cache under `~/Library/Caches`.
- **Vendor files are read, never run or extracted.** AARs are read in
  memory; property lists, manifests and build files over 8 MB, FIFOs and
  devices are reported, not read. Nothing
  outside an xcframework is read through a symbolic link, and `link` will
  not copy an xcframework with a link that leads outside it.
- **Logs stay clean.** Paths are shown relative to the working directory.
  A Maven repository URL from the environment is shown as scheme and host
  only. Text quoted from a vendor file or `husk.yaml` cannot start a GitHub
  Actions workflow command or a new line.

Report a problem privately, as
[SECURITY.md](https://github.com/saimskywalker/husk_sdk/blob/main/SECURITY.md)
describes.

## Upgrading to 0.3

The command line, `husk.yaml` and the generated files are unchanged. If you
use husk_sdk as a Dart library:

- `HuskSpec.load(dir)` → `loadSpec(dir)`;
  `HuskSpec.parse(text, root: dir)` → `parseSpec(text, root: dir)`.
- `planFiles(spec)` → `planFiles(spec, DiskProjectFiles(spec.root))`.
- Import `package:husk_sdk/husk_sdk.dart`; files under `src/` moved.

Details in the
[CHANGELOG](https://github.com/saimskywalker/husk_sdk/blob/main/CHANGELOG.md#030).

## Contributing

Contributions are welcome. The most useful are fixes for toolchain releases
that break the generated files (a new Xcode, CocoaPods, Android Gradle Plugin
or Flutter) and `check` findings that catch a broken setup before a build
does. The issues below say what to change, where, and how to tell you are
done.

[![good first issue](https://img.shields.io/github/issues/saimskywalker/husk_sdk/good%20first%20issue?label=good%20first%20issue&color=7057ff)](https://github.com/saimskywalker/husk_sdk/issues?q=is%3Aopen+label%3A%22good+first+issue%22+label%3Aaccepted)
[![help wanted](https://img.shields.io/github/issues/saimskywalker/husk_sdk/help%20wanted?label=help%20wanted&color=008672)](https://github.com/saimskywalker/husk_sdk/issues?q=is%3Aopen+label%3A%22help+wanted%22+label%3Aaccepted)
[![documentation](https://img.shields.io/github/issues/saimskywalker/husk_sdk/documentation?label=documentation&color=0075ca)](https://github.com/saimskywalker/husk_sdk/issues?q=is%3Aopen+label%3Adocumentation+label%3Aaccepted)

### Pick something

| Label | What it means |
|---|---|
| `good first issue` | Small and self-contained. The issue names the files to touch and a "Done when" list. |
| `help wanted` | Bigger, or needs Xcode, Gradle or binary format background. Ask in the issue if anything is unclear. |
| `documentation` | Docs and examples. No Dart needed for most of them. |
| `accepted` | Ready to work on. Only issues with this label can be closed by a pull request. |

Comment on the issue before you start, so two people do not do the same work.

### Make the change

```bash
git clone https://github.com/<you>/husk_sdk && cd husk_sdk
dart pub get
dart run husk_sdk -C example/acme_widget doctor            # see it work
dart format . && dart analyze --fatal-infos && dart test   # before a PR
```

### What a pull request needs

The `PR rules` check enforces the first three:

- **`Closes #N`** pointing at an `accepted` issue, one issue per pull request.
- **A test** for every change under `lib/`, `bin/` or an example's sources. A
  bug fix comes with a test that fails without it.
- **At most 400 changed lines**, and no `// ignore:`, `@Suppress(` or
  `swiftlint:disable`.
- **Sources, not memory.** A template change links the Apple, Swift Package
  Manager, CocoaPods, Gradle or Flutter document it relies on, regenerates
  the example, and says which toolchain versions built it both ways.
  Fixtures are invented; never commit a vendor binary, not even a fake one.
- **AI use is fine.** Say which tool and model in the template's "AI use"
  section, write the description yourself, and understand every line.

[CONTRIBUTING.md](https://github.com/saimskywalker/husk_sdk/blob/main/CONTRIBUTING.md)
has the details, and
[AGENTS.md](https://github.com/saimskywalker/husk_sdk/blob/main/AGENTS.md)
is the brief to give a coding agent.

### What you can expect

A reply on new issues and pull requests within 3 days, and a review within 7
days of the checks going green. If that slips, a comment pinging the
maintainer is welcome. Please follow the
[code of conduct](https://github.com/saimskywalker/husk_sdk/blob/main/CODE_OF_CONDUCT.md).

## Trademarks

Apple, iOS, Swift and Xcode are trademarks of Apple Inc. Android and Flutter
are trademarks of Google LLC. This project is not affiliated with or
endorsed by either; the names only say which platforms the generated files
are for.

## License

MIT, see [LICENSE](https://github.com/saimskywalker/husk_sdk/blob/main/LICENSE).
