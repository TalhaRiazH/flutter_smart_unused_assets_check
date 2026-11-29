// ignore_for_file: avoid_print

import 'dart:io';

import 'smart_asset_analyzer.dart';
import 'smart_asset_config.dart';
import 'smart_asset_issue.dart';

/// Shared CLI entry used by both package-named and short bin scripts.
void runUnusedAssetsCli(List<String> args) {
  if (args.contains('--help') || args.contains('-h')) {
    _usage();
    exit(0);
  }

  final projectRoot = _flagValue(args, '--project') ?? Directory.current.path;
  final configPath =
      _flagValue(args, '--config') ?? '$projectRoot/unused_assets.yaml';

  var config = SmartAssetAnalyzerConfig.loadFromFile(configPath) ??
      const SmartAssetAnalyzerConfig();

  final typesFlag = _flagValue(args, '--types');
  final minDepth = int.tryParse(_flagValue(args, '--min-template-depth') ?? '');
  final cliConfig = SmartAssetAnalyzerConfig(
    usageApis: _multiFlag(args, '--usage-api'),
    pathAliases: _parseAliases(_multiFlag(args, '--path-alias')),
    ignorePaths: _multiFlag(args, '--ignore-path'),
    failOnIndirect: args.contains('--fail-on-indirect') ||
        args.contains('--fail-on-unresolved'),
    failOnUnresolved: args.contains('--fail-on-unresolved') ||
        args.contains('--fail-on-indirect'),
    assetTypes: typesFlag == null
        ? const []
        : typesFlag
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList(),
    assumeFolderUsedIfTemplate: config.assumeFolderUsedIfTemplate,
    minTemplateDirDepth: minDepth ?? config.minTemplateDirDepth,
  );
  config = config.merge(cliConfig);
  if (args.contains('--no-assume-folder-templates')) {
    config = SmartAssetAnalyzerConfig(
      usageApis: config.usageApis,
      pathAliases: config.pathAliases,
      ignorePaths: config.ignorePaths,
      failOnIndirect: config.failOnIndirect,
      failOnUnresolved: config.failOnUnresolved,
      assetTypes: config.assetTypes,
      assumeFolderUsedIfTemplate: false,
      minTemplateDirDepth: config.minTemplateDirDepth,
      pathFieldNames: config.pathFieldNames,
    );
  }

  final assetArgs = _multiFlag(args, '--assets');
  final assetPaths = assetArgs.isNotEmpty
      ? assetArgs
      : _defaultAssetPaths(projectRoot);

  if (assetPaths.isEmpty) {
    stderr.writeln(
      'No asset folders found. Pass --assets assets/images --assets assets/svgs',
    );
    exit(2);
  }

  final analyzer = SmartAssetAnalyzer(config: config);
  final result = analyzer.scanProject(
    projectRoot: projectRoot,
    assetPaths: assetPaths,
  );

  stdout.writeln(
    'Scanned ${result.scannedAssetCount} asset(s) across '
    '${result.scannedDartFileCount} Dart file(s).\n',
  );
  stdout.writeln(
    'Summary: used=${result.used.length}  '
    'likelyUsed=${result.likelyUsed.length}  '
    'unresolved=${result.unresolved.length}  '
    'unused=${result.unused.length}',
  );
  stdout.writeln(
    '  unresolved_with_evidence=${result.unresolvedWithEvidenceCount}  '
    'template_only=${result.templateOnlyCount}',
  );
  stdout.writeln(
    'Note: UNUSED is a review list, not a mass-delete list. Also check '
    'launcher/splash tool configs, custom loaders, and duplicate trees.\n'
    'unused=0 does NOT mean the app is clean.\n',
  );

  if (result.duplicateTreeHints.isNotEmpty) {
    stdout.writeln('Duplicate-tree hint — consider --ignore-path:');
    for (final hint in result.duplicateTreeHints) {
      stdout.writeln('  $hint');
    }
    stdout.writeln();
  }

  _printSection('USED (confirmed loader / multi-hop)', result.used);
  _printSection(
    'LIKELY_USED (narrow dynamic template only — not proof)',
    result.likelyUsed,
  );
  _printSection(
    'UNRESOLVED (referenced, no confirmed loader — review)',
    result.unresolved,
  );
  _printUnused(result.unused);

  final unusedCount = result.unused.length;
  final unresolvedCount = result.unresolved.length;

  if (unusedCount == 0 &&
      unresolvedCount == 0 &&
      result.likelyUsed.isEmpty) {
    stdout.writeln('All assets look used in asset APIs.');
    exit(0);
  }

  stdout.writeln(
    '\n$unusedCount unused (CI), $unresolvedCount unresolved, '
    '${result.likelyUsed.length} likelyUsed(template).',
  );

  if (unusedCount > 0) {
    exit(1);
  }
  if ((config.failOnUnresolved || config.failOnIndirect) &&
      unresolvedCount > 0) {
    exit(1);
  }
  exit(0);
}

void _printSection(String title, List<SmartAssetReport> reports) {
  stdout.writeln('=== $title (${reports.length}) ===');
  if (reports.isEmpty) {
    stdout.writeln('(none)\n');
    return;
  }
  for (final report in reports) {
    stdout.writeln(report.assetPath);
    if (report.note != null) {
      stdout.writeln('  note: ${report.note}');
    }
    for (final ref in report.references) {
      stdout.writeln(
        '  ${ref.file}:${ref.line}  [${ref.kind.name}]  ${ref.snippet}',
      );
    }
  }
  stdout.writeln();
}

void _printUnused(List<SmartAssetReport> reports) {
  stdout.writeln(
    '=== UNUSED (review before deleting) (${reports.length}) ===',
  );
  if (reports.isEmpty) {
    stdout.writeln('(none)\n');
    return;
  }
  for (final report in reports) {
    stdout.writeln(report.assetPath);
    if (report.note != null) {
      stdout.writeln('  why: ${report.note}');
    }
  }
  stdout.writeln();
}

Map<String, String> _parseAliases(List<String> raw) {
  final out = <String, String>{};
  for (final item in raw) {
    final sep = item.contains('=>')
        ? '=>'
        : (item.contains('=') ? '=' : null);
    if (sep == null) {
      stderr.writeln(
        'Ignoring bad --path-alias "$item" (expected logical=physical).',
      );
      continue;
    }
    final i = item.indexOf(sep);
    final logical = item.substring(0, i).trim();
    final physical = item.substring(i + sep.length).trim();
    if (logical.isEmpty || physical.isEmpty) {
      stderr.writeln(
        'Ignoring bad --path-alias "$item" (expected logical=physical).',
      );
      continue;
    }
    out[logical] = physical;
  }
  return out;
}

List<String> _defaultAssetPaths(String projectRoot) {
  const candidates = [
    'assets',
    'assets/images',
    'assets/svgs',
    'assets/icons',
    'assets/lottie',
    'assets/bundled_media',
  ];
  return candidates
      .where((p) => Directory('$projectRoot/$p').existsSync())
      .toList();
}

String? _flagValue(List<String> args, String name) {
  final i = args.indexOf(name);
  if (i < 0 || i + 1 >= args.length) return null;
  return args[i + 1];
}

List<String> _multiFlag(List<String> args, String name) {
  final out = <String>[];
  for (var i = 0; i < args.length; i++) {
    if (args[i] == name && i + 1 < args.length) {
      out.add(args[i + 1]);
      i++;
    }
  }
  return out;
}

void _usage() {
  stdout.writeln('''
flutter_smart_unused_assets_check — find unused Flutter assets (any app)

Confidence tiers:
  USED         confirmed loader / multi-hop
  LIKELY_USED  narrow dynamic template only (not proof)
  UNRESOLVED   referenced without confirmed loader
  UNUSED       safe delete candidate (CI fails on these)

Options:
  --project PATH
  --config PATH                 default: unused_assets.yaml
  --assets PATH                 repeatable
  --usage-api NAME              extra loader (repeatable)
  --path-alias L=P              logical=physical prefix
  --ignore-path PREFIX
  --types images,svg,audio
  --min-template-depth N        default 3 (blocks assets/images/ roots)
  --fail-on-unresolved          also exit 1 on unresolved
  --no-assume-folder-templates
  -h, --help

Important:
  unused=0 does NOT mean the app is clean.
  Broad templates like assets/images/\$x are ignored so they cannot hide
  dead assets under an entire pack root.
''');
}
