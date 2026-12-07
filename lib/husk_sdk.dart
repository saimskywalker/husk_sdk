/// Build Flutter plugins with or without a closed-source native SDK.
///
/// Most people use the command line tool (`dart run husk_sdk`). This
/// library exposes the same pieces for scripts and tests: load a
/// `HuskSpec` with `loadSpec`, plan the generated files with `planFiles`
/// and write them with `applyPlan`, inspect vendor binaries, and build the
/// `doctor` / `check` report with `diagnose`.
///
/// `HuskSpec.fromYaml` and `planFiles` do no I/O of their own: they read
/// the project through a `ProjectFiles`, which `DiskProjectFiles` backs
/// with the file system and a test can back with a map.
library;

export 'src/application/diagnose.dart' show diagnose, platforms, redactUrl;
export 'src/cli/cli.dart' show exitOk, exitProblems, exitUsage, runCli;
export 'src/domain/names.dart' show dropDirName, normalizeRelative;
export 'src/domain/project_files.dart' show ProjectFiles;
export 'src/domain/report.dart' show Finding, Level, Section;
export 'src/domain/spec.dart'
    show
        AndroidSpec,
        DartSpec,
        HuskSpec,
        IosSpec,
        MavenSpec,
        SpecException,
        specFileName;
export 'src/formats/android_manifest.dart'
    show AndroidManifestInfo, parseAndroidManifest;
export 'src/formats/macho.dart' show Linkage, ReadAt, linkageOf;
export 'src/formats/plist.dart' show parsePlist;
export 'src/generate/plan.dart'
    show
        BlockEdit,
        InsertAt,
        OwnedFile,
        PlanException,
        PlannedFile,
        generatedMarker;
export 'src/generate/templates.dart' show disableEnvVar, planFiles;
export 'src/infrastructure/aar.dart' show AarInfo, inspectAar;
export 'src/infrastructure/disk_files.dart' show DiskProjectFiles, maxReadBytes;
export 'src/infrastructure/plan_writer.dart'
    show FileOutcome, FileStatus, applyPlan;
export 'src/infrastructure/spec_loader.dart' show loadSpec, parseSpec;
export 'src/infrastructure/vendor_copy.dart'
    show
        LinkResult,
        UnsafeCopyException,
        clearSwiftPmManifestCache,
        copyTree,
        link,
        unlink;
export 'src/infrastructure/xcframework.dart'
    show XcSlice, XcframeworkInfo, detectLinkage, inspectXcframework;
export 'src/reporting/report_renderer.dart'
    show renderJson, renderText, safeLine;
export 'src/version.dart' show packageVersion;
