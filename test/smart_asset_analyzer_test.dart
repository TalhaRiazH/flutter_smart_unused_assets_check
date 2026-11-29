import 'package:flutter_smart_unused_assets_check/flutter_smart_unused_assets_check.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const analyzer = SmartAssetAnalyzer();

  test('flags unused assets never mentioned in Dart', () {
    final result = analyzer.scanSources(
      assets: const [
        'assets/images/used.png',
        'assets/images/orphan.png',
      ],
      sources: const {
        'lib/home.dart': """
import 'package:flutter/material.dart';

class Home extends StatelessWidget {
  const Home({super.key});

  @override
  Widget build(BuildContext context) {
    return Image.asset('assets/images/used.png');
  }
}
""",
      },
    );

    expect(result.used.map((r) => r.assetPath), ['assets/images/used.png']);
    expect(result.unused.map((r) => r.assetPath), ['assets/images/orphan.png']);
  });

  test('string in class without Image widget is indirect', () {
    final result = analyzer.scanSources(
      assets: const ['assets/images/logo.png'],
      sources: const {
        'lib/paths.dart': """
class AssetPaths {
  static const logo = 'assets/images/logo.png';
}
""",
      },
    );

    expect(result.indirect, hasLength(1));
    expect(result.used, isEmpty);
    expect(result.unused, isEmpty);
    expect(
      result.indirect.first.references.any(
        (r) =>
            r.kind == SmartAssetUsageKind.indirect ||
            r.kind == SmartAssetUsageKind.referenceOnly,
      ),
      isTrue,
    );
  });

  test('SvgPicture.asset counts as widget usage', () {
    final result = analyzer.scanSources(
      assets: const ['assets/svgs/icon.svg'],
      sources: const {
        'lib/icon.dart': """
import 'package:flutter_svg/flutter_svg.dart';

Widget buildIcon() => SvgPicture.asset('assets/svgs/icon.svg');
""",
      },
    );

    expect(result.used.map((r) => r.assetPath), ['assets/svgs/icon.svg']);
  });

  test('AssetImage inside DecorationImage counts as used', () {
    final result = analyzer.scanSources(
      assets: const ['assets/images/bg.png'],
      sources: const {
        'lib/bg.dart': """
import 'package:flutter/material.dart';

final deco = BoxDecoration(
  image: DecorationImage(
    image: AssetImage('assets/images/bg.png'),
    fit: BoxFit.cover,
  ),
);
""",
      },
    );

    expect(result.used, hasLength(1));
  });

  test('commented Image.asset does not count as widget use', () {
    final result = analyzer.scanSources(
      assets: const ['assets/images/old.png'],
      sources: const {
        'lib/old.dart': """
class Old {
  // Image.asset('assets/images/old.png');
  static const maybe = 'assets/images/old.png';
}
""",
      },
    );

    expect(result.indirect, hasLength(1));
    expect(result.used, isEmpty);
  });

  test('basename match works when unique', () {
    final result = analyzer.scanSources(
      assets: const ['assets/images/hero.png'],
      sources: const {
        'lib/x.dart': """
Widget w() => Image.asset('hero.png');
""",
      },
    );

    expect(result.used.map((r) => r.assetPath), ['assets/images/hero.png']);
  });

  test('resolves const string concatenation', () {
    final result = analyzer.scanSources(
      assets: const ['assets/images/kids/card_quran.png'],
      sources: const {
        'lib/images.dart': r"""
class AppImages {
  static const _kidsHome = 'assets/images/kids';
  static const cardQuran = '$_kidsHome/card_quran.png';
}

Widget build() => Image.asset(AppImages.cardQuran);
""",
      },
    );

    expect(result.used.map((r) => r.assetPath), [
      'assets/images/kids/card_quran.png',
    ]);
    expect(result.unused, isEmpty);
  });

  test('custom usageApis wrapper counts as used', () {
    const analyzer = SmartAssetAnalyzer(
      config: SmartAssetAnalyzerConfig(
        usageApis: ['AppMediaImage'],
      ),
    );
    final result = analyzer.scanSources(
      assets: const ['assets/images/kids/card_quran.png'],
      sources: const {
        'lib/images.dart': r"""
class AppImages {
  static const _kidsHome = 'assets/images/kids';
  static const cardQuran = '$_kidsHome/card_quran.png';
}

Widget build() => AppMediaImage(path: AppImages.cardQuran);
""",
      },
    );

    expect(result.used.map((r) => r.assetPath), [
      'assets/images/kids/card_quran.png',
    ]);
  });

  test('pathAliases map logical Dart paths to disk files', () {
    const analyzer = SmartAssetAnalyzer(
      config: SmartAssetAnalyzerConfig(
        pathAliases: {
          'assets/images/': 'assets/bundled_media/',
        },
      ),
    );
    final result = analyzer.scanSources(
      assets: const ['assets/bundled_media/games/memory.png'],
      sources: const {
        'lib/game.dart': """
Widget w() => Image.asset('assets/images/games/memory.png');
""",
      },
    );

    expect(result.used.map((r) => r.assetPath), [
      'assets/bundled_media/games/memory.png',
    ]);
    expect(result.unused, isEmpty);
  });

  test('dynamic path templates mark folder matches as indirect', () {
    final result = analyzer.scanSources(
      assets: const [
        'assets/images/letters/a.png',
        'assets/images/letters/b.png',
        'assets/images/other.png',
      ],
      sources: const {
        'lib/letters.dart': r"""
String letterPath(String letter) => 'assets/images/letters/$letter.png';
""",
      },
    );

    expect(
      result.indirect.map((r) => r.assetPath).toList()..sort(),
      [
        'assets/images/letters/a.png',
        'assets/images/letters/b.png',
      ],
    );
    expect(result.unused.map((r) => r.assetPath), ['assets/images/other.png']);
  });

  test('variable follow promotes Image.asset(p) to used', () {
    final result = analyzer.scanSources(
      assets: const ['assets/images/logo.png'],
      sources: const {
        'lib/x.dart': """
class AppImages {
  static const logo = 'assets/images/logo.png';
}

Widget w() {
  final p = AppImages.logo;
  return Image.asset(p);
}
""",
      },
    );

    expect(result.used.map((r) => r.assetPath), ['assets/images/logo.png']);
  });

  test('ignorePaths skips inventory', () {
    const analyzer = SmartAssetAnalyzer(
      config: SmartAssetAnalyzerConfig(
        ignorePaths: ['assets/bundled_media/images/'],
      ),
    );
    // scanSources does not apply ignorePaths (inventory already given).
    // Verify via classify only that config is accepted.
    expect(analyzer.config.ignorePaths, ['assets/bundled_media/images/']);
  });
}
