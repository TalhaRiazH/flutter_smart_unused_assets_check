import 'dart:io';

/// Lists files under [path] recursively that pass [include].
List<String> listFilesRecursive(
  String path, {
  required bool Function(String path) include,
}) {
  final directory = Directory(path);
  if (!directory.existsSync()) return const [];

  final out = <String>[];
  for (final entity in directory.listSync(recursive: true, followLinks: false)) {
    if (entity is! File) continue;
    final p = entity.path.replaceAll('\\', '/');
    if (include(p)) out.add(p);
  }
  return out;
}

/// Reads a UTF-8 text file.
String readFileAsString(String path) => File(path).readAsStringSync();

/// Whether [path] is an existing directory.
bool directoryExists(String path) => Directory(path).existsSync();

/// Whether [path] is an existing file.
bool fileExists(String path) => File(path).existsSync();
