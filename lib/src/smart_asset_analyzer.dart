import 'file_scan_stub.dart' if (dart.library.io) 'file_scan_io.dart' as fs;

import 'smart_asset_issue.dart';

/// Inventories assets and checks whether they are loaded by real Flutter
/// asset widgets / APIs — not merely mentioned as a string in a class.
class SmartAssetAnalyzer {
  /// Creates an analyzer.
  const SmartAssetAnalyzer({
    this.assetExtensions = _defaultAssetExtensions,
    this.dartRoots = const ['lib'],
  });

  /// File extensions treated as assets (lowercase, with dot).
  final Set<String> assetExtensions;

  /// Project-relative Dart roots to search (default `lib`).
  final List<String> dartRoots;

  static const Set<String> _defaultAssetExtensions = {
    '.png',
    '.jpg',
    '.jpeg',
    '.gif',
    '.webp',
    '.bmp',
    '.svg',
    '.json',
    '.riv',
  };

  /// Call forms that mean the asset is actually loaded.
  /// `$p` is replaced with an escaped path alternative group.
  static const List<String> _widgetCallTemplates = [
    r'Image\s*\.\s*asset\s*\(\s*(?:\w+\s*:\s*)?$p',
    r'AssetImage\s*\(\s*(?:\w+\s*:\s*)?$p',
    r'ExactAssetImage\s*\(\s*(?:\w+\s*:\s*)?$p',
    r'SvgPicture\s*\.\s*asset\s*\(\s*(?:\w+\s*:\s*)?$p',
    r'Lottie\s*\.\s*asset\s*\(\s*(?:\w+\s*:\s*)?$p',
    r'RiveAnimation\s*\.\s*asset\s*\(\s*(?:\w+\s*:\s*)?$p',
    r'RiveFile\s*\.\s*asset\s*\(\s*(?:\w+\s*:\s*)?$p',
    r'rootBundle\s*\.\s*load(?:String)?\s*\(\s*$p',
    r'precacheImage\s*\(\s*AssetImage\s*\(\s*$p',
  ];

  /// Scan a Flutter project at [projectRoot].
  ///
  /// [assetPaths] are project-relative folders or files
  /// (e.g. `assets/images`, `assets/svgs`).
  SmartAssetScanResult scanProject({
    required String projectRoot,
    required List<String> assetPaths,
  }) {
    final root = _normalizeDir(projectRoot);
    final assets = _inventoryAssets(root, assetPaths);
    final dartFiles = _inventoryDart(root);

    final refsByAsset = <String, List<SmartAssetReference>>{
      for (final asset in assets) asset: <SmartAssetReference>[],
    };

    for (final dartPath in dartFiles) {
      final source = fs.readFileAsString(dartPath);
      final relativeDart = _projectRelative(root, dartPath);
      _collectReferences(
        source: source,
        dartFile: relativeDart,
        assets: assets,
        refsByAsset: refsByAsset,
      );
    }

    final reports = <SmartAssetReport>[];
    for (final asset in assets) {
      final refs = refsByAsset[asset] ?? const <SmartAssetReference>[];
      reports.add(
        SmartAssetReport(
          assetPath: asset,
          usage: _classify(refs),
          references: refs,
        ),
      );
    }
    reports.sort((a, b) => a.assetPath.compareTo(b.assetPath));

    return SmartAssetScanResult(
      reports: reports,
      scannedAssetCount: assets.length,
      scannedDartFileCount: dartFiles.length,
    );
  }

  /// Analyze in-memory sources (unit tests).
  SmartAssetScanResult scanSources({
    required List<String> assets,
    required Map<String, String> sources,
  }) {
    final normalizedAssets =
        assets.map(_normalizeAssetKey).toList(growable: false);
    final refsByAsset = <String, List<SmartAssetReference>>{
      for (final asset in normalizedAssets) asset: <SmartAssetReference>[],
    };

    for (final entry in sources.entries) {
      _collectReferences(
        source: entry.value,
        dartFile: entry.key.replaceAll('\\', '/'),
        assets: normalizedAssets,
        refsByAsset: refsByAsset,
      );
    }

    final reports = <SmartAssetReport>[];
    for (final asset in normalizedAssets) {
      final refs = refsByAsset[asset] ?? const <SmartAssetReference>[];
      reports.add(
        SmartAssetReport(
          assetPath: asset,
          usage: _classify(refs),
          references: refs,
        ),
      );
    }
    reports.sort((a, b) => a.assetPath.compareTo(b.assetPath));

    return SmartAssetScanResult(
      reports: reports,
      scannedAssetCount: normalizedAssets.length,
      scannedDartFileCount: sources.length,
    );
  }

  void _collectReferences({
    required String source,
    required String dartFile,
    required List<String> assets,
    required Map<String, List<SmartAssetReference>> refsByAsset,
  }) {
    final lines = source.split('\n');

    for (final asset in assets) {
      final keys = _searchKeysFor(asset, assets);
      for (final key in keys) {
        // Widget / API loads (path must be an argument of the call).
        for (final template in _widgetCallTemplates) {
          final pattern = template.replaceAll(r'$p', _quotedPathPattern(key));
          final re = RegExp(pattern, multiLine: true);
          for (final match in re.allMatches(source)) {
            if (_isInLineComment(lines, match.start)) continue;
            final line = _lineNumberForOffset(lines, match.start);
            refsByAsset[asset]!.add(
              SmartAssetReference(
                file: dartFile,
                line: line,
                kind: SmartAssetUsageKind.widget,
                snippet: _snippet(lines, line - 1),
              ),
            );
          }
        }

        // Any other quoted mention of the path.
        final mention = RegExp(_quotedPathPattern(key));
        for (final match in mention.allMatches(source)) {
          final lineIndex = _lineNumberForOffset(lines, match.start) - 1;
          final lineText = lines[lineIndex];
          if (lineText.trimLeft().startsWith('//')) continue;

          // Skip if this span was already counted as a widget hit on this line.
          final alreadyWidget = refsByAsset[asset]!.any(
            (r) =>
                r.kind == SmartAssetUsageKind.widget &&
                r.file == dartFile &&
                r.line == lineIndex + 1,
          );
          if (alreadyWidget) continue;

          // Skip if this mention sits inside a widget-call match span.
          if (_insideWidgetCall(source, match.start, key)) continue;

          refsByAsset[asset]!.add(
            SmartAssetReference(
              file: dartFile,
              line: lineIndex + 1,
              kind: SmartAssetUsageKind.referenceOnly,
              snippet: _snippet(lines, lineIndex),
            ),
          );
        }
      }
    }
  }

  bool _insideWidgetCall(String source, int offset, String key) {
    final lines = source.split('\n');
    for (final template in _widgetCallTemplates) {
      final pattern = template.replaceAll(r'$p', _quotedPathPattern(key));
      final re = RegExp(pattern, multiLine: true);
      for (final match in re.allMatches(source)) {
        if (_isInLineComment(lines, match.start)) continue;
        if (offset >= match.start && offset < match.end) return true;
      }
    }
    return false;
  }

  bool _isInLineComment(List<String> lines, int offset) {
    final lineIndex = _lineNumberForOffset(lines, offset) - 1;
    if (lineIndex < 0 || lineIndex >= lines.length) return false;
    final line = lines[lineIndex];
    var column = offset;
    for (var i = 0; i < lineIndex; i++) {
      column -= lines[i].length + 1;
    }
    final commentIdx = line.indexOf('//');
    return commentIdx >= 0 && column >= commentIdx;
  }

  /// Full path plus basename when the basename is unique among [assets].
  List<String> _searchKeysFor(String asset, List<String> assets) {
    final keys = <String>{asset};
    final base = asset.split('/').last;
    final sameBase =
        assets.where((a) => a.split('/').last == base).length == 1;
    if (sameBase) keys.add(base);
    return keys.toList(growable: false);
  }

  String _quotedPathPattern(String path) {
    final escaped = RegExp.escape(path);
    return "['\"]$escaped['\"]";
  }

  SmartAssetUsageKind _classify(List<SmartAssetReference> refs) {
    if (refs.isEmpty) return SmartAssetUsageKind.unused;
    if (refs.any((r) => r.kind == SmartAssetUsageKind.widget)) {
      return SmartAssetUsageKind.widget;
    }
    return SmartAssetUsageKind.referenceOnly;
  }

  List<String> _inventoryAssets(String root, List<String> assetPaths) {
    final found = <String>{};
    for (final raw in assetPaths) {
      final abs = raw.startsWith('/') || _isWindowsAbs(raw)
          ? raw.replaceAll('\\', '/')
          : '$root/${raw.replaceAll('\\', '/')}';
      if (fs.fileExists(abs) && _isAssetFile(abs)) {
        found.add(_projectRelative(root, abs));
        continue;
      }
      if (!fs.directoryExists(abs)) continue;
      for (final file in fs.listFilesRecursive(
        abs,
        include: _isAssetFile,
      )) {
        found.add(_projectRelative(root, file));
      }
    }
    return found.toList()..sort();
  }

  List<String> _inventoryDart(String root) {
    final files = <String>{};
    for (final dartRoot in dartRoots) {
      final abs = '$root/${dartRoot.replaceAll('\\', '/')}';
      if (!fs.directoryExists(abs)) continue;
      for (final file in fs.listFilesRecursive(
        abs,
        include: (p) =>
            p.endsWith('.dart') &&
            !p.contains('/.dart_tool/') &&
            !p.endsWith('.g.dart') &&
            !p.endsWith('.freezed.dart'),
      )) {
        files.add(file);
      }
    }
    return files.toList()..sort();
  }

  bool _isAssetFile(String path) {
    final lower = path.toLowerCase();
    if (lower.contains('/.dart_tool/') || lower.contains('/build/')) {
      return false;
    }
    for (final ext in assetExtensions) {
      if (lower.endsWith(ext)) return true;
    }
    return false;
  }

  int _lineNumberForOffset(List<String> lines, int offset) {
    var remaining = offset;
    for (var i = 0; i < lines.length; i++) {
      final len = lines[i].length + 1;
      if (remaining < len) return i + 1;
      remaining -= len;
    }
    return lines.length;
  }

  String _snippet(List<String> lines, int index) {
    if (index < 0 || index >= lines.length) return '';
    final line = lines[index].trim();
    return line.length > 120 ? '${line.substring(0, 117)}...' : line;
  }

  String _normalizeDir(String path) {
    var p = path.replaceAll('\\', '/');
    if (p.endsWith('/')) p = p.substring(0, p.length - 1);
    return p;
  }

  String _projectRelative(String root, String abs) {
    final a = abs.replaceAll('\\', '/');
    final r = root.replaceAll('\\', '/');
    if (a.startsWith('$r/')) return a.substring(r.length + 1);
    return a;
  }

  String _normalizeAssetKey(String raw) {
    var key = raw.replaceAll('\\', '/').trim();
    while (key.startsWith('./')) {
      key = key.substring(2);
    }
    return key;
  }

  bool _isWindowsAbs(String path) =>
      path.length >= 3 && path[1] == ':' && (path[2] == '/' || path[2] == '\\');
}
