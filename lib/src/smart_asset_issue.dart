/// Confidence tier for an inventoried asset.
///
/// Order of strength: [used] > [likelyUsed] > [unresolved] > [unused].
enum SmartAssetUsageKind {
  /// Confirmed load via a known / heuristic asset API (incl. multi-hop).
  used,

  /// Narrow dynamic template match only (no file:line path hit).
  ///
  /// Not a delete candidate, but also not proof of use.
  likelyUsed,

  /// Path/const/field evidence exists, but no confirmed loader API.
  unresolved,

  /// No resolved evidence — safe delete candidate for CI.
  unused,

  /// @nodoc Legacy alias of [used].
  widget,

  /// @nodoc Legacy alias of [unresolved].
  indirect,

  /// @nodoc Legacy alias of [unresolved].
  referenceOnly,
}

/// Why an asset was left unused (when [SmartAssetUsageKind.unused]).
enum SmartAssetUnusedReason {
  /// No const, literal, field binding, or narrow template matched.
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
    this.templateOnly = false,
  });

  /// Relative path of the Dart file (or synthetic marker).
  final String file;

  /// 1-based line number (`0` for synthetic hits).
  final int line;

  /// Classification of this hit.
  final SmartAssetUsageKind kind;

  /// Short surrounding code for the report.
  final String snippet;

  /// True when this hit came only from a dynamic template (no source line).
  final bool templateOnly;

  /// Real file:line evidence (not synthetic template / binding markers).
  bool get hasSourceEvidence =>
      line > 0 && !file.startsWith('(') && !templateOnly;

  @override
  String toString() => '$file:$line [${_label(kind)}] $snippet';

  static String _label(SmartAssetUsageKind kind) {
    switch (kind) {
      case SmartAssetUsageKind.used:
      case SmartAssetUsageKind.widget:
        return 'used';
      case SmartAssetUsageKind.likelyUsed:
        return 'likelyUsed';
      case SmartAssetUsageKind.unresolved:
      case SmartAssetUsageKind.indirect:
      case SmartAssetUsageKind.referenceOnly:
        return 'unresolved';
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

  /// Safe to treat as delete-candidate.
  bool get isLikelyUnused => usage == SmartAssetUsageKind.unused;

  /// Only protected by a narrow dynamic template (no path evidence).
  bool get isTemplateOnly =>
      usage == SmartAssetUsageKind.likelyUsed &&
      references.isNotEmpty &&
      references.every((r) => r.templateOnly || r.line == 0);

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

  /// Suggested ignore paths for duplicate trees.
  final List<String> duplicateTreeHints;

  /// Confirmed unused — safe CI failure candidates.
  List<SmartAssetReport> get unused => reports
      .where((r) => r.usage == SmartAssetUsageKind.unused)
      .toList(growable: false);

  /// Narrow dynamic-template matches (not proof, not delete candidates).
  List<SmartAssetReport> get likelyUsed => reports
      .where((r) => r.usage == SmartAssetUsageKind.likelyUsed)
      .toList(growable: false);

  /// Path/const/field evidence without a confirmed loader.
  List<SmartAssetReport> get unresolved => reports
      .where(
        (r) =>
            r.usage == SmartAssetUsageKind.unresolved ||
            r.usage == SmartAssetUsageKind.indirect ||
            r.usage == SmartAssetUsageKind.referenceOnly,
      )
      .toList(growable: false);

  /// @nodoc Legacy name — evidence-based unresolved only (not templates).
  List<SmartAssetReport> get indirect => unresolved;

  /// @nodoc Alias of [unresolved].
  List<SmartAssetReport> get referenceOnly => unresolved;

  /// Confirmed used via asset APIs.
  List<SmartAssetReport> get used => reports
      .where(
        (r) =>
            r.usage == SmartAssetUsageKind.used ||
            r.usage == SmartAssetUsageKind.widget,
      )
      .toList(growable: false);

  /// Template-only likely-used count (no file:line path hit).
  int get templateOnlyCount =>
      reports.where((r) => r.isTemplateOnly).length;

  /// Unresolved that have at least one real source hit.
  int get unresolvedWithEvidenceCount => unresolved
      .where((r) => r.references.any((ref) => ref.hasSourceEvidence))
      .length;
}
