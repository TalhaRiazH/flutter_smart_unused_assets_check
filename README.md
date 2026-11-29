# flutter_smart_unused_assets_check

Find unused Flutter assets — by **real widget usage**, not string mentions.

Point it at `assets/images`, `assets/svgs`, etc. It inventories every file, then searches your Dart sources. An asset only counts as **used** when it is loaded through APIs like `Image.asset`, `AssetImage`, `SvgPicture.asset`, `Lottie.asset`, or `rootBundle.load`. A constant or comment that merely names the path is **reference-only**, not used.

**Step 1 — Add the package**

```bash
flutter pub add flutter_smart_unused_assets_check
```

(Or path / git dependency until published.)

**Step 2 — Run the scanner**

```bash
# Auto-detects common folders: assets/, assets/images, assets/svgs, …
dart run flutter_smart_unused_assets_check

# Or pass folders explicitly:
dart run flutter_smart_unused_assets_check \
  --assets assets/images \
  --assets assets/svgs
```

Exit code `1` if unused or reference-only assets are found (CI-friendly).

## What you get

| Status | Meaning |
| --- | --- |
| **USED** | Path appears next to `Image.asset` / `AssetImage` / `SvgPicture.asset` / similar |
| **REFERENCED only** | Path string exists in Dart, but not in an asset widget API |
| **UNUSED** | Never mentioned in scanned Dart files |

Example report lines:

```text
=== UNUSED (never referenced in Dart) (1) ===
assets/images/orphan.png

=== REFERENCED only (1) ===
assets/images/mentioned.png
  lib/paths.dart:3  [referenceOnly]  static const leftover = 'assets/images/mentioned.png';

=== USED in Image / SVG / AssetImage APIs (1) ===
assets/images/used.png
  lib/home.dart:8  [widget]  return Image.asset('assets/images/used.png');
```

## Programmatic API

```dart
import 'package:flutter_smart_unused_assets_check/static.dart';

final result = const SmartAssetAnalyzer().scanProject(
  projectRoot: '.',
  assetPaths: ['assets/images', 'assets/svgs'],
);

for (final report in result.unused) {
  print(report.assetPath);
}
```

In-memory (tests):

```dart
const SmartAssetAnalyzer().scanSources(
  assets: ['assets/images/a.png'],
  sources: {'lib/a.dart': "Image.asset('assets/images/a.png');"},
);
```

## What more can be done

- `--project /path/to/app` to scan another app root
- Extend detection via the same analyzer APIs in your own tooling
- Pair with `flutter_smart_responsive_check` for layout smells

## Author

Talha Riaz  
[https://www.linkedin.com/in/talha-riaz-7a21a8219/](https://www.linkedin.com/in/talha-riaz-7a21a8219/)

## License

MIT
