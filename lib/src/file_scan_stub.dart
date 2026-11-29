/// Web / WASM stub.
List<String> listFilesRecursive(
  String path, {
  required bool Function(String path) include,
}) {
  throw UnsupportedError(
    'Filesystem scanning requires dart:io. Run via `dart run` on VM.',
  );
}

/// Web / WASM stub.
String readFileAsString(String path) {
  throw UnsupportedError('Reading files requires dart:io.');
}

/// Web / WASM stub.
bool directoryExists(String path) => false;

/// Web / WASM stub.
bool fileExists(String path) => false;
