# flutter_smart_unused_assets_check

CLI for **any** Flutter app that finds unused assets with honest confidence tiers — not a fake green scan.

## Confidence tiers

| Tier | Meaning | CI |
| --- | --- | --- |
| **USED** | Confirmed loader / multi-hop (`AppImages → model.field → *Image(path:)`) | OK |
| **LIKELY_USED** | Matches a **narrow** dynamic template only (e.g. `…/animals/*.png`) | Warning |
| **UNRESOLVED** | Path/const/field evidence, no confirmed loader | Review |
| **UNUSED** | No resolved evidence — **review list**, not a mass-delete list | Fails (`1`) |

**`unused=0` does not mean the app is clean.**  
**Do not mass-delete UNUSED** without checking launcher/splash tool configs, custom loaders, and duplicate trees.

## What stays unused (on purpose)

Broad templates like `'$_root/$key'` where `_root` is `assets/images` or `assets/bundled_media` are **rejected**. They must not shield `my_stars/`, `logo_animated.gif`, or other unrelated trees.

A template only covers **direct children** of its resolved directory, with optional extension / name prefix:

- `'$_animalsDir/$name.png'` → only `…/animals/*.png`
- not everything under `assets/bundled_media/`

## Install

```bash
flutter pub add flutter_smart_unused_assets_check --dev
dart run flutter_smart_unused_assets_check --assets assets
```

### Optional `unused_assets.yaml`

```yaml
# Only what your app needs — works for any project layout
usage_apis:
  - MyCustomAssetWidget   # extras beyond built-in *Image / *Svg heuristics
path_aliases:
  assets/images/: assets/bundled_media/
ignore_paths:
  - assets/bundled_media/images/
types: images,svg,audio
min_template_dir_depth: 3   # default; blocks shallow pack roots
```

Built-ins already include common wrappers (`AppMediaImage`, `AppMediaSvg`, `AudioSource.asset`, …) plus a heuristic for names ending in `Image` / `Svg` / `Media` / etc.

## CLI summary line

```text
Summary: used=378  likelyUsed=12  unresolved=40  unused=15
  unresolved_with_evidence=40  template_only=12
Note: unused=0 does NOT mean the app is clean — review unresolved and likelyUsed.
```

| Flag | Purpose |
| --- | --- |
| `--config` | Config path (default `unused_assets.yaml`) |
| `--path-alias L=P` | Logical → disk prefix |
| `--usage-api NAME` | Extra loader |
| `--min-template-depth N` | Default `3` |
| `--fail-on-unresolved` | Also exit `1` on unresolved |
| `--types images,svg,audio` | Limit extensions |

## Also detected (not only Dart Image.asset)

- `flutter_launcher_icons` / `flutter_native_splash` paths in `pubspec.yaml` or dedicated yaml
- Private path-forwarding widgets (`_ArtCardImage(path: …)` → `Image.asset(path)`)
- Multi-hop catalog fields → loaders; narrow dynamic templates → LIKELY_USED

`flutter: assets:` inventory entries alone do **not** count as usage.

## Precision / recall (honest)

Static analysis cannot prove every runtime path. Trust buckets for **triage**:

1. UNUSED ≈ candidates to investigate (not auto-delete)
2. Spot-check launcher icons, splash, and custom widget hops
3. Prefer that over a false clean bill (0.3.0 regression)

LIKELY_USED and UNRESOLVED always need human review.

## Author

Talha Riaz  
[https://www.linkedin.com/in/talha-riaz-7a21a8219/](https://www.linkedin.com/in/talha-riaz-7a21a8219/)

## License

MIT
