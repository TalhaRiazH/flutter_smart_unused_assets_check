import 'file_scan_stub.dart' if (dart.library.io) 'file_scan_io.dart' as fs;

import 'smart_asset_config.dart';
import 'smart_asset_issue.dart';
import 'tool_config_assets.dart';

/// Narrow dynamic path pattern (never a whole asset-pack root).
class _DynamicPattern {
  const _DynamicPattern({
    required this.directory,
    this.extension,
    this.namePrefix,
    required this.snippet,
  });

  /// Directory prefix ending with `/` (logical or physical).
  final String directory;

  /// Required file extension (e.g. `.png`), or `null` for any.
  final String? extension;

  /// Optional basename prefix (`letter_` for `letter_$safe.png`).
  final String? namePrefix;

  final String snippet;

  bool matchesPath(String path) {
    final normalized = path.replaceAll('\\', '/');
    if (!normalized.startsWith(directory)) return false;
    final rest = normalized.substring(directory.length);
    if (rest.isEmpty || rest.contains('/')) return false; // direct children only
    if (namePrefix != null && !rest.startsWith(namePrefix!)) return false;
    if (extension != null) {
      return rest.toLowerCase().endsWith(extension!.toLowerCase());
    }
    return true;
  }
}

/// Inventories assets and classifies usage for **any** Flutter app.
///
/// Confidence tiers: used → likelyUsed (narrow template) → unresolved
/// (evidence, no loader) → unused. Broad pack-root templates never shield files.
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
    // Common app wrappers (generic names — not project-specific)
    'AppMediaImage',
    'AppMediaSvg',
    'AppImage',
    'AppSvg',
    'LocalImage',
    'LocalSvg',
    'AssetIcon',
    'SmartImage',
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
    final toolConfigs = _loadToolConfigs(root);
    return _scan(
      assets: assets,
      sources: sources,
      toolConfigs: toolConfigs,
    );
  }

  /// Analyze in-memory sources (unit tests).
  SmartAssetScanResult scanSources({
    required List<String> assets,
    required Map<String, String> sources,
    Map<String, String> toolConfigs = const {},
  }) {
    final normalized =
        assets.map(_normalizeAssetKey).toList(growable: false);
    final normalizedSources = <String, String>{
      for (final e in sources.entries)
        e.key.replaceAll('\\', '/'): e.value,
    };
    return _scan(
      assets: normalized,
      sources: normalizedSources,
      toolConfigs: toolConfigs,
    );
  }

  Map<String, String> _loadToolConfigs(String root) {
    const files = [
      'pubspec.yaml',
      'flutter_launcher_icons.yaml',
      'flutter_native_splash.yaml',
    ];
    final out = <String, String>{};
    for (final name in files) {
      final path = '$root/$name';
      if (fs.fileExists(path)) {
        out[name] = fs.readFileAsString(path);
      }
    }
    return out;
  }

  SmartAssetScanResult _scan({
    required List<String> assets,
    required Map<String, String> sources,
    Map<String, String> toolConfigs = const {},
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

    final sessionApis = <String>{
      ..._apiNames(),
      ..._discoverPathForwardingWidgets(sources),
    };

    final fieldToAssets = <String, Set<String>>{};
    final refsByAsset = <String, List<SmartAssetReference>>{
      for (final asset in assets) asset: <SmartAssetReference>[],
    };
    final mentionedStems = <String>{};

    _applyToolConfigUsage(
      toolConfigs: toolConfigs,
      assetsByKey: assetsByKey,
      refsByAsset: refsByAsset,
      mentionedStems: mentionedStems,
    );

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
        sessionApis: sessionApis,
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
        sessionApis: sessionApis,
      );

      _collectConstAndWrapperUsage(
        source: source,
        lines: lines,
        dartFile: dartFile,
        constToAssets: constToAssets,
        refsByAsset: refsByAsset,
        sessionApis: sessionApis,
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
        sessionApis: sessionApis,
      );

      _collectMultiHopUsage(
        source: source,
        lines: lines,
        dartFile: dartFile,
        fieldToAssets: fieldToAssets,
        refsByAsset: refsByAsset,
        sessionApis: sessionApis,
      );
    }

    // Catalog field bindings alone → unresolved (evidence, not confirmed load).
    for (final entry in fieldToAssets.entries) {
      for (final asset in entry.value) {
        final refs = refsByAsset[asset];
        if (refs == null) continue;
        if (refs.any((r) => r.kind == SmartAssetUsageKind.used)) continue;
        if (refs.any((r) => r.hasSourceEvidence)) continue;
        refs.add(
          SmartAssetReference(
            file: '(field binding)',
            line: 0,
            kind: SmartAssetUsageKind.unresolved,
            snippet: 'Bound via model field `${entry.key}`',
          ),
        );
      }
    }

    // Narrow dynamic templates only → likelyUsed (never broad roots).
    if (config.assumeFolderUsedIfTemplate) {
      final patterns = _collectDynamicPatterns(sources, consts);
      for (final pattern in patterns) {
        for (final asset in assets) {
          if (!_patternMatchesAsset(pattern, asset)) continue;
          final refs = refsByAsset[asset]!;
          if (refs.any((r) => r.kind == SmartAssetUsageKind.used)) continue;
          if (refs.any((r) => r.hasSourceEvidence)) continue;
          if (refs.any((r) => r.kind == SmartAssetUsageKind.likelyUsed)) {
            continue;
          }
          refs.add(
            SmartAssetReference(
              file: '(dynamic template)',
              line: 0,
              kind: SmartAssetUsageKind.likelyUsed,
              snippet: pattern.snippet,
              templateOnly: true,
            ),
          );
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
              'No resolved Dart/tool-config reference — review before deleting '
              '(launcher/splash/pubspec tools, custom loaders, duplicates).';
        }
      } else if (usage == SmartAssetUsageKind.likelyUsed) {
        note =
            'Narrow dynamic template only — not proof of use; review before '
            'treating as clean.';
      } else if (usage == SmartAssetUsageKind.unresolved) {
        note = 'Referenced without a confirmed asset loader API.';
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

  bool _patternMatchesAsset(_DynamicPattern pattern, String asset) {
    if (pattern.matchesPath(asset)) return true;
    for (final alt in _aliasedPaths(asset)) {
      if (pattern.matchesPath(alt)) return true;
    }
    // Also try matching pattern directory aliases against asset
    for (final altDir in _aliasedPaths(pattern.directory)) {
      final dir = altDir.endsWith('/') ? altDir : '$altDir/';
      final alt = _DynamicPattern(
        directory: dir,
        extension: pattern.extension,
        namePrefix: pattern.namePrefix,
        snippet: pattern.snippet,
      );
      if (alt.matchesPath(asset)) return true;
    }
    return false;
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
      for (final key in keys.toList()) {
        keys.add(_stem(key));
      }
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

  SmartAssetUsageKind _evidenceKind(
    String source,
    int offset,
    Set<String> sessionApis,
  ) {
    if (_isInsideUsageApi(source, offset, sessionApis)) {
      return SmartAssetUsageKind.used;
    }
    return SmartAssetUsageKind.unresolved;
  }

  void _applyToolConfigUsage({
    required Map<String, String> toolConfigs,
    required Map<String, Set<String>> assetsByKey,
    required Map<String, List<SmartAssetReference>> refsByAsset,
    required Set<String> mentionedStems,
  }) {
    const extractor = ToolConfigAssetExtractor();
    const dedicated = {
      'flutter_launcher_icons.yaml',
      'flutter_native_splash.yaml',
    };
    for (final entry in toolConfigs.entries) {
      final paths = extractor.extract(
        entry.value,
        dedicatedToolFile: dedicated.contains(entry.key),
      );
      for (final path in paths) {
        mentionedStems.add(_stem(path));
        final found = _assetsForPath(path, assetsByKey);
        for (final asset in found) {
          refsByAsset[asset]!.add(
            SmartAssetReference(
              file: entry.key,
              line: 1,
              kind: SmartAssetUsageKind.used,
              snippet:
                  'Tool config path `$path` (launcher / splash / icon)',
            ),
          );
        }
      }
    }
  }

  /// Widgets that take a path field and forward it to Image.asset / similar.
  Set<String> _discoverPathForwardingWidgets(Map<String, String> sources) {
    final found = <String>{};
    final classRe = RegExp(r'class\s+(_?[A-Z]\w*)\b');
    final fields = config.pathFieldNames.join('|');
    final forwardRe = RegExp(
      '(?:Image\\s*\\.\\s*asset|SvgPicture\\s*\\.\\s*asset|'
      'AssetImage|ExactAssetImage|Lottie\\s*\\.\\s*asset|'
      'DecorationImage)\\s*\\([^;]{0,200}\\b(?:this\\.)?(?:$fields)\\b',
      multiLine: true,
    );
    final fieldDecl = RegExp(
      '(?:required\\s+)?(?:this\\.)?(?:$fields)\\b|'
      'final\\s+String\\s+(?:$fields)\\b',
    );

    for (final source in sources.values) {
      for (final match in classRe.allMatches(source)) {
        final name = match.group(1)!;
        final brace = source.indexOf('{', match.end);
        if (brace < 0) continue;
        final body = _extractBraceBody(source, brace);
        if (body == null) continue;
        if (!fieldDecl.hasMatch(body)) continue;
        if (!forwardRe.hasMatch(body)) continue;
        found.add(name);
      }
    }
    return found;
  }

  String? _extractBraceBody(String source, int openBraceIndex) {
    if (openBraceIndex < 0 || openBraceIndex >= source.length) return null;
    if (source[openBraceIndex] != '{') return null;
    var depth = 0;
    for (var i = openBraceIndex; i < source.length; i++) {
      final ch = source[i];
      if (ch == '/' && i + 1 < source.length && source[i + 1] == '/') {
        final nl = source.indexOf('\n', i);
        i = nl < 0 ? source.length : nl;
        continue;
      }
      if (ch == "'" || ch == '"') {
        i = _skipString(source, i) - 1;
        continue;
      }
      if (ch == '{') {
        depth++;
      } else if (ch == '}') {
        depth--;
        if (depth == 0) return source.substring(openBraceIndex, i + 1);
      }
    }
    return null;
  }

  void _collectLiteralMentions({
    required String source,
    required List<String> lines,
    required String dartFile,
    required Map<String, Set<String>> assetsByKey,
    required Map<String, List<SmartAssetReference>> refsByAsset,
    required Set<String> mentionedStems,
    required Set<String> sessionApis,
  }) {
    final literal = RegExp('''(['"])([^'"]+?)\\1''');
    for (final match in literal.allMatches(source)) {
      if (_isInLineComment(lines, match.start)) continue;
      final raw = _normalizeAssetKey(match.group(2)!.split('?').first);
      if (raw.contains(r'$')) continue;
      mentionedStems.add(_stem(raw));
      for (final a in _aliasedPaths(raw)) {
        mentionedStems.add(_stem(a));
      }
      final found = _assetsForPath(raw, assetsByKey);
      if (found.isEmpty) continue;

      final kind = _evidenceKind(source, match.start, sessionApis);
      final line = _lineNumberForOffset(lines, match.start);
      for (final asset in found) {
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
    required Set<String> sessionApis,
  }) {
    final literal = RegExp(r'''(['"])([^'"]*\$[^'"]*)\1''');
    for (final match in literal.allMatches(source)) {
      if (_isInLineComment(lines, match.start)) continue;
      final template = match.group(2)!;
      final resolved = _resolveInterpolation(template, consts);
      if (resolved == null) continue;

      mentionedStems.add(_stem(resolved));
      final found = _assetsForPath(resolved, assetsByKey);
      if (found.isEmpty) continue;

      final kind = _evidenceKind(source, match.start, sessionApis);
      final line = _lineNumberForOffset(lines, match.start);
      for (final asset in found) {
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
        fieldToAssets.putIfAbsent(field, () => <String>{}).addAll(found);
      }
    }
  }

  void _collectConstAndWrapperUsage({
    required String source,
    required List<String> lines,
    required String dartFile,
    required Map<String, Set<String>> constToAssets,
    required Map<String, List<SmartAssetReference>> refsByAsset,
    required Set<String> sessionApis,
  }) {
    for (final entry in constToAssets.entries) {
      final symbol = entry.key;
      final found = entry.value;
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
          final line = _lineNumberForOffset(lines, match.start);
          final kind = _evidenceKind(source, match.start, sessionApis);
          for (final asset in found) {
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
    final namedConst = RegExp(
      '\\b($fields)\\s*:\\s*([A-Za-z_][\\w.]*)',
    );
    for (final match in namedConst.allMatches(source)) {
      final field = match.group(1)!;
      final expr = match.group(2)!;
      final found = <String>{};
      if (constToAssets.containsKey(expr)) {
        found.addAll(constToAssets[expr]!);
      } else {
        for (final e in constToAssets.entries) {
          if (e.key == expr || e.key.endsWith('.$expr')) {
            found.addAll(e.value);
          } else if (expr.contains('.')) {
            final parts = expr.split('.');
            if (e.key == expr ||
                (e.key.endsWith('.${parts.last}') &&
                    e.key.startsWith(parts.first))) {
              found.addAll(e.value);
            }
          }
        }
      }
      if (found.isNotEmpty) {
        fieldToAssets.putIfAbsent(field, () => <String>{}).addAll(found);
      }
    }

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
      final found = _assetsForPath(path, assetsByKey);
      if (found.isNotEmpty) {
        fieldToAssets.putIfAbsent(field, () => <String>{}).addAll(found);
      }
    }
  }

  void _collectMultiHopUsage({
    required String source,
    required List<String> lines,
    required String dartFile,
    required Map<String, Set<String>> fieldToAssets,
    required Map<String, List<SmartAssetReference>> refsByAsset,
    required Set<String> sessionApis,
  }) {
    if (fieldToAssets.isEmpty) return;
    final fields = fieldToAssets.keys.map(RegExp.escape).join('|');
    // path: game.imagePath  OR  path: imagePath  OR  game.imagePath inside API
    final re = RegExp(
      '(?:'
      '(?:$fields)\\s*:\\s*(?:[A-Za-z_]\\w*\\s*\\.\\s*)?($fields)'
      '|'
      '\\b(?:[A-Za-z_]\\w*\\s*\\.\\s*)?($fields)\\b'
      ')',
    );
    for (final match in re.allMatches(source)) {
      if (_isInLineComment(lines, match.start)) continue;
      final field = match.group(1) ?? match.group(2);
      if (field == null) continue;
      final found = fieldToAssets[field];
      if (found == null || found.isEmpty) continue;
      if (!_isInsideUsageApi(source, match.start, sessionApis)) continue;

      final line = _lineNumberForOffset(lines, match.start);
      for (final asset in found) {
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
    required Set<String> sessionApis,
  }) {
    final assign = RegExp(
      r'(?:final|var|const)\s+(\w+)\s*=\s*([^;]+);',
      multiLine: true,
    );
    for (final match in assign.allMatches(source)) {
      if (_isInLineComment(lines, match.start)) continue;
      final varName = match.group(1)!;
      final rhs = match.group(2)!.trim();
      final found = <String>{};

      final quoted = RegExp(r'''['"]([^'"]+)['"]''').firstMatch(rhs);
      if (quoted != null) {
        final raw = quoted.group(1)!;
        if (!raw.contains(r'$')) {
          found.addAll(_assetsForPath(_normalizeAssetKey(raw), assetsByKey));
        }
      }

      for (final symbol in constToAssets.keys) {
        if (RegExp('\\b${RegExp.escape(symbol)}\\b').hasMatch(rhs)) {
          found.addAll(constToAssets[symbol]!);
        } else if (symbol.contains('.')) {
          final parts = symbol.split('.');
          if (rhs.contains(parts.first) &&
              RegExp('\\b${RegExp.escape(parts.last)}\\b').hasMatch(rhs)) {
            found.addAll(constToAssets[symbol]!);
          }
        }
      }

      if (found.isEmpty) continue;

      final startLine = _lineNumberForOffset(lines, match.start);
      final endLine = (startLine + 25).clamp(0, lines.length);
      final window = lines.sublist(startLine - 1, endLine).join('\n');
      final usedInApi = sessionApis.any((api) {
        final leaf = api.split('.').last;
        return RegExp(
          '${RegExp.escape(leaf)}\\s*\\([^;]*\\b$varName\\b',
          multiLine: true,
        ).hasMatch(window);
      }) ||
          RegExp(
            r'\b_?[A-Z]\w*(?:Image|Svg|Icon|Photo|Audio|Lottie|Media|Picture)\s*\([^;]*\b' +
                varName +
                r'\b',
            multiLine: true,
          ).hasMatch(window);
      if (!usedInApi) continue;

      for (final asset in found) {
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

  bool _isInsideUsageApi(
    String source,
    int offset,
    Set<String> sessionApis,
  ) {
    final start = (offset - 320).clamp(0, source.length);
    var window = _stripLineComments(source.substring(start, offset));

    for (final api in sessionApis) {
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

    // Generic wrappers, including private `_ArtCardImage(`
    if (RegExp(
      r'\b_?[A-Z]\w*(?:Image|Svg|Icon|Photo|Audio|Lottie|Media|Picture)\s*\(',
    ).hasMatch(window)) {
      return true;
    }

    final fields = config.pathFieldNames.join('|');
    if (RegExp('(?:$fields)\\s*:\\s*\$').hasMatch(window.trimRight())) {
      final start2 = (offset - 450).clamp(0, source.length);
      final wider = _stripLineComments(source.substring(start2, offset));
      for (final api in sessionApis) {
        final name = api.split('.').first;
        if (RegExp('${RegExp.escape(name)}\\s*\\(').hasMatch(wider)) {
          return true;
        }
      }
      if (RegExp(
        r'\b_?[A-Z]\w*(?:Image|Svg|Icon|Photo|Audio|Lottie|Media|Picture)\s*\(',
      ).hasMatch(wider)) {
        return true;
      }
    }
    return false;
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

  /// Collect **narrow** dynamic patterns. Broad roots are dropped.
  List<_DynamicPattern> _collectDynamicPatterns(
    Map<String, String> sources,
    Map<String, String> consts,
  ) {
    final out = <_DynamicPattern>[];
    final re = RegExp(r'''['"]([^'"]*\$[^'"]+)['"]''');
    for (final source in sources.values) {
      for (final m in re.allMatches(source)) {
        final template = m.group(1)!;
        final partial = _resolveInterpolationPartial(template, consts);
        final cut = partial.indexOf(r'$');
        if (cut <= 0) continue;

        var before = partial.substring(0, cut);
        final after = partial.substring(cut);
        final slash = before.lastIndexOf('/');
        if (slash < 0) continue;

        // letter_$safe → name prefix "letter_"
        String? namePrefix;
        final afterSlash = before.substring(slash + 1);
        if (afterSlash.isNotEmpty && RegExp(r'^[\w-]+$').hasMatch(afterSlash)) {
          namePrefix = afterSlash;
        }
        final directory = before.substring(0, slash + 1);

        String? extension;
        final extMatch = RegExp(r'\.([a-zA-Z0-9]+)\s*$').firstMatch(after);
        if (extMatch != null) {
          extension = '.${extMatch.group(1)!.toLowerCase()}';
        }

        // Breadth is judged on the *logical* resolved directory first.
        // Aliasing a broad root (assets/audio/ → bundled_media/audio/) must
        // NOT unlock shielding of the whole pack.
        var canonical = directory.endsWith('/') ? directory : '$directory/';
        if (_isTooBroadDirectory(canonical)) continue;

        final dirs = <String>{canonical, ..._aliasedPaths(canonical)};
        for (final entry in config.pathAliases.entries) {
          final logical = entry.key;
          final physical = entry.value;
          if (canonical.startsWith(logical)) {
            dirs.add('$physical${canonical.substring(logical.length)}');
          }
          if (canonical.startsWith(physical)) {
            dirs.add('$logical${canonical.substring(physical.length)}');
          }
        }

        for (var dir in dirs) {
          if (!dir.endsWith('/')) dir = '$dir/';
          if (_isTooBroadDirectory(dir)) continue;
          out.add(
            _DynamicPattern(
              directory: dir,
              extension: extension,
              namePrefix: namePrefix,
              snippet:
                  'Narrow template $dir*${extension ?? ''} ← `$template`',
            ),
          );
        }
      }
    }
    return out;
  }

  bool _isTooBroadDirectory(String directory) {
    final parts =
        directory.split('/').where((p) => p.isNotEmpty).toList(growable: false);
    if (parts.length < config.minTemplateDirDepth) return true;

    // Exact alias roots are pack roots — never shield everything under them.
    for (final entry in config.pathAliases.entries) {
      final logical = entry.key.replaceAll('\\', '/');
      final physical = entry.value.replaceAll('\\', '/');
      final l = logical.endsWith('/') ? logical : '$logical/';
      final p = physical.endsWith('/') ? physical : '$physical/';
      if (directory == l || directory == p) return true;
    }

    // Common shallow pack roots even without aliases configured.
    const blocked = {
      'assets/',
      'assets/images/',
      'assets/svgs/',
      'assets/icons/',
      'assets/audio/',
      'assets/bundled_media/',
      'assets/media/',
    };
    if (blocked.contains(directory)) return true;
    return false;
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
        hints.add('${parts.sublist(0, imagesIdx + 1).join('/')}/');
      }
    }
    return hints.toList()..sort();
  }

  SmartAssetUsageKind _classify(List<SmartAssetReference> refs) {
    if (refs.isEmpty) return SmartAssetUsageKind.unused;
    if (refs.any(
      (r) =>
          r.kind == SmartAssetUsageKind.used ||
          r.kind == SmartAssetUsageKind.widget,
    )) {
      return SmartAssetUsageKind.used;
    }
    if (refs.any((r) => r.hasSourceEvidence)) {
      return SmartAssetUsageKind.unresolved;
    }
    if (refs.any(
      (r) =>
          r.kind == SmartAssetUsageKind.unresolved ||
          r.kind == SmartAssetUsageKind.indirect ||
          r.kind == SmartAssetUsageKind.referenceOnly,
    )) {
      return SmartAssetUsageKind.unresolved;
    }
    if (refs.any((r) => r.kind == SmartAssetUsageKind.likelyUsed)) {
      return SmartAssetUsageKind.likelyUsed;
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
