import 'file_scan_stub.dart' if (dart.library.io) 'file_scan_io.dart' as fs;

import 'smart_asset_config.dart';
import 'smart_asset_issue.dart';

/// Inventories assets and classifies usage with const resolution, wrappers,
/// path aliases, and dynamic templates — not only `Image.asset('literal')`.
class SmartAssetAnalyzer {
  /// Creates an analyzer.
  const SmartAssetAnalyzer({
    this.config = const SmartAssetAnalyzerConfig(),
    this.assetExtensions = _defaultAssetExtensions,
    this.dartRoots = const ['lib'],
  });

  /// Aliases, custom APIs, ignore paths, CI policy.
  final SmartAssetAnalyzerConfig config;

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
    '.mp3',
    '.wav',
    '.m4a',
  };

  static const List<String> _builtInApis = [
    'Image.asset',
    'AssetImage',
    'ExactAssetImage',
    'SvgPicture.asset',
    'Lottie.asset',
    'RiveAnimation.asset',
    'RiveFile.asset',
    'rootBundle.load',
    'rootBundle.loadString',
    'precacheImage',
    'DecorationImage',
    'AssetGenImage',
    'SvgGenImage',
    'CachedNetworkImage', // sometimes used with asset fallbacks
    'AudioPlayer.setAsset',
    'setAsset',
  ];

  /// Scan a Flutter project at [projectRoot].
  SmartAssetScanResult scanProject({
    required String projectRoot,
    required List<String> assetPaths,
  }) {
    final root = _normalizeDir(projectRoot);
    final assets = _inventoryAssets(root, assetPaths);
    final dartFiles = _inventoryDart(root);
    final sources = <String, String>{
      for (final path in dartFiles)
        _projectRelative(root, path): fs.readFileAsString(path),
    };
    return _scan(assets: assets, sources: sources);
  }

  /// Analyze in-memory sources (unit tests).
  SmartAssetScanResult scanSources({
    required List<String> assets,
    required Map<String, String> sources,
  }) {
    final normalized =
        assets.map(_normalizeAssetKey).toList(growable: false);
    final normalizedSources = <String, String>{
      for (final e in sources.entries)
        e.key.replaceAll('\\', '/'): e.value,
    };
    return _scan(assets: normalized, sources: normalizedSources);
  }

  SmartAssetScanResult _scan({
    required List<String> assets,
    required Map<String, String> sources,
  }) {
    final consts = _buildConstTable(sources);
    final dynamicDirs = _collectDynamicDirectories(sources);
    final refsByAsset = <String, List<SmartAssetReference>>{
      for (final asset in assets) asset: <SmartAssetReference>[],
    };

    // Map each disk asset → search keys (logical + aliased + basename).
    final keysByAsset = <String, Set<String>>{
      for (final asset in assets) asset: _searchKeysFor(asset, assets),
    };

    // Reverse: resolved path string → assets it may refer to.
    final assetsByKey = <String, Set<String>>{};
    for (final entry in keysByAsset.entries) {
      for (final key in entry.value) {
        assetsByKey.putIfAbsent(key, () => <String>{}).add(entry.key);
      }
    }

    // Const symbols that resolve to an asset key.
    final constToAssets = <String, Set<String>>{};
    for (final entry in consts.entries) {
      final value = entry.value;
      final hits = assetsByKey[value];
      if (hits != null && hits.isNotEmpty) {
        constToAssets[entry.key] = Set<String>.from(hits);
      }
    }

    for (final sourceEntry in sources.entries) {
      final dartFile = sourceEntry.key;
      final source = sourceEntry.value;
      final lines = source.split('\n');

      _collectDirectAndMentions(
        source: source,
        lines: lines,
        dartFile: dartFile,
        assetsByKey: assetsByKey,
        refsByAsset: refsByAsset,
      );

      _collectConstAndWrapperUsage(
        source: source,
        lines: lines,
        dartFile: dartFile,
        constToAssets: constToAssets,
        refsByAsset: refsByAsset,
      );

      _collectVariableFollow(
        source: source,
        lines: lines,
        dartFile: dartFile,
        constToAssets: constToAssets,
        assetsByKey: assetsByKey,
        refsByAsset: refsByAsset,
      );
    }

    // Dynamic templates: mark matching disk files as indirect (not unused).
    for (final dirPrefix in dynamicDirs) {
      for (final asset in assets) {
        final logicals = _logicalPrefixes(asset)..add(asset);
        if (!logicals.any((p) => p.startsWith(dirPrefix))) continue;
        final refs = refsByAsset[asset]!;
        final hasUsed = refs.any((r) => r.kind == SmartAssetUsageKind.used);
        final hasIndirect = refs.any(
          (r) =>
              r.kind == SmartAssetUsageKind.indirect ||
              r.kind == SmartAssetUsageKind.referenceOnly,
        );
        if (!hasUsed && !hasIndirect) {
          refs.add(
            SmartAssetReference(
              file: '(dynamic template)',
              line: 0,
              kind: SmartAssetUsageKind.indirect,
              snippet: 'Matches dynamic path under $dirPrefix…',
            ),
          );
        }
      }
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
      scannedDartFileCount: sources.length,
    );
  }

  void _collectDirectAndMentions({
    required String source,
    required List<String> lines,
    required String dartFile,
    required Map<String, Set<String>> assetsByKey,
    required Map<String, List<SmartAssetReference>> refsByAsset,
  }) {
    final literal = RegExp('''(['"])([^'"]+?)\\1''');
    for (final match in literal.allMatches(source)) {
      if (_isInLineComment(lines, match.start)) continue;
      final raw = _normalizeAssetKey(match.group(2)!.split('?').first);
      final assets = assetsByKey[raw];
      if (assets == null || assets.isEmpty) continue;

      final isApi = _isInsideUsageApi(source, match.start);
      final kind =
          isApi ? SmartAssetUsageKind.used : SmartAssetUsageKind.indirect;
      final line = _lineNumberForOffset(lines, match.start);
      for (final asset in assets) {
        refsByAsset[asset]!.add(
          SmartAssetReference(
            file: dartFile,
            line: line,
            kind: kind,
            snippet: _snippet(lines, line - 1),
          ),
        );
      }
    }
  }

  void _collectConstAndWrapperUsage({
    required String source,
    required List<String> lines,
    required String dartFile,
    required Map<String, Set<String>> constToAssets,
    required Map<String, List<SmartAssetReference>> refsByAsset,
  }) {
    for (final entry in constToAssets.entries) {
      final symbol = entry.key; // e.g. AppImages.cardQuran or cardQuran
      final assets = entry.value;
      final patterns = <RegExp>[
        RegExp('\\b${RegExp.escape(symbol)}\\b'),
      ];
      // Also short field name if Class.field
      if (symbol.contains('.')) {
        final short = symbol.split('.').last;
        patterns.add(RegExp('\\b${RegExp.escape(symbol.split('.').first)}'
            '\\s*\\.\\s*${RegExp.escape(short)}\\b'));
      }

      for (final re in patterns) {
        for (final match in re.allMatches(source)) {
          if (_isInLineComment(lines, match.start)) continue;
          final line = _lineNumberForOffset(lines, match.start);
          final used = _isInsideUsageApi(source, match.start);
          final kind =
              used ? SmartAssetUsageKind.used : SmartAssetUsageKind.indirect;
          for (final asset in assets) {
            refsByAsset[asset]!.add(
              SmartAssetReference(
                file: dartFile,
                line: line,
                kind: kind,
                snippet: _snippet(lines, line - 1),
              ),
            );
          }
        }
      }
    }
  }

  void _collectVariableFollow({
    required String source,
    required List<String> lines,
    required String dartFile,
    required Map<String, Set<String>> constToAssets,
    required Map<String, Set<String>> assetsByKey,
    required Map<String, List<SmartAssetReference>> refsByAsset,
  }) {
    // final p = AppImages.x;  or  final p = 'assets/...';
    final assign = RegExp(
      r'(?:final|var|const)\s+(\w+)\s*=\s*([^;]+);',
      multiLine: true,
    );
    for (final match in assign.allMatches(source)) {
      if (_isInLineComment(lines, match.start)) continue;
      final varName = match.group(1)!;
      final rhs = match.group(2)!.trim();
      final assets = <String>{};

      final quoted = RegExp(r'''['"]([^'"]+)['"]''').firstMatch(rhs);
      if (quoted != null) {
        final path = _normalizeAssetKey(quoted.group(1)!);
        final hits = assetsByKey[path];
        if (hits != null) assets.addAll(hits);
      }

      for (final symbol in constToAssets.keys) {
        if (RegExp('\\b${RegExp.escape(symbol)}\\b').hasMatch(rhs)) {
          assets.addAll(constToAssets[symbol]!);
          continue;
        }
        if (symbol.contains('.')) {
          final parts = symbol.split('.');
          if (rhs.contains(parts.first) &&
              RegExp('\\b${RegExp.escape(parts.last)}\\b').hasMatch(rhs)) {
            assets.addAll(constToAssets[symbol]!);
          }
        }
      }

      if (assets.isEmpty) continue;

      // Look ahead ~25 lines for usage of varName in an API
      final startLine = _lineNumberForOffset(lines, match.start);
      final endLine = (startLine + 25).clamp(0, lines.length);
      final window = lines.sublist(startLine - 1, endLine).join('\n');
      final usedInApi = _apiNames().any((api) {
        final leaf = api.split('.').last;
        return RegExp(
          '${RegExp.escape(leaf)}\\s*\\([^;]*\\b$varName\\b',
          multiLine: true,
        ).hasMatch(window);
      });

      if (!usedInApi) continue; // bare assign already counted as indirect via literals

      for (final asset in assets) {
        refsByAsset[asset]!.add(
          SmartAssetReference(
            file: dartFile,
            line: startLine,
            kind: SmartAssetUsageKind.used,
            snippet: _snippet(lines, startLine - 1),
          ),
        );
      }
    }
  }

  List<String> _apiNames() {
    return [..._builtInApis, ...config.usageApis];
  }

  bool _isInsideUsageApi(String source, int offset) {
    final start = (offset - 220).clamp(0, source.length);
    var window = source.substring(start, offset);
    // Strip // comments per line in window
    window = window
        .split('\n')
        .map((line) {
          final i = line.indexOf('//');
          return i < 0 ? line : line.substring(0, i);
        })
        .join('\n');

    for (final api in _apiNames()) {
      final parts = api.split('.');
      late RegExp re;
      if (parts.length == 1) {
        re = RegExp('${RegExp.escape(parts.first)}\\s*\\(');
      } else {
        re = RegExp(
          '${RegExp.escape(parts.first)}\\s*\\.\\s*${RegExp.escape(parts.last)}\\s*\\(',
        );
      }
      if (re.hasMatch(window)) return true;
    }
    // path: / asset: named args often used by wrappers
    if (RegExp(r'(?:path|asset|image|name)\s*:\s*$').hasMatch(window.trimRight())) {
      // Check a bit further back for a wrapper constructor
      final start2 = (offset - 320).clamp(0, source.length);
      final wider = source.substring(start2, offset);
      for (final api in _apiNames()) {
        final name = api.split('.').first;
        if (RegExp('${RegExp.escape(name)}\\s*\\(').hasMatch(wider)) {
          return true;
        }
      }
    }
    return false;
  }

  /// Build Class.field / field → resolved string path.
  Map<String, String> _buildConstTable(Map<String, String> sources) {
    final simple = <String, String>{};
    final rawInterpolated = <String, String>{};

    final classConst = RegExp(
      r'class\s+(\w+)[^{]*\{([\s\S]*?)^\}',
      multiLine: true,
    );
    final fieldConst = RegExp(
      r'static\s+const\s+(?:\w+\s+)?(\w+)\s*=\s*([^;]+);',
    );
    final topConst = RegExp(
      r'(?:static\s+)?const\s+(?:\w+\s+)?(\w+)\s*=\s*([^;]+);',
    );

    for (final source in sources.values) {
      for (final classMatch in classConst.allMatches(source)) {
        final className = classMatch.group(1)!;
        final body = classMatch.group(2)!;
        for (final field in fieldConst.allMatches(body)) {
          final name = field.group(1)!;
          final rhs = field.group(2)!.trim();
          final key = '$className.$name';
          final lit = _unwrapQuotes(rhs);
          if (lit != null && !lit.contains(r'$')) {
            simple[key] = _normalizeAssetKey(lit);
            simple[name] = simple[key]!;
          } else {
            rawInterpolated[key] = rhs;
            rawInterpolated[name] = rhs;
          }
        }
      }

      for (final field in topConst.allMatches(source)) {
        final name = field.group(1)!;
        final rhs = field.group(2)!.trim();
        if (simple.containsKey(name) || rawInterpolated.containsKey(name)) {
          continue;
        }
        final lit = _unwrapQuotes(rhs);
        if (lit != null && !lit.contains(r'$')) {
          simple[name] = _normalizeAssetKey(lit);
        } else {
          rawInterpolated[name] = rhs;
        }
      }
    }

    // Fixed-point resolve interpolations: '$_kidsHome/card_quran.png'
    var changed = true;
    var guard = 0;
    while (changed && guard < 20) {
      changed = false;
      guard++;
      for (final entry in rawInterpolated.entries.toList()) {
        final resolved = _resolveInterpolation(entry.value, simple);
        if (resolved != null) {
          simple[entry.key] = _normalizeAssetKey(resolved);
          rawInterpolated.remove(entry.key);
          changed = true;
        }
      }
    }

    return simple;
  }

  String? _unwrapQuotes(String rhs) {
    final m = RegExp(r'''^['"](.*)['"]$''').firstMatch(rhs.trim());
    return m?.group(1);
  }

  String? _resolveInterpolation(String rhs, Map<String, String> simple) {
    var text = rhs.trim();
    final wrapped = _unwrapQuotes(text);
    if (wrapped != null) text = wrapped;

    // Replace $_name, $name, and ${name}
    final pattern = RegExp(r'\$\{?_?([A-Za-z]\w*)\}?');
    final missing = <String>[];
    final out = text.replaceAllMapped(pattern, (m) {
      final name = m.group(1)!;
      String? value = simple[name] ?? simple['_$name'];
      if (value == null) {
        for (final e in simple.entries) {
          if (e.key.endsWith('.$name') || e.key.endsWith('._$name')) {
            value = e.value;
            break;
          }
        }
      }
      if (value == null) {
        missing.add(name);
        return m.group(0)!;
      }
      return value;
    });
    if (missing.isNotEmpty) return null;
    if (out.contains(r'$')) return null;
    return out;
  }

  Set<String> _collectDynamicDirectories(Map<String, String> sources) {
    final dirs = <String>{};
    final re = RegExp(r'''['"](assets/[^'"]*\$[^'"]+)['"]''');
    for (final source in sources.values) {
      for (final m in re.allMatches(source)) {
        final template = m.group(1)!;
        // assets/images/letters/$letter.png → assets/images/letters/
        final cut = template.indexOf(r'$');
        if (cut <= 0) continue;
        var prefix = template.substring(0, cut);
        final slash = prefix.lastIndexOf('/');
        if (slash >= 0) {
          prefix = prefix.substring(0, slash + 1);
          dirs.add(prefix);
        }
      }
    }
    return dirs;
  }

  Set<String> _searchKeysFor(String asset, List<String> allAssets) {
    final keys = <String>{asset, ..._logicalPrefixes(asset)};
    final base = asset.split('/').last;
    if (allAssets.where((a) => a.split('/').last == base).length == 1) {
      keys.add(base);
    }
    return keys;
  }

  /// Disk path plus reverse-aliased logical paths.
  List<String> _logicalPrefixes(String diskPath) {
    final out = <String>[];
    for (final entry in config.pathAliases.entries) {
      final logical = entry.key.replaceAll('\\', '/');
      final physical = entry.value.replaceAll('\\', '/');
      if (diskPath.startsWith(physical)) {
        out.add('$logical${diskPath.substring(physical.length)}');
      }
      // Also: if dart uses physical already, fine
      if (diskPath.startsWith(logical)) {
        out.add('$physical${diskPath.substring(logical.length)}');
      }
    }
    return out;
  }

  SmartAssetUsageKind _classify(List<SmartAssetReference> refs) {
    if (refs.isEmpty) return SmartAssetUsageKind.unused;
    if (refs.any((r) => r.kind == SmartAssetUsageKind.used)) {
      return SmartAssetUsageKind.used;
    }
    if (refs.any(
      (r) =>
          r.kind == SmartAssetUsageKind.indirect ||
          r.kind == SmartAssetUsageKind.referenceOnly,
    )) {
      return SmartAssetUsageKind.indirect;
    }
    return SmartAssetUsageKind.unused;
  }

  List<String> _inventoryAssets(String root, List<String> assetPaths) {
    final found = <String>{};
    for (final raw in assetPaths) {
      final abs = raw.startsWith('/') || _isWindowsAbs(raw)
          ? raw.replaceAll('\\', '/')
          : '$root/${raw.replaceAll('\\', '/')}';
      if (fs.fileExists(abs) && _isAssetFile(abs)) {
        final rel = _projectRelative(root, abs);
        if (!_isIgnored(rel)) found.add(rel);
        continue;
      }
      if (!fs.directoryExists(abs)) continue;
      for (final file in fs.listFilesRecursive(
        abs,
        include: _isAssetFile,
      )) {
        final rel = _projectRelative(root, file);
        if (!_isIgnored(rel)) found.add(rel);
      }
    }
    return found.toList()..sort();
  }

  bool _isIgnored(String relativePath) {
    for (final prefix in config.ignorePaths) {
      final p = prefix.replaceAll('\\', '/');
      if (relativePath == p || relativePath.startsWith(p)) return true;
    }
    return false;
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
            !p.endsWith('.freezed.dart'),
      )) {
        // Include .g.dart for FlutterGen catalogs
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
