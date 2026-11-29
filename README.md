# flutter_smart_unused_assets_check

**CLI** that finds unused Flutter assets by resolving **real load pipelines** — not only `Image.asset('literal')`.

It follows const concatenation, model fields (`imagePath: AppImages.x` → `AppMediaImage(path: game.imagePath)`), path aliases, stem matches (`.png` ↔ `.webp`), audio APIs, and dynamic templates.

**USED** = confirmed load via a known/configured API or multi-hop field into one.  
**INDIRECT** = const / catalog / dynamic template (warning).  
**UNUSED** = no resolved reference — only this fails CI by default.

![CLI showing USED assets](https://raw.githubusercontent.com/TalhaRiazH/flutter_smart_safe_area_images/main/screenshots/unused_assets_cli_used.png)

![CLI unused summary](https://raw.githubusercontent.com/TalhaRiazH/flutter_smart_safe_area_images/main/screenshots/unused_assets_cli_unused.png)

```bash
flutter pub add flutter_smart_unused_assets_check --dev
dart run flutter_smart_unused_assets_check
```

## Recommended: `unused_assets.yaml`

```yaml
usage_apis:
  - AppMediaImage
  - AppMediaSvg
  - MediaAssets.audioSource
path_aliases:
  assets/images/: assets/bundled_media/
ignore_paths:
  - assets/bundled_media/images/
types: images,svg,audio
```

Then:

```bash
dart run flutter_smart_unused_assets_check --assets assets
```

CLI flags still work and merge on top of the file (`--usage-api`, `--path-alias`, `--ignore-path`, `--types`, `--config`).

## What 0.3 resolves

| Pattern | Result |
| --- | --- |
| `'$_kidsHome/card.png'` const concat | Full path |
| `Game(imagePath: AppImages.x)` → `AppMediaImage(path: game.imagePath)` | **USED** (multi-hop) |
| `_SpellWord(imageAsset: '$_dir/cat.png')` | Resolved + catalog field |
| `AudioSource.asset` / `MediaAssets.audioSource` | Built-in + `--usage-api` |
| Logical `assets/images/…` → disk `bundled_media/…` | `--path-alias` |
| Dart `.png` / disk `.webp` | Stem match |
| `'$_sfx/$key'` / `'…/$letter.png'` | Folder → **INDIRECT** |

## CLI

| Flag | Purpose |
| --- | --- |
| `--config PATH` | Config file (default `unused_assets.yaml`) |
| `--assets PATH` | Asset root (repeatable) |
| `--usage-api NAME` | Custom loader (repeatable) |
| `--path-alias L=P` | Logical → disk prefix |
| `--ignore-path PREFIX` | Skip inventory |
| `--types images,svg,audio` | Limit extensions |
| `--fail-on-indirect` | Also fail CI on indirect |
| `--no-assume-folder-templates` | Don’t mark dynamic folders indirect |

### Exit codes

| Code | Meaning |
| --- | --- |
| `0` | No confirmed unused |
| `1` | Confirmed unused (or indirect with `--fail-on-indirect`) |
| `2` | Bad args / missing folders |

## Honesty / limits

Static analysis cannot prove every runtime path. Prefer deleting only **UNUSED**. Review **INDIRECT** by hand.

Still hard without config: highly dynamic builders, generated paths outside `lib/`, and loaders not listed in `usage_apis`.

If the tool suggests a duplicate-tree ignore (e.g. `bundled_media/images/` vs `bundled_media/`), add it to `ignore_paths`.

## Programmatic API

```dart
import 'package:flutter_smart_unused_assets_check/static.dart';

final result = SmartAssetAnalyzer(
  config: SmartAssetAnalyzerConfig.loadFromFile('unused_assets.yaml') ??
      const SmartAssetAnalyzerConfig(
        usageApis: ['AppMediaImage'],
        pathAliases: {'assets/images/': 'assets/bundled_media/'},
      ),
).scanProject(projectRoot: '.', assetPaths: ['assets']);

for (final u in result.unused) {
  print('${u.assetPath} — ${u.note}');
}
```

## Author

Talha Riaz  
[https://www.linkedin.com/in/talha-riaz-7a21a8219/](https://www.linkedin.com/in/talha-riaz-7a21a8219/)

## License

MIT
