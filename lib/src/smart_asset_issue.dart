/// How an asset path was classified after scanning Dart sources.
enum SmartAssetUsageKind {
  /// Loaded via a known asset API / custom [SmartAssetAnalyzerConfig.usageApis]
  /// with a resolved path (or a multi-hop field that resolves to that path).
  used,

  /// Path appears via const/map/wrapper/dynamic template, but not as a confirmed
  /// direct load — treat as a warning, not a hard unused failure.
  indirect,

  /// On disk / inventoried, with no resolved reference in Dart.
  unused,

  /// @nodoc Kept for older call sites; same as [used].
  widget,

  /// @nodoc Kept for older call sites; same as [indirect].
  referenceOnly,
}

/// Why an asset was left unused (when [SmartAssetUsageKind.unused]).
enum SmartAssetUnusedReason {
  /// No const, literal, field binding, or dynamic template matched.
  noReference,

  /// A similar stem/basename exists in Dart but extension or alias missed.
  possibleAliasOrStemMiss,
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

  /// Classification of this hit.
  final SmartAssetUsageKind kind;

  /// Short surrounding code for the report.
  final String snippet;

  @override
  String toString() => '$file:$line [${_label(kind)}] $snippet';

  static String _label(SmartAssetUsageKind kind) {
    switch (kind) {
      case SmartAssetUsageKind.used:
      case SmartAssetUsageKind.widget:
        return 'used';
      case SmartAssetUsageKind.indirect:
      case SmartAssetUsageKind.referenceOnly:
        return 'indirect';
      case SmartAssetUsageKind.unused:
        return 'unused';
    }
  }
}

/// Report for a single asset file.
class SmartAssetReport {
  /// Creates an asset report.
  const SmartAssetReport({
    required this.assetPath,
    required this.usage,
    this.references = const [],
    this.unusedReason,
    this.note,
  });

  /// Project-relative asset path (e.g. `assets/images/logo.png`).
  final String assetPath;

  /// Overall classification for this asset.
  final SmartAssetUsageKind usage;

  /// All source hits.
  final List<SmartAssetReference> references;

  /// Set when [usage] is unused.
  final SmartAssetUnusedReason? unusedReason;

  /// Human-readable hint (why unused / how matched).
  final String? note;

  /// Confirmed load via a known asset API.
  bool get isUsedInWidget =>
      usage == SmartAssetUsageKind.used || usage == SmartAssetUsageKind.widget;

  /// Safe to treat as delete-candidate (no used/indirect hits).
  bool get isLikelyUnused => usage == SmartAssetUsageKind.unused;

  @override
  String toString() {
    final buf = StringBuffer('$assetPath — ${usage.name}');
    if (note != null) buf.write(' ($note)');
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
    this.duplicateTreeHints = const [],
  });

  /// One report per discovered asset.
  final List<SmartAssetReport> reports;

  /// How many asset files were inventoried.
  final int scannedAssetCount;

  /// How many Dart files were searched.
  final int scannedDartFileCount;

  /// Suggested ignore paths for duplicate trees (e.g. bundled_media/images/).
  final List<String> duplicateTreeHints;

  /// Confirmed unused — safe CI failure candidates.
  List<SmartAssetReport> get unused => reports
      .where((r) => r.usage == SmartAssetUsageKind.unused)
      .toList(growable: false);

  /// Indirect / unresolved / const-map / dynamic-template usage.
  List<SmartAssetReport> get indirect => reports
      .where(
        (r) =>
            r.usage == SmartAssetUsageKind.indirect ||
            r.usage == SmartAssetUsageKind.referenceOnly,
      )
      .toList(growable: false);

  /// @nodoc Alias of [indirect].
  List<SmartAssetReport> get referenceOnly => indirect;

  /// Confirmed used via asset APIs.
  List<SmartAssetReport> get used => reports
      .where(
        (r) =>
            r.usage == SmartAssetUsageKind.used ||
            r.usage == SmartAssetUsageKind.widget,
      )
      .toList(growable: false);
}
