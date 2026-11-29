# flutter_smart_unused_assets_check

**CLI tool** that finds unused Flutter assets by **real widget usage**, not string mentions.

There is no runtime overlay or app host. You run it from the terminal (or CI). It inventories files under `assets/images`, `assets/svgs`, etc., then searches your Dart sources. An asset only counts as **used** when it is loaded through APIs like `Image.asset`, `AssetImage`, `SvgPicture.asset`, `Lottie.asset`, or `rootBundle.load`. A constant or comment that merely names the path is **reference-only**, not used.

**USED.** Terminal scan of a real app — assets loaded via `Image.asset` / `AssetImage` / `rootBundle`, with file and line.

![CLI showing USED assets with widget hits and line numbers](https://raw.githubusercontent.com/TalhaRiazH/flutter_smart_safe_area_images/main/screenshots/unused_assets_cli_used.png)

**UNUSED summary.** End of the report — unused paths plus the unused / reference-only counts.

![CLI unused asset list and summary counts](https://raw.githubusercontent.com/TalhaRiazH/flutter_smart_safe_area_images/main/screenshots/unused_assets_cli_unused.png)

**Step 1 — Add the package** (dev dependency is enough)

```bash
flutter pub add flutter_smart_unused_assets_check --dev
```

**Step 2 — Run the CLI from your app root**

```bash
dart run flutter_smart_unused_assets_check
```

That completes setup for most projects. The command auto-detects common folders (`assets/`, `assets/images`, `assets/svgs`, `assets/icons`, `assets/lottie`) when present.

## CLI commands

| Command | What it does |
| --- | --- |
| `dart run flutter_smart_unused_assets_check` | Scan the current project; auto-detect asset folders |
| `dart run flutter_smart_unused_assets_check --assets assets/images` | Scan only `assets/images` |
| `dart run flutter_smart_unused_assets_check --assets assets/images --assets assets/svgs` | Scan multiple folders |
| `dart run flutter_smart_unused_assets_check --project /path/to/app` | Scan another Flutter app |
| `dart run flutter_smart_unused_assets_check --project /path/to/app --assets assets` | Combine project root + asset path |
| `dart run flutter_smart_unused_assets_check --help` | Show usage |

### Examples

```bash
# From your Flutter app directory
cd my_flutter_app
dart run flutter_smart_unused_assets_check

# Explicit image + SVG folders
dart run flutter_smart_unused_assets_check \
  --assets assets/images \
  --assets assets/svgs

# Point at another project
dart run flutter_smart_unused_assets_check \
  --project ~/Documents/GitHub/my_app \
  --assets assets/images
```

### Exit codes (CI-friendly)

| Code | Meaning |
| --- | --- |
| `0` | All assets are used in widget / asset APIs |
| `1` | Unused and/or reference-only assets found |
| `2` | Invalid arguments or missing asset paths |

Example CI step:

```yaml
- name: Check unused assets
  run: dart run flutter_smart_unused_assets_check --assets assets/images --assets assets/svgs
```

## What you get

| Status | Meaning |
| --- | --- |
| **USED** | Path is an argument of `Image.asset` / `AssetImage` / `SvgPicture.asset` / similar |
| **REFERENCED only** | Path string exists in Dart, but not in an asset widget API |
| **UNUSED** | Never mentioned in scanned Dart files (`lib/` by default) |

```text
=== USED in Image / SVG / AssetImage APIs (1) ===
assets/images/used.png
  lib/home.dart:8  [widget]  return Image.asset('assets/images/used.png');

=== REFERENCED only (1) ===
assets/images/mentioned.png
  lib/paths.dart:3  [referenceOnly]  static const leftover = 'assets/images/mentioned.png';

=== UNUSED (never referenced in Dart) (1) ===
assets/images/orphan.png
```

## Optional — programmatic API

If you need the same scan inside your own tooling or tests (still not a runtime UI):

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

## Author

Talha Riaz  
[https://www.linkedin.com/in/talha-riaz-7a21a8219/](https://www.linkedin.com/in/talha-riaz-7a21a8219/)

## License

MIT
