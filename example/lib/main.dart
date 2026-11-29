import 'package:flutter_smart_unused_assets_check/flutter_smart_unused_assets_check.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  runApp(const UnusedAssetsCheckExampleApp());
}

class UnusedAssetsCheckExampleApp extends StatelessWidget {
  const UnusedAssetsCheckExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Unused Assets Check',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0F766E)),
        useMaterial3: true,
      ),
      home: const DemoHome(),
    );
  }
}

/// Demo screen: one asset is used, one is only named, two are unused.
class DemoHome extends StatelessWidget {
  const DemoHome({super.key});

  static const _usedAsset = 'assets/images/used.png';
  // Path mentioned in code but not loaded by an Image/Svg API.
  static const _mentionedOnly = 'assets/images/mentioned.png';

  SmartAssetScanResult _scanInMemory() {
    return const SmartAssetAnalyzer().scanSources(
      assets: const [
        _usedAsset,
        _mentionedOnly,
        'assets/images/orphan.png',
        'assets/svgs/unused.svg',
      ],
      sources: {
        'lib/main.dart': """
import 'package:flutter/widgets.dart';

Widget used() => Image.asset('$_usedAsset');

class Paths {
  static const leftover = '$_mentionedOnly';
}
""",
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final result = _scanInMemory();

    return Scaffold(
      appBar: AppBar(title: const Text('Unused Assets Check')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'This demo inventories sample assets and classifies them by real '
            'widget usage (Image.asset / AssetImage / SvgPicture.asset), not '
            'mere string mentions.',
          ),
          const SizedBox(height: 12),
          // Real widget use so the package example also exercises Image.asset.
          const Text('Live Image.asset for used.png:'),
          const SizedBox(height: 8),
          Image.asset(
            _usedAsset,
            height: 48,
            errorBuilder: (context, error, stackTrace) {
              return const Text('(placeholder — demo PNG is a tiny stub file)');
            },
          ),
          const SizedBox(height: 20),
          _section(
            context,
            title: 'USED (${result.used.length})',
            color: const Color(0xFF15803D),
            reports: result.used,
          ),
          _section(
            context,
            title: 'REFERENCED only (${result.referenceOnly.length})',
            color: const Color(0xFFC2410C),
            reports: result.referenceOnly,
          ),
          _section(
            context,
            title: 'UNUSED (${result.unused.length})',
            color: const Color(0xFFB91C1C),
            reports: result.unused,
          ),
          const SizedBox(height: 12),
          Text(
            'CLI: dart run flutter_smart_unused_assets_check '
            '--assets assets/images --assets assets/svgs',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  Widget _section(
    BuildContext context, {
    required String title,
    required Color color,
    required List<SmartAssetReport> reports,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 8),
          if (reports.isEmpty)
            const Text('(none)')
          else
            ...reports.map((report) {
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  dense: true,
                  title: Text(report.assetPath),
                  subtitle: report.references.isEmpty
                      ? const Text('No Dart references')
                      : Text(
                          report.references
                              .map((r) => '${r.file}:${r.line} [${r.kind.name}]')
                              .join('\n'),
                        ),
                ),
              );
            }),
        ],
      ),
    );
  }
}
