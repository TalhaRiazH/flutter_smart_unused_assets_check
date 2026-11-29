import 'file_scan_stub.dart' if (dart.library.io) 'file_scan_io.dart' as fs;

/// Configuration for [SmartAssetAnalyzer].
///
/// Designed for **any** Flutter app — not one project's layout. Prefer narrow
/// dynamic templates and evidence-based tiers over shielding whole asset trees.
class SmartAssetAnalyzerConfig {
  /// Creates analyzer options.
  const SmartAssetAnalyzerConfig({
    this.usageApis = const [],
    this.pathAliases = const {},
    this.ignorePaths = const [],
    this.failOnIndirect = false,
    this.failOnUnresolved = false,
    this.assetTypes = const [],
    this.assumeFolderUsedIfTemplate = true,
    this.minTemplateDirDepth = 3,
    this.pathFieldNames = defaultPathFields,
  });

  /// Extra constructors / APIs that load assets (in addition to built-ins /
  /// name heuristics like `*Image(`).
  final List<String> usageApis;

  /// Map logical path prefixes to on-disk prefixes.
  final Map<String, String> pathAliases;

  /// Asset path prefixes to skip during inventory (project-relative).
  final List<String> ignorePaths;

  /// When `true`, CLI exits `1` for unresolved (legacy name: indirect) too.
  final bool failOnIndirect;

  /// When `true`, CLI exits `1` for [SmartAssetUsageKind.unresolved] too.
  final bool failOnUnresolved;

  /// Optional type filters: `images`, `svg`, `audio`, `lottie`, `rive`, `json`.
  final List<String> assetTypes;

  /// When `true`, **narrow** dynamic templates mark matching files as
  /// [SmartAssetUsageKind.likelyUsed] (never broad pack roots).
  final bool assumeFolderUsedIfTemplate;

  /// Minimum path segments for a dynamic template directory to be accepted.
  ///
  /// Default `3` means `assets/images/animals/` is OK, but `assets/images/`
  /// and `assets/bundled_media/` are rejected as too broad.
  final int minTemplateDirDepth;

  /// Constructor / model field names treated as asset path carriers.
  final List<String> pathFieldNames;

  /// Default model / named-arg fields that carry asset paths.
  static const List<String> defaultPathFields = [
    'path',
    'imagePath',
    'imageAsset',
    'assetPath',
    'asset',
    'iconPath',
    'svgPath',
    'audioPath',
    'audioAsset',
    'lottiePath',
    'coverPath',
    'thumbnail',
    'thumbPath',
    'file',
    'src',
    'url',
  ];

  /// Extensions for [assetTypes] (or full default set when empty).
  Set<String> resolvedExtensions({
    Set<String> fallback = const {
      '.png',
      '.jpg',
      '.jpeg',
      '.gif',
      '.webp',
      '.bmp',
      '.svg',
      '.json',
      '.riv',
      '.mp3',
      '.wav',
      '.m4a',
    },
  }) {
    if (assetTypes.isEmpty) return fallback;
    const map = <String, Set<String>>{
      'images': {'.png', '.jpg', '.jpeg', '.gif', '.webp', '.bmp'},
      'image': {'.png', '.jpg', '.jpeg', '.gif', '.webp', '.bmp'},
      'svg': {'.svg'},
      'svgs': {'.svg'},
      'audio': {'.mp3', '.wav', '.m4a', '.aac', '.ogg'},
      'lottie': {'.json'},
      'json': {'.json'},
      'rive': {'.riv'},
    };
    final out = <String>{};
    for (final t in assetTypes) {
      final exts = map[t.toLowerCase().trim()];
      if (exts != null) out.addAll(exts);
    }
    return out.isEmpty ? fallback : out;
  }

  /// Merge [overlay] on top of this (CLI flags accumulate / override).
  SmartAssetAnalyzerConfig merge(SmartAssetAnalyzerConfig overlay) {
    return SmartAssetAnalyzerConfig(
      usageApis: {...usageApis, ...overlay.usageApis}.toList(),
      pathAliases: {...pathAliases, ...overlay.pathAliases},
      ignorePaths: {...ignorePaths, ...overlay.ignorePaths}.toList(),
      failOnIndirect: failOnIndirect || overlay.failOnIndirect,
      failOnUnresolved: failOnUnresolved || overlay.failOnUnresolved,
      assetTypes:
          overlay.assetTypes.isNotEmpty ? overlay.assetTypes : assetTypes,
      assumeFolderUsedIfTemplate: overlay.assumeFolderUsedIfTemplate,
      minTemplateDirDepth: overlay.minTemplateDirDepth != 3
          ? overlay.minTemplateDirDepth
          : minTemplateDirDepth,
      pathFieldNames: overlay.pathFieldNames != defaultPathFields
          ? overlay.pathFieldNames
          : pathFieldNames,
    );
  }

  /// Load `unused_assets.yaml` (minimal YAML subset). Returns `null` if missing.
  static SmartAssetAnalyzerConfig? loadFromFile(String path) {
    if (!fs.fileExists(path)) return null;
    return parseYamlSubset(fs.readFileAsString(path));
  }

  /// Parse a minimal YAML subset used by this package.
  static SmartAssetAnalyzerConfig parseYamlSubset(String source) {
    final usageApis = <String>[];
    final ignorePaths = <String>[];
    final pathAliases = <String, String>{};
    final assetTypes = <String>[];
    var failOnIndirect = false;
    var failOnUnresolved = false;
    var assumeFolder = true;
    var minDepth = 3;
    final pathFields = <String>[];

    String? listKey;
    var inAliases = false;

    for (var raw in source.split('\n')) {
      final comment = raw.indexOf('#');
      if (comment >= 0) raw = raw.substring(0, comment);
      if (raw.trim().isEmpty) continue;

      final listItem = RegExp(r'^\s+-\s+(.+)$').firstMatch(raw);
      if (listItem != null && listKey != null) {
        final v = _stripQuotes(listItem.group(1)!.trim());
        if (listKey == 'usage_apis') {
          usageApis.add(v);
        } else if (listKey == 'ignore_paths') {
          ignorePaths.add(v);
        } else if (listKey == 'asset_types') {
          assetTypes.addAll(
            v.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty),
          );
        } else if (listKey == 'path_field_names') {
          pathFields.add(v);
        }
        continue;
      }

      final mapItem = RegExp(r'^\s+(.+?)\s*:\s*(.+)$').firstMatch(raw);
      if (mapItem != null && inAliases) {
        pathAliases[_stripQuotes(mapItem.group(1)!.trim())] =
            _stripQuotes(mapItem.group(2)!.trim());
        continue;
      }

      listKey = null;
      inAliases = false;

      final kv = RegExp(r'^([A-Za-z_][\w]*)\s*:\s*(.*)$').firstMatch(raw);
      if (kv == null) continue;
      final key = kv.group(1)!;
      final value = kv.group(2)!.trim();

      if (key == 'usage_apis' || key == 'usageApis') {
        if (value.isEmpty) {
          listKey = 'usage_apis';
        } else {
          usageApis.addAll(_csv(value));
        }
      } else if (key == 'ignore_paths' || key == 'ignorePaths') {
        if (value.isEmpty) {
          listKey = 'ignore_paths';
        } else {
          ignorePaths.addAll(_csv(value));
        }
      } else if (key == 'path_aliases' || key == 'pathAliases') {
        inAliases = true;
      } else if (key == 'asset_types' ||
          key == 'types' ||
          key == 'assetTypes') {
        if (value.isEmpty) {
          listKey = 'asset_types';
        } else {
          assetTypes.addAll(_csv(value));
        }
      } else if (key == 'path_field_names' || key == 'pathFieldNames') {
        if (value.isEmpty) {
          listKey = 'path_field_names';
        } else {
          pathFields.addAll(_csv(value));
        }
      } else if (key == 'fail_on_indirect' || key == 'failOnIndirect') {
        failOnIndirect = value.toLowerCase() == 'true';
      } else if (key == 'fail_on_unresolved' || key == 'failOnUnresolved') {
        failOnUnresolved = value.toLowerCase() == 'true';
      } else if (key == 'assume_folder_used_if_template' ||
          key == 'assumeFolderUsedIfTemplate') {
        assumeFolder = value.toLowerCase() != 'false';
      } else if (key == 'min_template_dir_depth' ||
          key == 'minTemplateDirDepth') {
        minDepth = int.tryParse(value) ?? 3;
      }
    }

    return SmartAssetAnalyzerConfig(
      usageApis: usageApis,
      pathAliases: pathAliases,
      ignorePaths: ignorePaths,
      failOnIndirect: failOnIndirect,
      failOnUnresolved: failOnUnresolved,
      assetTypes: assetTypes,
      assumeFolderUsedIfTemplate: assumeFolder,
      minTemplateDirDepth: minDepth,
      pathFieldNames: pathFields.isEmpty ? defaultPathFields : pathFields,
    );
  }

  static String _stripQuotes(String s) {
    if ((s.startsWith('"') && s.endsWith('"')) ||
        (s.startsWith("'") && s.endsWith("'"))) {
      return s.substring(1, s.length - 1);
    }
    return s;
  }

  static List<String> _csv(String value) => value
      .split(',')
      .map(_stripQuotes)
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();
}
