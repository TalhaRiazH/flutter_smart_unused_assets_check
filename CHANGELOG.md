## 0.3.0

* Multi-hop resolution: `AppImages.x` → model `imagePath` → `AppMediaImage(path: game.imagePath)`.
* Resolve inline const interpolations in list/catalog literals (`'$_animalsDir/cat.png'`).
* Brace-depth const table for nested/private class statics.
* Built-ins: `AudioSource.asset`, `setAudioSource`, `MediaAssets.audioSource`.
* Stronger alias ↔ inventory matching + `.png`/`.webp` stem aliases.
* Dynamic templates with partial const dirs (`'$_sfx/$key'`).
* Config file `unused_assets.yaml` + `--config` / `--types`.
* UNUSED rows print a short **why** note; duplicate-tree ignore hints.
* README documents multi-hop + remaining static-analysis limits.

## 0.2.0

* Resolve const string concatenation (`'$_a/$_b/c.png'` → full path).
* Follow short-lived variables (`final p = AppImages.x; Image.asset(p)`).
* Config: `usageApis`, `pathAliases`, `ignorePaths`, `failOnIndirect`.
* CLI: `--usage-api`, `--path-alias`, `--ignore-path`, `--fail-on-indirect`.
* Dynamic path templates mark matching folder files as **indirect**, not unused.
* Report sections: USED / INDIRECT / UNUSED; exit `1` only on confirmed unused by default.

## 0.1.3

* Add CLI demo screenshots to the README.

## 0.1.2

* Clarify CLI-first usage and document all scanner commands in the README.

## 0.1.1

* Add an example app demonstrating used, reference-only, and unused assets.

## 0.1.0

* Initial release: inventory asset folders and classify each file as used in widget APIs, reference-only, or unused.
* CLI `unused_assets_check` with `--project` / `--assets` and CI-friendly exit codes.
