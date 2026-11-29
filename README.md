# flutter_smart_unused_assets_check

**CLI tool** that finds unused Flutter assets with **const path resolution**, **custom loaders**, **path aliases**, and **dynamic templates** — not only `Image.asset('literal')`.

**USED** means a confirmed load via a known or configured asset API. Paths that only appear in consts, maps, or dynamic templates are **INDIRECT** (warnings). Only **confirmed UNUSED** fails CI by default.

**USED.** Terminal scan of a real app — assets loaded via `Image.asset` / `AssetImage` / `rootBundle`, with file and line.

![CLI showing USED assets with widget hits and line numbers](https://raw.githubusercontent.com/TalhaRiazH/flutter_smart_safe_area_images/main/screenshots/unused_assets_cli_used.png)

**UNUSED summary.** End of the report — unused paths plus unused / indirect counts.

![CLI unused asset list and summary counts](https://raw.githubusercontent.com/TalhaRiazH/flutter_smart_safe_area_images/main/screenshots/unused_assets_cli_unused.png)

**Step 1 — Add the package** (dev dependency is enough)

```bash
flutter pub add flutter_smart_unused_assets_check --dev
```

**Step 2 — Run the CLI from your app root**

```bash
dart run flutter_smart_unused_assets_check
```

## CLI commands

| Command | What it does |
| --- | --- |
| `dart run flutter_smart_unused_assets_check` | Scan current project; auto-detect asset folders |
| `… --assets assets/images` | Scan only that folder (repeatable) |
| `… --project /path/to/app` | Scan another Flutter app |
| `… --usage-api AppMediaImage` | Treat custom widget/API as a real loader (repeatable) |
| `… --path-alias assets/images/=assets/bundled_media/` | Map logical Dart paths → disk paths |
| `… --ignore-path assets/bundled_media/images/` | Skip inventory under a prefix |
| `… --fail-on-indirect` | Also exit `1` when only indirect usage remains |
| `… --help` | Show usage |

### Production-app example

```bash
dart run flutter_smart_unused_assets_check \
  --assets assets \
  --usage-api AppMediaImage \
  --path-alias assets/images/=assets/bundled_media/ \
  --ignore-path assets/bundled_media/images/
```

### Exit codes (CI-friendly)

| Code | Meaning |
| --- | --- |
| `0` | No **confirmed unused** (indirect warnings alone do **not** fail) |
| `1` | Confirmed unused found (or indirect if `--fail-on-indirect`) |
| `2` | Invalid arguments or missing asset paths |

```yaml
- name: Check unused assets
  run: dart run flutter_smart_unused_assets_check --assets assets
```

## What the report means

| Status | Meaning | CI |
| --- | --- | --- |
| **USED** | Resolved path loaded via `Image.asset`, `SvgPicture.asset`, `Lottie.asset`, `rootBundle`, `ExactAssetImage`, FlutterGen, or `--usage-api` | OK |
| **INDIRECT** | Const / map / dynamic template / bare string — possibly used, not confirmed | Warning |
| **UNUSED** | No resolved reference in scanned Dart | Fails (`1`) |

```text
=== USED (confirmed asset API load) (1) ===
assets/images/kids/card_quran.png
  lib/home.dart:12  [used]  return AppMediaImage(path: AppImages.cardQuran);

=== INDIRECT (const / map / wrapper / dynamic — warning only) (2) ===
assets/images/letters/a.png
  (dynamic template):0  [indirect]  Matches dynamic path under assets/images/letters/…

=== UNUSED (confirmed — no resolved reference) (1) ===
assets/images/orphan.png
```

## What the scanner resolves

| Case | Support |
| --- | --- |
| Const concat (`'$_kidsHome/card_quran.png'`) | Yes — resolves to full path |
| Custom wrappers (`AppMediaImage(path: …)`) | Yes — via `--usage-api` / `usageApis` |
| Path remapping / packs | Yes — `--path-alias` / `pathAliases` |
| `final p = AppImages.x; Image.asset(p)` | Yes — short variable follow |
| Dynamic `'assets/…/$letter.png'` | Folder matches → **INDIRECT**, not unused |
| FlutterGen `AssetGenImage` / maps | Treated as usage APIs / string hits |
| Bare `Image.asset('literal')` only | Insufficient alone — use aliases + usage APIs |

Built-in APIs include: `Image.asset`, `AssetImage`, `ExactAssetImage`, `SvgPicture.asset`, `Lottie.asset`, `RiveAnimation.asset`, `rootBundle.load` / `loadString`, `DecorationImage`, `AudioPlayer.setAsset`, `AssetGenImage`, `SvgGenImage`, and more.

## Optional — programmatic API

```dart
import 'package:flutter_smart_unused_assets_check/static.dart';

final result = SmartAssetAnalyzer(
  config: const SmartAssetAnalyzerConfig(
    usageApis: ['AppMediaImage'],
    pathAliases: {'assets/images/': 'assets/bundled_media/'},
    ignorePaths: ['assets/bundled_media/images/'],
  ),
).scanProject(
  projectRoot: '.',
  assetPaths: ['assets'],
);

for (final report in result.unused) {
  print(report.assetPath); // confirmed unused only
}
```

## Honesty note

Static scanning cannot prove every dynamic load. **USED = confirmed known/configured API.** Many production apps need `--usage-api` and `--path-alias`. Prefer deleting only **UNUSED**; treat **INDIRECT** as a human review list.

## Author

Talha Riaz  
[https://www.linkedin.com/in/talha-riaz-7a21a8219/](https://www.linkedin.com/in/talha-riaz-7a21a8219/)

## License

MIT
