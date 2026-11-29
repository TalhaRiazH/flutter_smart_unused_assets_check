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

  const analyzer = SmartAssetAnalyzer();
  final result = analyzer.scanProject(
    projectRoot: projectRoot,
    assetPaths: assetPaths,
  );

  stdout.writeln(
    'Scanned ${result.scannedAssetCount} asset(s) across '
    '${result.scannedDartFileCount} Dart file(s).\n',
  );

  _printSection('USED in Image / SVG / AssetImage APIs', result.used);
  _printSection(
    'REFERENCED only (string found, not in an asset widget API)',
    result.referenceOnly,
  );
  _printSection('UNUSED (never referenced in Dart)', result.unused);

  final unusedCount = result.unused.length;
  final refOnlyCount = result.referenceOnly.length;
  if (unusedCount == 0 && refOnlyCount == 0) {
    stdout.writeln('All assets look used in widget APIs.');
    exit(0);
  }

  stdout.writeln(
    '\n$unusedCount unused, $refOnlyCount reference-only '
    '(not loaded via Image/Svg/AssetImage).',
  );
  exit(1);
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

List<String> _defaultAssetPaths(String projectRoot) {
  const candidates = [
    'assets',
    'assets/images',
    'assets/svgs',
    'assets/icons',
    'assets/lottie',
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
  dart run flutter_smart_unused_assets_check [--project .] [--assets PATH]...

Examples:
  dart run flutter_smart_unused_assets_check
  dart run flutter_smart_unused_assets_check --assets assets/images --assets assets/svgs
  dart run flutter_smart_unused_assets_check --project /path/to/app --assets assets

Exit codes:
  0  all assets used in widget APIs
  1  unused and/or reference-only assets found
  2  invalid arguments / missing paths
''');
}
