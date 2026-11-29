## 0.5.0

* Treat `flutter_launcher_icons` / `flutter_native_splash` paths in pubspec
  (and dedicated yaml) as **USED** — not Dart-only.
* Detect private path-forwarding widgets (`_ArtCardImage` → `Image.asset`).
* Heuristic wrappers accept `_NameImage(` (leading underscore).
* Docs/CLI: UNUSED is a **review list**, not a mass-delete list.

## 0.4.2

* Add `bin/flutter_smart_unused_assets_check.dart` so
  `dart run flutter_smart_unused_assets_check` finds the entry script
  (pubspec map alone was not enough).

## 0.4.1

* Register package-named executable in pubspec (insufficient alone — see 0.4.2).

## 0.4.0

* **Regression fix:** dynamic templates no longer shield whole pack roots.
  Only **narrow** dir + pattern matches become `likelyUsed` (direct children,
  optional extension / name prefix). `assets/images/$x`-style roots are rejected.
* Confidence tiers: **USED / LIKELY_USED / UNRESOLVED / UNUSED**.
* Template-only hits never hide true unused; CLI prints
  `unresolved_with_evidence` and `template_only` metrics.
* Catalog path fields alone are **UNRESOLVED**; multi-hop into a loader is **USED**.
* Built-in / heuristic wrappers (`AppMediaImage`, `*Image(`, `*Svg(`, …) so
  basic apps need less YAML — still generic, not one-app-specific.
* Docs: `unused=0` ≠ clean; precision/recall caveats.
* `--min-template-depth` (default 3) and `--fail-on-unresolved`.

## 0.3.0

* Multi-hop resolution, nested interpolations, audio APIs, stem aliases,
  `unused_assets.yaml` (over-broad templates — superseded by 0.4.0).

## 0.2.0

* Const concat, usage APIs, path aliases, variable follow, CI on unused only.

## 0.1.3

* CLI demo screenshots.

## 0.1.2

* CLI-first README.

## 0.1.1

* Example app.

## 0.1.0

* Initial release.
