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

  test('multi-hop model field to custom loader is used', () {
    const analyzer = SmartAssetAnalyzer(
      config: SmartAssetAnalyzerConfig(
        usageApis: ['AppMediaImage'],
        pathAliases: {
          'assets/images/': 'assets/bundled_media/',
        },
      ),
    );
    final result = analyzer.scanSources(
      assets: const ['assets/bundled_media/games/memory.png'],
      sources: const {
        'lib/catalog.dart': """
class AppImages {
  static const gameMemory = 'assets/images/games/memory.png';
}

class Game {
  const Game({required this.imagePath});
  final String imagePath;
}

const games = [
  Game(imagePath: AppImages.gameMemory),
];
""",
        'lib/ui.dart': """
Widget tile(Game game) => AppMediaImage(path: game.imagePath);
""",
      },
    );

    expect(result.used.map((r) => r.assetPath), [
      'assets/bundled_media/games/memory.png',
    ]);
    expect(result.unused, isEmpty);
  });

  test('nested private const interpolation in list literal', () {
    final result = analyzer.scanSources(
      assets: const [
        'assets/images/english_spell_words/animals/cat.png',
        'assets/images/english_spell_words/animals/dog.png',
      ],
      sources: const {
        'lib/spell.dart': r"""
class SpellCatalog {
  static const _animalsDir = 'assets/images/english_spell_words/animals';

  static final words = [
    _SpellWord(imageAsset: '$_animalsDir/cat.png'),
    _SpellWord(imageAsset: '$_animalsDir/dog.png'),
  ];
}

class _SpellWord {
  _SpellWord({required this.imageAsset});
  final String imageAsset;
}
""",
      },
    );

    expect(result.unused, isEmpty);
    expect(result.reports.every((r) => !r.isLikelyUnused), isTrue);
  });

  test('AudioSource.asset and MediaAssets.audioSource count as used', () {
    const analyzer = SmartAssetAnalyzer(
      config: SmartAssetAnalyzerConfig(
        usageApis: ['MediaAssets.audioSource'],
        pathAliases: {
          'assets/audio/': 'assets/bundled_media/audio/',
        },
      ),
    );
    final result = analyzer.scanSources(
      assets: const [
        'assets/bundled_media/audio/click.mp3',
        'assets/bundled_media/audio/win.mp3',
      ],
      sources: const {
        'lib/audio.dart': r"""
class MediaAssets {
  static const _sfx = 'assets/audio';
  static void click() => audioSource('$_sfx/click.mp3');
  static void audioSource(String path) {}
}

void play() {
  setAudioSource(AudioSource.asset('assets/audio/win.mp3'));
  MediaAssets.audioSource('assets/audio/click.mp3');
}
""",
      },
    );

    expect(
      result.used.map((r) => r.assetPath).toList()..sort(),
      [
        'assets/bundled_media/audio/click.mp3',
        'assets/bundled_media/audio/win.mp3',
      ],
    );
  });

  test('stem alias matches png reference to webp on disk', () {
    const analyzer = SmartAssetAnalyzer(
      config: SmartAssetAnalyzerConfig(
        pathAliases: {
          'assets/images/': 'assets/bundled_media/',
        },
      ),
    );
    final result = analyzer.scanSources(
      assets: const ['assets/bundled_media/games/memory.webp'],
      sources: const {
        'lib/g.dart': """
Widget w() => Image.asset('assets/images/games/memory.png');
""",
      },
    );

    expect(result.used.map((r) => r.assetPath), [
      'assets/bundled_media/games/memory.webp',
    ]);
  });

  test('dynamic template with resolved const dir', () {
    const analyzer = SmartAssetAnalyzer(
      config: SmartAssetAnalyzerConfig(
        pathAliases: {
          'assets/audio/': 'assets/bundled_media/audio/',
        },
      ),
    );
    final result = analyzer.scanSources(
      assets: const [
        'assets/bundled_media/audio/a.mp3',
        'assets/bundled_media/audio/b.mp3',
      ],
      sources: const {
        'lib/a.dart': r"""
class MediaAssets {
  static const _sfx = 'assets/audio';
  static String path(String key) => '$_sfx/$key';
}
""",
      },
    );

    expect(result.unused, isEmpty);
    expect(result.indirect, hasLength(2));
  });

  test('parses unused_assets.yaml subset', () {
    final config = SmartAssetAnalyzerConfig.parseYamlSubset('''
usage_apis:
  - AppMediaImage
  - AppMediaSvg
path_aliases:
  assets/images/: assets/bundled_media/
ignore_paths:
  - assets/bundled_media/images/
types: images,svg
fail_on_indirect: false
''');

    expect(config.usageApis, ['AppMediaImage', 'AppMediaSvg']);
    expect(config.pathAliases['assets/images/'], 'assets/bundled_media/');
    expect(config.ignorePaths, ['assets/bundled_media/images/']);
    expect(config.assetTypes, ['images', 'svg']);
  });
}
