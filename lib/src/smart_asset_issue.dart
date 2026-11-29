/// How an asset path was found in source.
enum SmartAssetUsageKind {
  /// Used inside Image.asset / AssetImage / SvgPicture.asset / similar APIs.
  widget,

  /// Path string appears in Dart, but not next to an asset widget API.
  referenceOnly,

  /// Declared / on disk but never mentioned in project Dart sources.
  unused,
}

/// One place an asset path was seen in source.
class SmartAssetReference {
  /// Creates a source hit.
  const SmartAssetReference({
    required this.file,
    required this.line,
    required this.kind,
    required this.snippet,
  });

  /// Relative path of the Dart file.
  final String file;

  /// 1-based line number.
  final int line;

  /// Whether this hit looks like a real widget load.
  final SmartAssetUsageKind kind;

  /// Short surrounding code for the report.
  final String snippet;

  @override
  String toString() => '$file:$line [$kind] $snippet';
}

/// Report for a single asset file.
class SmartAssetReport {
  /// Creates an asset report.
  const SmartAssetReport({
    required this.assetPath,
    required this.usage,
    this.references = const [],
  });

  /// Project-relative asset path (e.g. `assets/images/logo.png`).
  final String assetPath;

  /// Overall classification for this asset.
  final SmartAssetUsageKind usage;

  /// All source hits (widget + reference-only).
  final List<SmartAssetReference> references;

  /// Whether the asset is loaded by an image/SVG-style API somewhere.
  bool get isUsedInWidget => usage == SmartAssetUsageKind.widget;

  /// Whether the asset can be deleted safely (no widget use).
  bool get isLikelyUnused => usage != SmartAssetUsageKind.widget;

  @override
  String toString() {
    final buf = StringBuffer('$assetPath — ${usage.name}');
    for (final ref in references) {
      buf.writeln();
      buf.write('  • $ref');
    }
    return buf.toString();
  }
}

/// Full scan result for a project.
class SmartAssetScanResult {
  /// Creates a scan result.
  const SmartAssetScanResult({
    required this.reports,
    required this.scannedAssetCount,
    required this.scannedDartFileCount,
  });

  /// One report per discovered asset.
  final List<SmartAssetReport> reports;

  /// How many asset files were inventoried.
  final int scannedAssetCount;

  /// How many Dart files were searched.
  final int scannedDartFileCount;

  /// Assets never loaded via Image / SVG / AssetImage APIs.
  List<SmartAssetReport> get unused => reports
      .where((r) => r.usage == SmartAssetUsageKind.unused)
      .toList(growable: false);

  /// Path string found, but not in a widget API.
  List<SmartAssetReport> get referenceOnly => reports
      .where((r) => r.usage == SmartAssetUsageKind.referenceOnly)
      .toList(growable: false);

  /// Properly used in an asset widget API.
  List<SmartAssetReport> get used => reports
      .where((r) => r.usage == SmartAssetUsageKind.widget)
      .toList(growable: false);
}
