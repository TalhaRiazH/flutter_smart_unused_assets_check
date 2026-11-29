import 'file_scan_stub.dart' if (dart.library.io) 'file_scan_io.dart' as fs;

import 'smart_asset_config.dart';
import 'smart_asset_issue.dart';

/// Inventories assets and classifies usage with const resolution, multi-hop
/// field pipelines, wrappers, path aliases, stem matching, and dynamic templates.
class SmartAssetAnalyzer {
  /// Creates an analyzer.
  const SmartAssetAnalyzer({
    this.config = const SmartAssetAnalyzerConfig(),
    this.dartRoots = const ['lib'],
  });

  /// Aliases, custom APIs, ignore paths, CI policy.
  final SmartAssetAnalyzerConfig config;

  /// Project-relative Dart roots to search (default `lib`).
  final List<String> dartRoots;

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
    'CachedNetworkImage',
    'AudioPlayer.setAsset',
    'setAsset',
    'AudioSource.asset',
    'setAudioSource',
    'MediaAssets.audioSource',
  ];

  static const Set<String> _stemExts = {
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
    '.aac',
    '.ogg',
  };

  Set<String> get _assetExtensions => config.resolvedExtensions();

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
    final assetsByKey = _buildAssetsByKey(assets);
    final constToAssets = <String, Set<String>>{};
    for (final entry in consts.entries) {
      final hits = _assetsForPath(entry.value, assetsByKey);
      if (hits.isNotEmpty) {
        constToAssets[entry.key] = hits;
      }
    }

    final fieldToAssets = <String, Set<String>>{};
    final refsByAsset = <String, List<SmartAssetReference>>{
      for (final asset in assets) asset: <SmartAssetReference>[],
    };
    final mentionedStems = <String>{};

    for (final sourceEntry in sources.entries) {
      final dartFile = sourceEntry.key;
      final source = sourceEntry.value;
      final lines = source.split('\n');

      _collectLiteralMentions(
        source: source,
        lines: lines,
        dartFile: dartFile,
        assetsByKey: assetsByKey,
        refsByAsset: refsByAsset,
        mentionedStems: mentionedStems,
      );

      _collectInterpolatedLiterals(
        source: source,
        lines: lines,
        dartFile: dartFile,
        consts: consts,
        assetsByKey: assetsByKey,
        refsByAsset: refsByAsset,
        fieldToAssets: fieldToAssets,
        mentionedStems: mentionedStems,
      );

      _collectConstAndWrapperUsage(
        source: source,
        lines: lines,
        dartFile: dartFile,
        constToAssets: constToAssets,
        refsByAsset: refsByAsset,
      );

      _collectFieldBindings(
        source: source,
        consts: consts,
        constToAssets: constToAssets,
        assetsByKey: assetsByKey,
        fieldToAssets: fieldToAssets,
      );

      _collectVariableFollow(
        source: source,
        lines: lines,
        dartFile: dartFile,
        constToAssets: constToAssets,
        assetsByKey: assetsByKey,
        refsByAsset: refsByAsset,
      );

      _collectMultiHopUsage(
        source: source,
        lines: lines,
        dartFile: dartFile,
        fieldToAssets: fieldToAssets,
        refsByAsset: refsByAsset,
      );
    }

    // Catalog field bindings alone → at least indirect.
    for (final entry in fieldToAssets.entries) {
      for (final asset in entry.value) {
        final refs = refsByAsset[asset];
        if (refs == null) continue;
        if (refs.any((r) => r.kind == SmartAssetUsageKind.used)) continue;
        if (refs.any(
          (r) =>
              r.kind == SmartAssetUsageKind.indirect ||
              r.kind == SmartAssetUsageKind.referenceOnly,
        )) {
          continue;
        }
        refs.add(
          SmartAssetReference(
            file: '(field binding)',
            line: 0,
            kind: SmartAssetUsageKind.indirect,
            snippet: 'Bound via model field `${entry.key}`',
          ),
        );
      }
    }

    if (config.assumeFolderUsedIfTemplate) {
      final dynamicDirs = _collectDynamicDirectories(sources, consts);
      for (final dirPrefix in dynamicDirs) {
        for (final asset in assets) {
          final logicals = [..._aliasedPaths(asset), asset];
          if (!logicals.any((p) => p.startsWith(dirPrefix))) continue;
          final refs = refsByAsset[asset]!;
          final hasUsed =
              refs.any((r) => r.kind == SmartAssetUsageKind.used);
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
    }

    final reports = <SmartAssetReport>[];
    for (final asset in assets) {
      final refs = refsByAsset[asset] ?? const <SmartAssetReference>[];
      final usage = _classify(refs);
      String? note;
      SmartAssetUnusedReason? reason;
      if (usage == SmartAssetUsageKind.unused) {
        final stem = _stem(asset);
        final logicalStems = _aliasedPaths(asset).map(_stem).toSet()..add(stem);
        final stemHit = logicalStems.any(mentionedStems.contains);
        if (stemHit) {
          reason = SmartAssetUnusedReason.possibleAliasOrStemMiss;
          note =
              'No exact resolved match; a similar stem appears in Dart '
              '(check --path-alias / extension).';
        } else {
          reason = SmartAssetUnusedReason.noReference;
          note =
              'No resolved Dart reference after const / alias / multi-hop.';
        }
      }
      reports.add(
        SmartAssetReport(
          assetPath: asset,
          usage: usage,
          references: refs,
          unusedReason: reason,
          note: note,
        ),
      );
    }
    reports.sort((a, b) => a.assetPath.compareTo(b.assetPath));

    return SmartAssetScanResult(
      reports: reports,
      scannedAssetCount: assets.length,
      scannedDartFileCount: sources.length,
      duplicateTreeHints: _duplicateTreeHints(assets),
    );
  }

  Map<String, Set<String>> _buildAssetsByKey(List<String> assets) {
    final assetsByKey = <String, Set<String>>{};
    void add(String key, String asset) {
      if (key.isEmpty) return;
      assetsByKey.putIfAbsent(key, () => <String>{}).add(asset);
    }

    for (final asset in assets) {
      final keys = <String>{asset, ..._aliasedPaths(asset)};
      final base = asset.split('/').last;
      if (assets.where((a) => a.split('/').last == base).length == 1) {
        keys.add(base);
      }
      // Stem keys (png ↔ webp, etc.)
      for (final key in keys.toList()) {
        keys.add(_stem(key));
      }
      // Index without leading assets/
      for (final key in keys.toList()) {
        if (key.startsWith('assets/')) {
          keys.add(key.substring('assets/'.length));
        }
      }
      for (final key in keys) {
        add(key, asset);
      }
    }
    return assetsByKey;
  }

  Set<String> _assetsForPath(
    String path,
    Map<String, Set<String>> assetsByKey,
  ) {
    final out = <String>{};
    for (final key in _lookupKeys(path)) {
      final hits = assetsByKey[key];
      if (hits != null) out.addAll(hits);
    }
    return out;
  }

  Set<String> _lookupKeys(String path) {
    final normalized = _normalizeAssetKey(path);
    final keys = <String>{normalized, ..._aliasedPaths(normalized)};
    for (final key in keys.toList()) {
      keys.add(_stem(key));
      if (key.startsWith('assets/')) {
        keys.add(key.substring('assets/'.length));
        keys.add(_stem(key.substring('assets/'.length)));
      }
    }
    return keys;
  }

  List<String> _aliasedPaths(String path) {
    final out = <String>[];
    for (final entry in config.pathAliases.entries) {
      final logical = entry.key.replaceAll('\\', '/');
      final physical = entry.value.replaceAll('\\', '/');
      if (path.startsWith(physical)) {
        out.add('$logical${path.substring(physical.length)}');
      }
      if (path.startsWith(logical)) {
        out.add('$physical${path.substring(logical.length)}');
      }
    }
    return out;
  }

  void _collectLiteralMentions({
    required String source,
    required List<String> lines,
    required String dartFile,
    required Map<String, Set<String>> assetsByKey,
    required Map<String, List<SmartAssetReference>> refsByAsset,
    required Set<String> mentionedStems,
  }) {
    final literal = RegExp('''(['"])([^'"]+?)\\1''');
    for (final match in literal.allMatches(source)) {
      if (_isInLineComment(lines, match.start)) continue;
      final raw = _normalizeAssetKey(match.group(2)!.split('?').first);
      if (raw.contains(r'$')) continue; // handled by interpolation pass
      mentionedStems.add(_stem(raw));
      for (final a in _aliasedPaths(raw)) {
        mentionedStems.add(_stem(a));
      }
      final assets = _assetsForPath(raw, assetsByKey);
      if (assets.isEmpty) continue;

      final isApi = _isInsideUsageApi(source, match.start) ||
          _isInsidePathFieldArg(source, match.start);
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

  void _collectInterpolatedLiterals({
    required String source,
    required List<String> lines,
    required String dartFile,
    required Map<String, String> consts,
    required Map<String, Set<String>> assetsByKey,
    required Map<String, List<SmartAssetReference>> refsByAsset,
    required Map<String, Set<String>> fieldToAssets,
    required Set<String> mentionedStems,
  }) {
    final literal = RegExp(r'''(['"])([^'"]*\$[^'"]*)\1''');
    for (final match in literal.allMatches(source)) {
      if (_isInLineComment(lines, match.start)) continue;
      final template = match.group(2)!;
      final resolved = _resolveInterpolation(template, consts);
      final line = _lineNumberForOffset(lines, match.start);

      if (resolved != null) {
        mentionedStems.add(_stem(resolved));
        final assets = _assetsForPath(resolved, assetsByKey);
        if (assets.isEmpty) continue;
        final isApi = _isInsideUsageApi(source, match.start) ||
            _isInsidePathFieldArg(source, match.start);
        final kind =
            isApi ? SmartAssetUsageKind.used : SmartAssetUsageKind.indirect;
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
        final field = _pathFieldBefore(source, match.start);
        if (field != null) {
          fieldToAssets.putIfAbsent(field, () => <String>{}).addAll(assets);
        }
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
      final symbol = entry.key;
      final assets = entry.value;
      final patterns = <RegExp>[RegExp('\\b${RegExp.escape(symbol)}\\b')];
      if (symbol.contains('.')) {
        final parts = symbol.split('.');
        patterns.add(
          RegExp(
            '\\b${RegExp.escape(parts.first)}\\s*\\.\\s*'
            '${RegExp.escape(parts.last)}\\b',
          ),
        );
      }

      for (final re in patterns) {
        for (final match in re.allMatches(source)) {
          if (_isInLineComment(lines, match.start)) continue;
          // Skip the defining const line itself for "used" — still indirect OK.
          final line = _lineNumberForOffset(lines, match.start);
          final used = _isInsideUsageApi(source, match.start) ||
              _isInsidePathFieldArg(source, match.start);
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

  void _collectFieldBindings({
    required String source,
    required Map<String, String> consts,
    required Map<String, Set<String>> constToAssets,
    required Map<String, Set<String>> assetsByKey,
    required Map<String, Set<String>> fieldToAssets,
  }) {
    final fields = config.pathFieldNames.join('|');
    // imagePath: AppImages.gameMemory
    final namedConst = RegExp(
      '\\b($fields)\\s*:\\s*([A-Za-z_][\\w.]*)',
    );
    for (final match in namedConst.allMatches(source)) {
      final field = match.group(1)!;
      final expr = match.group(2)!;
      final assets = <String>{};
      if (constToAssets.containsKey(expr)) {
        assets.addAll(constToAssets[expr]!);
      } else {
        for (final e in constToAssets.entries) {
          if (e.key == expr || e.key.endsWith('.$expr')) {
            assets.addAll(e.value);
          } else if (expr.contains('.')) {
            if (e.key == expr ||
                (e.key.endsWith('.${expr.split('.').last}') &&
                    e.key.startsWith(expr.split('.').first))) {
              assets.addAll(e.value);
            }
          }
        }
      }
      if (assets.isNotEmpty) {
        fieldToAssets.putIfAbsent(field, () => <String>{}).addAll(assets);
      }
    }

    // imagePath: 'assets/...' or imageAsset: '$_dir/x.png'
    final namedLit = RegExp(
      '''\\b($fields)\\s*:\\s*(['"])([^'"]*)\\2''',
    );
    for (final match in namedLit.allMatches(source)) {
      final field = match.group(1)!;
      final raw = match.group(3)!;
      final path = raw.contains(r'$')
          ? _resolveInterpolation(raw, consts)
          : _normalizeAssetKey(raw);
      if (path == null) continue;
      final assets = _assetsForPath(path, assetsByKey);
      if (assets.isNotEmpty) {
        fieldToAssets.putIfAbsent(field, () => <String>{}).addAll(assets);
      }
    }
  }

  void _collectMultiHopUsage({
    required String source,
    required List<String> lines,
    required String dartFile,
    required Map<String, Set<String>> fieldToAssets,
    required Map<String, List<SmartAssetReference>> refsByAsset,
  }) {
    if (fieldToAssets.isEmpty) return;
    final fields = fieldToAssets.keys.map(RegExp.escape).join('|');
    // AppMediaImage(path: game.imagePath) or path: word.imageAsset
    final re = RegExp(
      '\\b(?:[A-Za-z_]\\w*\\s*\\.\\s*)?($fields)\\b',
    );
    for (final match in re.allMatches(source)) {
      if (_isInLineComment(lines, match.start)) continue;
      final field = match.group(1)!;
      final assets = fieldToAssets[field];
      if (assets == null || assets.isEmpty) continue;
      if (!_isInsideUsageApi(source, match.start) &&
          !_isInsidePathFieldArg(source, match.start)) {
        continue;
      }
      final line = _lineNumberForOffset(lines, match.start);
      for (final asset in assets) {
        refsByAsset[asset]!.add(
          SmartAssetReference(
            file: dartFile,
            line: line,
            kind: SmartAssetUsageKind.used,
            snippet: _snippet(lines, line - 1),
          ),
        );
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
        final raw = quoted.group(1)!;
        final path = raw.contains(r'$')
            ? null
            : _normalizeAssetKey(raw);
        if (path != null) assets.addAll(_assetsForPath(path, assetsByKey));
      }

      for (final symbol in constToAssets.keys) {
        if (RegExp('\\b${RegExp.escape(symbol)}\\b').hasMatch(rhs)) {
          assets.addAll(constToAssets[symbol]!);
        } else if (symbol.contains('.')) {
          final parts = symbol.split('.');
          if (rhs.contains(parts.first) &&
              RegExp('\\b${RegExp.escape(parts.last)}\\b').hasMatch(rhs)) {
            assets.addAll(constToAssets[symbol]!);
          }
        }
      }

      if (assets.isEmpty) continue;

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
      if (!usedInApi) continue;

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

  List<String> _apiNames() => [..._builtInApis, ...config.usageApis];

  bool _isInsideUsageApi(String source, int offset) {
    final start = (offset - 280).clamp(0, source.length);
    var window = _stripLineComments(source.substring(start, offset));

    for (final api in _apiNames()) {
      final parts = api.split('.');
      final RegExp re;
      if (parts.length == 1) {
        re = RegExp('${RegExp.escape(parts.first)}\\s*\\(');
      } else {
        re = RegExp(
          '${RegExp.escape(parts.first)}\\s*\\.\\s*'
          '${RegExp.escape(parts.last)}\\s*\\(',
        );
      }
      if (re.hasMatch(window)) return true;
    }

    final fields = config.pathFieldNames.join('|');
    if (RegExp('(?:$fields)\\s*:\\s*\$').hasMatch(window.trimRight())) {
      final start2 = (offset - 400).clamp(0, source.length);
      final wider = _stripLineComments(source.substring(start2, offset));
      for (final api in _apiNames()) {
        final name = api.split('.').first;
        if (RegExp('${RegExp.escape(name)}\\s*\\(').hasMatch(wider)) {
          return true;
        }
      }
    }
    return false;
  }

  /// True when offset sits in a known path-carrying named arg (catalog models).
  bool _isInsidePathFieldArg(String source, int offset) {
    final start = (offset - 80).clamp(0, source.length);
    final window = _stripLineComments(source.substring(start, offset));
    final fields = config.pathFieldNames.join('|');
    return RegExp('(?:$fields)\\s*:\\s*\$').hasMatch(window.trimRight());
  }

  String? _pathFieldBefore(String source, int offset) {
    final start = (offset - 80).clamp(0, source.length);
    final window = _stripLineComments(source.substring(start, offset));
    final fields = config.pathFieldNames.join('|');
    final m =
        RegExp('\\b($fields)\\s*:\\s*\$').firstMatch(window.trimRight());
    return m?.group(1);
  }

  String _stripLineComments(String window) => window
      .split('\n')
      .map((line) {
        final i = line.indexOf('//');
        return i < 0 ? line : line.substring(0, i);
      })
      .join('\n');

  /// Build Class.field / field → resolved string path (brace-depth aware).
  Map<String, String> _buildConstTable(Map<String, String> sources) {
    final simple = <String, String>{};
    final rawInterpolated = <String, String>{};

    final constDecl = RegExp(
      r'(?:static\s+)?const\s+(?:\w+\s+)?(\w+)\s*=\s*([^;]+);',
    );
    final classStart = RegExp(r'class\s+(\w+)\b');

    for (final source in sources.values) {
      String? currentClass;
      var depth = 0;
      var i = 0;
      while (i < source.length) {
        final ch = source[i];
        if (ch == '/' && i + 1 < source.length && source[i + 1] == '/') {
          final nl = source.indexOf('\n', i);
          i = nl < 0 ? source.length : nl + 1;
          continue;
        }
        if (ch == '/' && i + 1 < source.length && source[i + 1] == '*') {
          final end = source.indexOf('*/', i + 2);
          i = end < 0 ? source.length : end + 2;
          continue;
        }
        if (ch == "'" || ch == '"') {
          i = _skipString(source, i);
          continue;
        }

        final cls = classStart.matchAsPrefix(source, i);
        if (cls != null && depth == 0) {
          currentClass = cls.group(1);
          i = cls.end;
          continue;
        }

        if (ch == '{') {
          depth++;
          i++;
          continue;
        }
        if (ch == '}') {
          depth--;
          if (depth <= 0) {
            depth = 0;
            currentClass = null;
          }
          i++;
          continue;
        }

        final decl = constDecl.matchAsPrefix(source, i);
        if (decl != null) {
          final name = decl.group(1)!;
          final rhs = decl.group(2)!.trim();
          final keys = <String>[name];
          if (currentClass != null) {
            keys.add('$currentClass.$name');
          }
          final lit = _unwrapQuotes(rhs);
          if (lit != null && !lit.contains(r'$')) {
            final path = _normalizeAssetKey(lit);
            for (final key in keys) {
              simple[key] = path;
            }
          } else {
            for (final key in keys) {
              rawInterpolated[key] = rhs;
            }
          }
          i = decl.end;
          continue;
        }
        i++;
      }
    }

    var changed = true;
    var guard = 0;
    while (changed && guard < 24) {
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

  int _skipString(String source, int start) {
    final quote = source[start];
    var i = start + 1;
    while (i < source.length) {
      if (source[i] == '\\') {
        i += 2;
        continue;
      }
      if (source[i] == quote) return i + 1;
      i++;
    }
    return source.length;
  }

  String? _unwrapQuotes(String rhs) {
    final m = RegExp(r'''^['"](.*)['"]$''').firstMatch(rhs.trim());
    return m?.group(1);
  }

  String? _resolveInterpolation(String rhs, Map<String, String> simple) {
    var text = rhs.trim();
    final wrapped = _unwrapQuotes(text);
    if (wrapped != null) text = wrapped;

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

  /// Partially resolve consts in a template; return folder prefixes for dynamics.
  Set<String> _collectDynamicDirectories(
    Map<String, String> sources,
    Map<String, String> consts,
  ) {
    final dirs = <String>{};
    final re = RegExp(r'''['"]([^'"]*\$[^'"]+)['"]''');
    for (final source in sources.values) {
      for (final m in re.allMatches(source)) {
        final template = m.group(1)!;
        final partial = _resolveInterpolationPartial(template, consts);
        final cut = partial.indexOf(r'$');
        if (cut <= 0) continue;
        var prefix = partial.substring(0, cut);
        // letter_$safe → strip trailing identifier fragment after /
        final slash = prefix.lastIndexOf('/');
        if (slash >= 0) {
          prefix = prefix.substring(0, slash + 1);
        } else {
          continue;
        }
        // Apply aliases so disk paths under bundled_media match
        dirs.add(prefix);
        for (final aliased in _aliasedPaths(prefix)) {
          dirs.add(aliased.endsWith('/') ? aliased : '$aliased');
        }
        // If prefix lacks trailing path from alias physical
        for (final entry in config.pathAliases.entries) {
          final logical = entry.key;
          final physical = entry.value;
          if (prefix.startsWith(logical)) {
            dirs.add('$physical${prefix.substring(logical.length)}');
          }
        }
      }
    }
    return dirs;
  }

  String _resolveInterpolationPartial(
    String rhs,
    Map<String, String> simple,
  ) {
    var text = rhs.trim();
    final wrapped = _unwrapQuotes(text);
    if (wrapped != null) text = wrapped;
    final pattern = RegExp(r'\$\{?_?([A-Za-z]\w*)\}?');
    return text.replaceAllMapped(pattern, (m) {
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
      return value ?? m.group(0)!;
    });
  }

  List<String> _duplicateTreeHints(List<String> assets) {
    final hints = <String>{};
    // bundled_media/X vs bundled_media/images/X
    final set = assets.toSet();
    for (final asset in assets) {
      final parts = asset.split('/');
      final imagesIdx = parts.indexOf('images');
      if (imagesIdx <= 0) continue;
      final without = [
        ...parts.sublist(0, imagesIdx),
        ...parts.sublist(imagesIdx + 1),
      ].join('/');
      if (set.contains(without)) {
        final prefix = '${parts.sublist(0, imagesIdx + 1).join('/')}/';
        hints.add(prefix);
      }
    }
    return hints.toList()..sort();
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
    for (final ext in _assetExtensions) {
      if (lower.endsWith(ext)) return true;
    }
    return false;
  }

  String _stem(String path) {
    final lower = path.toLowerCase();
    for (final ext in _stemExts) {
      if (lower.endsWith(ext)) {
        return path.substring(0, path.length - ext.length);
      }
    }
    final dot = path.lastIndexOf('.');
    final slash = path.lastIndexOf('/');
    if (dot > slash) return path.substring(0, dot);
    return path;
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
