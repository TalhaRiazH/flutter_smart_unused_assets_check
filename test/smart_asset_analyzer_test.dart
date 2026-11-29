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
Widget build() => Image.asset('assets/images/used.png');
""",
      },
    );

    expect(result.used.map((r) => r.assetPath), ['assets/images/used.png']);
    expect(result.unused.map((r) => r.assetPath), ['assets/images/orphan.png']);
  });

  test('bare const path without loader is unresolved, not used', () {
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

    expect(result.unresolved, hasLength(1));
    expect(result.used, isEmpty);
    expect(result.unused, isEmpty);
  });

  test('SvgPicture.asset counts as used', () {
    final result = analyzer.scanSources(
      assets: const ['assets/svgs/icon.svg'],
      sources: const {
        'lib/icon.dart': """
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

  test('commented Image.asset does not count as used', () {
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

    expect(result.unresolved, hasLength(1));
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

  test('AppMediaImage works without YAML (built-in / heuristic)', () {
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

  test('narrow dynamic templates are likelyUsed; outsiders stay unused', () {
    final result = analyzer.scanSources(
      assets: const [
        'assets/images/letters/a.png',
        'assets/images/letters/b.png',
        'assets/images/other.png',
        'assets/images/logo_animated.gif',
      ],
      sources: const {
        'lib/letters.dart': r"""
String letterPath(String letter) => 'assets/images/letters/$letter.png';
""",
      },
    );

    expect(
      result.likelyUsed.map((r) => r.assetPath).toList()..sort(),
      [
        'assets/images/letters/a.png',
        'assets/images/letters/b.png',
      ],
    );
    expect(
      result.unused.map((r) => r.assetPath).toList()..sort(),
      [
        'assets/images/logo_animated.gif',
        'assets/images/other.png',
      ],
    );
  });

  test('broad pack-root templates must not zero-out unused', () {
    const analyzer = SmartAssetAnalyzer(
      config: SmartAssetAnalyzerConfig(
        pathAliases: {
          'assets/images/': 'assets/bundled_media/',
        },
      ),
    );
    final result = analyzer.scanSources(
      assets: const [
        'assets/bundled_media/my_stars/star.png',
        'assets/bundled_media/logo_animated.gif',
        'assets/bundled_media/app_icon.png',
        'assets/bundled_media/english_hub/english_rhymes_cat.png',
      ],
      sources: const {
        'lib/a.dart': r"""
class Media {
  // Resolves to assets/images/$key — depth 2 pack root → rejected as broad
  static const _root = 'assets/images';
  static String p(String key) => '$_root/$key';
}
""",
      },
    );

    expect(result.likelyUsed, isEmpty);
    expect(result.unused, hasLength(4));
    expect(result.used, isEmpty);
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

  test('multi-hop catalog field to AppMediaImage is used', () {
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
    expect(result.likelyUsed, isEmpty);
  });

  test('nested private const interpolation is unresolved without loader', () {
    final result = analyzer.scanSources(
      assets: const [
        'assets/images/english_spell_words/animals/cat.png',
        'assets/images/english_spell_words/animals/dog.png',
        'assets/images/orphan.png',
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

    expect(
      result.unresolved.map((r) => r.assetPath).toList()..sort(),
      [
        'assets/images/english_spell_words/animals/cat.png',
        'assets/images/english_spell_words/animals/dog.png',
      ],
    );
    expect(result.unused.map((r) => r.assetPath), ['assets/images/orphan.png']);
  });

  test('AudioSource.asset counts as used with aliases', () {
    const analyzer = SmartAssetAnalyzer(
      config: SmartAssetAnalyzerConfig(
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
        'lib/audio.dart': """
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

  test('narrow const-dir dynamic audio template is likelyUsed only in that folder', () {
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
        'assets/bundled_media/games/memory.png',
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

    // assets/audio/ is depth 2 → too broad → audio files unused too
    expect(result.likelyUsed, isEmpty);
    expect(
      result.unused.map((r) => r.assetPath).toList()..sort(),
      [
        'assets/bundled_media/audio/a.mp3',
        'assets/bundled_media/audio/b.mp3',
        'assets/bundled_media/games/memory.png',
      ],
    );
  });

  test('deeper audio folder template is likelyUsed for that dir only', () {
    const analyzer = SmartAssetAnalyzer(
      config: SmartAssetAnalyzerConfig(
        pathAliases: {
          'assets/audio/': 'assets/bundled_media/audio/',
        },
      ),
    );
    final result = analyzer.scanSources(
      assets: const [
        'assets/bundled_media/audio/sfx/a.mp3',
        'assets/bundled_media/audio/sfx/b.mp3',
        'assets/bundled_media/audio/music/theme.mp3',
        'assets/bundled_media/games/memory.png',
      ],
      sources: const {
        'lib/a.dart': r"""
class MediaAssets {
  static const _sfx = 'assets/audio/sfx';
  static String path(String key) => '$_sfx/$key';
}
""",
      },
    );

    expect(
      result.likelyUsed.map((r) => r.assetPath).toList()..sort(),
      [
        'assets/bundled_media/audio/sfx/a.mp3',
        'assets/bundled_media/audio/sfx/b.mp3',
      ],
    );
    expect(
      result.unused.map((r) => r.assetPath).toList()..sort(),
      [
        'assets/bundled_media/audio/music/theme.mp3',
        'assets/bundled_media/games/memory.png',
      ],
    );
  });

  test('parses unused_assets.yaml subset', () {
    final config = SmartAssetAnalyzerConfig.parseYamlSubset('''
usage_apis:
  - CustomLoader
path_aliases:
  assets/images/: assets/bundled_media/
ignore_paths:
  - assets/bundled_media/images/
types: images,svg
min_template_dir_depth: 3
''');

    expect(config.usageApis, ['CustomLoader']);
    expect(config.pathAliases['assets/images/'], 'assets/bundled_media/');
    expect(config.minTemplateDirDepth, 3);
  });

  test('flutter_launcher_icons / splash paths in pubspec are used', () {
    final result = analyzer.scanSources(
      assets: const [
        'assets/images/app_icon.png',
        'assets/images/splash_logo.webp',
        'assets/images/orphan.png',
      ],
      sources: const {'lib/empty.dart': ''},
      toolConfigs: const {
        'pubspec.yaml': '''
name: demo
flutter_launcher_icons:
  image_path: assets/images/app_icon.png
flutter_native_splash:
  image: assets/images/splash_logo.webp
flutter:
  assets:
    - assets/images/orphan.png
''',
      },
    );

    expect(
      result.used.map((r) => r.assetPath).toList()..sort(),
      [
        'assets/images/app_icon.png',
        'assets/images/splash_logo.webp',
      ],
    );
    // flutter: assets: inventory alone must NOT mark orphan as used
    expect(result.unused.map((r) => r.assetPath), ['assets/images/orphan.png']);
  });

  test('private _ArtCardImage forwarding Image.asset is used', () {
    final result = analyzer.scanSources(
      assets: const [
        'assets/images/painting/art_card_a.jpg',
        'assets/images/painting/art_card_b.jpg',
      ],
      sources: const {
        'lib/art.dart': r"""
class AppImages {
  static const _painting = 'assets/images/painting';
  static const artCardA = '$_painting/art_card_a.jpg';
  static const artCardB = '$_painting/art_card_b.jpg';
}

class _ArtCardImage extends StatelessWidget {
  const _ArtCardImage({required this.path});
  final String path;

  @override
  Widget build(BuildContext context) => Image.asset(path);
}

Widget gallery() => Column(
  children: [
    _ArtCardImage(path: AppImages.artCardA),
    _ArtCardImage(path: AppImages.artCardB),
  ],
);
""",
      },
    );

    expect(
      result.used.map((r) => r.assetPath).toList()..sort(),
      [
        'assets/images/painting/art_card_a.jpg',
        'assets/images/painting/art_card_b.jpg',
      ],
    );
    expect(result.unused, isEmpty);
  });
}
