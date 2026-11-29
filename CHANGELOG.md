## 0.2.0

* Resolve const string concatenation (`'$_a/$_b/c.png'` → full path).
* Follow short-lived variables (`final p = AppImages.x; Image.asset(p)`).
* Config: `usageApis`, `pathAliases`, `ignorePaths`, `failOnIndirect`.
* CLI: `--usage-api`, `--path-alias`, `--ignore-path`, `--fail-on-indirect`.
* Dynamic path templates mark matching folder files as **indirect**, not unused.
* Report sections: USED / INDIRECT / UNUSED; exit `1` only on confirmed unused by default.
* Built-in wrappers: ExactAssetImage, Lottie, Rive, rootBundle, FlutterGen, AudioPlayer.setAsset, and more.

## 0.1.3

* Add CLI demo screenshots to the README.

## 0.1.2

* Clarify CLI-first usage and document all scanner commands in the README.

## 0.1.1

* Add an example app demonstrating used, reference-only, and unused assets.

## 0.1.0

* Initial release: inventory asset folders and classify each file as used in widget APIs, reference-only, or unused.
* CLI `unused_assets_check` with `--project` / `--assets` and CI-friendly exit codes.
* Unit tests covering Image.asset, SvgPicture.asset, AssetImage, and bare path constants.
