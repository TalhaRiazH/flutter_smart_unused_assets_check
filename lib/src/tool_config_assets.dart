/// Extracts asset paths from Flutter tool YAML (launcher icons, splash, etc.).
///
/// These are real usage even when no Dart `Image.asset` reference exists.
class ToolConfigAssetExtractor {
  /// Creates an extractor.
  const ToolConfigAssetExtractor();

  static final _ext = RegExp(
    r'\.(png|jpg|jpeg|webp|gif|svg|bmp)$',
    caseSensitive: false,
  );

  /// Keys that typically point at launcher / splash / icon source images.
  static final _toolKeyPath = RegExp(
    r'^\s*(?:image_path(?:_\w+)?|image(?:_dark|_android_12|_ios)?|'
    r'branding(?:_dark)?|adaptive_icon_(?:foreground|background)|icon)\s*:\s*'
    r'''["']?([^"'\n#]+)''',
    multiLine: true,
    caseSensitive: false,
  );

  /// Any `assets/...` image path value (for dedicated tool yaml files).
  static final _anyAssetsImage = RegExp(
    r'''^\s*[\w-]+:\s*["']?(assets/[^"'\s#]+\.(?:png|jpg|jpeg|webp|gif|svg|bmp))["']?''',
    multiLine: true,
    caseSensitive: false,
  );

  /// Nested `image:` / `image_dark:` values under android_12 blocks, etc.
  static final _nestedImage = RegExp(
    r'''(?:^|\n)\s*image(?:_dark)?\s*:\s*["']?(assets/[^"'\n#]+\.(?:png|jpg|jpeg|webp|gif|svg|bmp))''',
    caseSensitive: false,
  );

  /// Paths from [yaml] content.
  ///
  /// When [dedicatedToolFile] is true (e.g. `flutter_launcher_icons.yaml`),
  /// any `assets/…` image value counts. For `pubspec.yaml`, only known
  /// launcher/splash/icon keys count — not the whole `flutter: assets:` list.
  List<String> extract(
    String yaml, {
    required bool dedicatedToolFile,
  }) {
    final out = <String>{};
    if (dedicatedToolFile) {
      for (final m in _anyAssetsImage.allMatches(yaml)) {
        out.add(_clean(m.group(1)!));
      }
    }
    for (final m in _toolKeyPath.allMatches(yaml)) {
      final raw = _clean(m.group(1)!);
      if (_looksLikeAssetFile(raw)) out.add(raw);
    }
    for (final m in _nestedImage.allMatches(yaml)) {
      out.add(_clean(m.group(1)!));
    }
    return out.toList()..sort();
  }

  String _clean(String raw) {
    var s = raw.trim();
    if ((s.startsWith('"') && s.endsWith('"')) ||
        (s.startsWith("'") && s.endsWith("'"))) {
      s = s.substring(1, s.length - 1);
    }
    return s.replaceAll('\\', '/').trim();
  }

  bool _looksLikeAssetFile(String path) {
    final lower = path.toLowerCase().replaceAll('\\', '/');
    if (!lower.contains('/')) return false;
    return _ext.hasMatch(lower);
  }
}
