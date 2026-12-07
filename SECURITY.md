# Security policy

## Supported versions

Fixes land on the latest minor release only.

| Version | Supported |
|---|---|
| 0.3.x | Yes |
| Older | No |

## What husk_sdk reads, writes and sends

- **Network:** nothing. No requests, telemetry or update checks.
  `test/architecture_test.dart` fails if code that opens a connection is
  added. The only process it starts is `git ls-files`, in the project.
- **Reads:** `husk.yaml`, `pubspec.yaml`, the plugin's build files and
  sources, and the vendor xcframework and AAR it finds (in `husk_vendor/`,
  `--from` or the folder named by the spec's environment variable). It reads
  regular files of at most 8 MB, and nothing outside an xcframework through
  a symbolic link. AARs are read in memory, never extracted.
- **Writes:** the generated files inside the project, `husk.yaml` (`init`),
  the `husk_vendor/` folders (`link`, `unlink`), and with
  `--clear-swiftpm-cache` it deletes Swift Package Manager's manifest cache
  under `~/Library/Caches/org.swift.swiftpm/manifests`.
- **Prints:** project-relative paths, and only the scheme and host of a
  Maven repository URL. Text quoted from vendor files cannot start a GitHub
  Actions workflow command.

## Reporting a vulnerability

`husk_sdk` reads `husk.yaml`, xcframework property lists and AAR archives,
writes build files that Xcode, CocoaPods and Gradle execute, and copies
vendor binaries, often in CI. A crafted spec, property list or archive that
makes it hang, crash in an exploitable way, read or write outside the
project, or inject code into a generated build file is a security problem.

Please report privately: open this repository's **Security** tab and choose
**Report a vulnerability**. This creates a private advisory that only you and
the maintainer can see.

Do **not** open a public issue, pull request or discussion for a
vulnerability.

Useful things to include:

- the package version, `dart --version` and the host OS
- the exact command you ran
- a minimal project or file that reproduces it (invented, never a real
  vendor SDK or a real project's configuration)
- what an attacker could achieve, and any fix you have in mind

## What to expect

You will usually get a first reply within a week. Once the issue is
confirmed, a fix is prepared in the private advisory, released, and the
advisory is published with credit to you unless you prefer otherwise.
