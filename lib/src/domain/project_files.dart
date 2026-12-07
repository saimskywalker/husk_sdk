/// Read access to the project's own files, for the code that has no I/O of
/// its own: spec defaults (pubspec name, Gradle namespace) and the plan of
/// generated files (which build files exist).
///
/// Paths are POSIX and relative to the project directory.
abstract interface class ProjectFiles {
  /// Whether [relative] is a file (following symbolic links).
  bool fileExists(String relative);

  /// Whether [relative] is a directory (following symbolic links).
  bool directoryExists(String relative);

  /// The text of the regular file at [relative], or null when it is
  /// missing or cannot be read. Bytes that are not UTF-8 become U+FFFD.
  String? readText(String relative);
}
