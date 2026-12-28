# Changelog

## 0.4.0

### Added

- `check` and `doctor` warn when the AAR's `minSdkVersion` is higher than the
  `minSdk` in the plugin's (or, in native mode, the app's) `build.gradle` or
  `build.gradle.kts`. The manifest merger would otherwise fail the app build
  later. Only plain numbers are compared (#3).
- `doctor` shows each xcframework slice's `MinimumOSVersion`, and `check` and
  `doctor` warn when an iOS slice's is higher than the deployment target in
  `Package.swift` or the podspec. Only plain versions are compared (#2).
- Library: `XcSlice.minimumOsVersion`.

### Fixed

- `doctor` and `check` crashed with a stack trace (exit 255) on a binary
  `Info.plist` with a date that is not a number or out of range, or with a
  string or data length near 2^63. The file is now reported as malformed.
- Every command crashed with a stack trace (exit 255) when its output was
  closed early, as in `husk_sdk doctor | head -1`. It now exits 1, or 2 when
  the arguments or `husk.yaml` were invalid.

### Security

- `##[` in quoted text, such as a version string in a vendor file, is broken
  up with a zero-width space, and written as `\u0023#[` with `--json`. GitHub
  Actions runs `##[command]` anywhere in a log line, not only at its start
  like `::command::`. Messages about bad arguments are now escaped too.

### Docs

- SECURITY.md lists 0.4.x as the supported version.

## 0.3.0

Commands, options, exit codes, `husk.yaml` keys and every generated file are
unchanged; `generate` on 0.2.0 output changes nothing. The breaking changes
are in the Dart library only. See "Upgrading to 0.3" in the README.

### Breaking

- Library: `HuskSpec.load(dir)` is now `loadSpec(dir)`, and
  `HuskSpec.parse(text, root: dir)` is now `parseSpec(text, root: dir)`.
  `HuskSpec.fromYaml(text, root:, files:)` parses without touching the disk:
  it reads `pubspec.yaml` and the Gradle build file through a
  `ProjectFiles`, which `DiskProjectFiles` backs with the file system.
- Library: `planFiles(spec)` is now `planFiles(spec, files)`, with a
  `ProjectFiles` such as `DiskProjectFiles(spec.root)`.
- Library: the source tree is layered (`formats`, `domain`, `generate`,
  `infrastructure`, `application`, `reporting`, `cli`). Import
  `package:husk_sdk/husk_sdk.dart`, not files under `src/`.

### Added

- `ProjectFiles`, `DiskProjectFiles`, `parseAndroidManifest`, `linkageOf`
  (Mach-O linkage from bytes), `renderText`, `renderJson`, `safeLine`,
  `redactUrl` and `UnsafeCopyException` are exported.

### Fixed

- `doctor` and `check` no longer hang on a binary property list whose
  objects share children (a few hundred bytes that decode to 2^60 values).
  It is reported as "property list expands too far".
- `doctor` and `check` no longer hang on a FIFO in place of an
  xcframework's `Info.plist`, its binary, an AAR or a file that `generate`
  edits (such as `Package.swift`), and no longer read a
  multi-gigabyte `Info.plist` or `/dev/zero` into memory. Files that are
  not regular, or larger than 8 MB, are reported instead.
- `check` crashed with a stack trace (exit 255) when git tracked a file
  name that is not UTF-8, or when `husk.yaml` was nested thousands of levels
  deep. A non-UTF-8 `husk.yaml` is now a spec error (exit 2), as is a
  deeply nested one.
- A `pubspec.yaml`, Gradle build file, `Package.swift` or plugin source
  that is not UTF-8 stopped `doctor` and `check` with exit 1 and no report.
  Those files are now read with invalid bytes replaced.
- `link` failed, and left a dangling `.husk-tmp` link, when the AAR in the
  vendor folder was a symbolic link. It now copies the file it points to.

### Security and privacy

- `doctor` and `check` no longer read outside the xcframework they inspect:
  a slice, `Info.plist` or binary that is a symbolic link to somewhere else
  is reported, not read.
- `link` refuses to copy an xcframework that holds an absolute symbolic
  link or one that leads outside it, which a build would otherwise follow
  into other files on the machine. It also refuses special files.
- `link` refuses to write when a `husk_vendor` folder is a symbolic link
  that leads outside the project. Before, a committed link made `link` copy
  the SDK, and delete older matching AARs, wherever it pointed.
- The text report, `link` output and `husk.yaml` errors break up lines that
  GitHub Actions would run as workflow commands, and replace line breaks and
  other control characters in quoted text. An AAR's `versionName`, an
  xcframework's version string or a value in a pull request's `husk.yaml`
  could add fake annotations, mask log output or stop command processing.
- `doctor` shows only the scheme, host and port of the Maven repository URL
  from the environment. It printed the whole URL, including a user name,
  password or token.
- Messages no longer contain absolute paths: the project, `--from` folder
  and copied files are shown relative to the working directory, and `link`
  names the SDK directory variable without printing its value.
- The `PR rules` workflow printed file names and diff lines from the pull
  request as they were, so a file named `::error title=Fake::x` ran as a
  workflow command. It now stops workflow commands while it prints them.
- `test/architecture_test.dart` fails if code outside `infrastructure/` and
  `cli/` does I/O, if anything but `infrastructure/git.dart` starts a
  process, or if anything opens a network connection.

### Docs

- README rewritten: badges, what it generates, commands and exit codes,
  `husk.yaml`, CI use, "Your data", upgrade notes and how to contribute.
- SECURITY.md listed 0.1.x as the supported version; it now lists 0.3.x
  and says what husk_sdk reads, writes and sends.
- AGENTS.md and CONTRIBUTING.md describe the new layout.
- The package description mentions native apps, which 0.2.0 added.

## 0.2.0

- `doctor` and `check` accept `--json`. It prints the same report as JSON
  (`schemaVersion` 1, `sections`, findings with `level`, `message` and `detail`, and the exit
  code `check` would use). Process exit codes are unchanged.
- Native mode for plain iOS and Android apps without Flutter: `mode: native`
  in `husk.yaml` (or `init --native`) makes `generate` write a standalone
  Swift package and a `husk.gradle` for the app module, which link the
  vendor binary when it is found and a stub otherwise. `link` and `unlink`
  work unchanged; `doctor` and `check` skip the plugin-only checks.
- Internal simplification: less code, no change in behaviour.
- The README snippet and the example plugin report a missing vendor SDK
  with the error code `vendor_sdk_missing` (was `sdk_unavailable`). The
  generated code is unchanged; plugins that copied the old code keep
  working.

## 0.1.0

First release.

- `husk.yaml` spec with defaults derived from the SDK name and the plugin
  (pubspec name, Gradle namespace); unknown keys and values that would need
  escaping in generated code are rejected.
- `init` writes a commented starter spec.
- `generate` writes, idempotently:
  - a block in `Package.swift` that adds the vendor `binaryTarget` and a
    `<Sdk>Husk` shim target when the xcframework is found, and the shim
    alone otherwise;
  - a block in the podspec that sets `vendored_frameworks` when the
    xcframework is in `husk_vendor/`;
  - `android/husk.gradle`, applied from the module's build file, that links
    the AAR (file or private Maven repository) or compiles a stub source
    set;
  - Swift and Kotlin method channel handlers and a Dart class with
    `isAvailable()`;
  - `.gitignore` (and `.pubignore`, when present) entries for the vendor
    drop folders.
- `link` / `unlink` copy the vendor binaries into git-ignored `husk_vendor/`
  folders, keeping symbolic links and permission bits;
  `--clear-swiftpm-cache` deletes Swift Package Manager's manifest cache so
  the next build notices the change.
- `doctor` reports what was found: xcframework slices, architectures,
  version and static or dynamic linkage; AAR package, version, minSdk and
  ABIs; generated file state; plugin wiring; vendor files tracked by git.
- `check` for CI: exit 0 when fine, 1 on problems, 2 on usage or spec
  errors; `--require-sdk ios|android` for builds that must link the SDK.
