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

  test('string in class without Image widget is referenceOnly', () {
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

    expect(result.referenceOnly, hasLength(1));
    expect(result.used, isEmpty);
    expect(result.unused, isEmpty);
    expect(
      result.referenceOnly.first.references.first.kind,
      SmartAssetUsageKind.referenceOnly,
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

    // Path still appears as a live string → referenceOnly, not widget.
    expect(result.referenceOnly, hasLength(1));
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
}
