#!/usr/bin/env dart
// ignore_for_file: avoid_print

import 'dart:io';

import 'package:flutter_smart_unused_assets_check/static.dart';

void main(List<String> args) {
  if (args.contains('--help') || args.contains('-h')) {
    _usage();
    exit(0);
  }

  final projectRoot = _flagValue(args, '--project') ?? Directory.current.path;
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

  final config = SmartAssetAnalyzerConfig(
    usageApis: _multiFlag(args, '--usage-api'),
    pathAliases: _parseAliases(_multiFlag(args, '--path-alias')),
    ignorePaths: _multiFlag(args, '--ignore-path'),
    failOnIndirect: args.contains('--fail-on-indirect'),
  );

  final analyzer = SmartAssetAnalyzer(config: config);
  final result = analyzer.scanProject(
    projectRoot: projectRoot,
    assetPaths: assetPaths,
  );

  stdout.writeln(
    'Scanned ${result.scannedAssetCount} asset(s) across '
    '${result.scannedDartFileCount} Dart file(s).\n',
  );

  _printSection('USED (confirmed asset API load)', result.used);
  _printSection(
    'INDIRECT (const / map / wrapper / dynamic — warning only)',
    result.indirect,
  );
  _printSection('UNUSED (confirmed — no resolved reference)', result.unused);

  final unusedCount = result.unused.length;
  final indirectCount = result.indirect.length;

  if (unusedCount == 0 && indirectCount == 0) {
    stdout.writeln('All assets look used in asset APIs.');
    exit(0);
  }

  stdout.writeln(
    '\n$unusedCount confirmed unused, $indirectCount indirect/unresolved.',
  );

  if (unusedCount > 0) {
    exit(1);
  }
  if (config.failOnIndirect && indirectCount > 0) {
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
    for (final ref in report.references) {
      stdout.writeln(
        '  ${ref.file}:${ref.line}  [${ref.kind.name}]  ${ref.snippet}',
      );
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
flutter_smart_unused_assets_check — find unused Flutter assets

Usage:
  dart run flutter_smart_unused_assets_check [options]

Options:
  --project PATH              Flutter app root (default: .)
  --assets PATH               Asset folder (repeatable)
  --usage-api NAME            Extra loader API, e.g. AppMediaImage (repeatable)
  --path-alias L=P            Map logical prefix to disk prefix (repeatable)
                              e.g. assets/images/=assets/bundled_media/
  --ignore-path PREFIX        Skip inventory under this prefix (repeatable)
  --fail-on-indirect          Exit 1 on indirect usage too (default: off)
  -h, --help                  Show this help

Examples:
  dart run flutter_smart_unused_assets_check
  dart run flutter_smart_unused_assets_check --assets assets/images
  dart run flutter_smart_unused_assets_check \\
    --usage-api AppMediaImage \\
    --path-alias assets/images/=assets/bundled_media/

Exit codes:
  0  no confirmed unused (indirect warnings alone do not fail)
  1  confirmed unused found (or indirect if --fail-on-indirect)
  2  invalid arguments / missing paths

Note:
  USED = confirmed load via a known / configured asset API.
  Many apps need --usage-api and --path-alias for custom loaders and remaps.
''');
}
