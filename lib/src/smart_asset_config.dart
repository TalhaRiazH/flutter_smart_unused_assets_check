/// Configuration for [SmartAssetAnalyzer].
class SmartAssetAnalyzerConfig {
  /// Creates analyzer options.
  const SmartAssetAnalyzerConfig({
    this.usageApis = const [],
    this.pathAliases = const {},
    this.ignorePaths = const [],
    this.failOnIndirect = false,
  });

  /// Extra constructors / APIs that load assets (in addition to built-ins).
  ///
  /// Examples: `AppMediaImage`, `CachedNetworkImage`, `AudioPlayer.setAsset`.
  /// Matched as `Name(` or `Name.setAsset(` / `Name.asset(` when dotted.
  final List<String> usageApis;

  /// Map logical path prefixes to on-disk prefixes.
  ///
  /// Example: `{ 'assets/images/': 'assets/bundled_media/' }` means a Dart
  /// string `assets/images/games/x.png` matches disk file
  /// `assets/bundled_media/games/x.png`.
  final Map<String, String> pathAliases;

  /// Asset path prefixes to skip during inventory (project-relative).
  final List<String> ignorePaths;

  /// When `true`, CLI exits `1` for indirect usage too.
  ///
  /// Default `false`: only **confirmed unused** fails CI.
  final bool failOnIndirect;
}
