/// Compile-time build and release channel configuration for Komara.
///
/// Values are injected via `--dart-define` during CI/local builds:
/// - `KOMARA_ALLOW_EXTENSIONS`: `true` for the GitHub flavor, `false` for Play Store Clean.
/// - `KOMARA_CHANNEL`: `alpha` (default), `beta`, or `stable`.
/// - `KOMARA_VERSION`: Semantic version string (e.g. `1.0.0`, `1.0.0-beta.1`).
const String kAppName = 'Komara';

const bool kAllowExtensionRuntime = bool.fromEnvironment(
  'KOMARA_ALLOW_EXTENSIONS',
  defaultValue: true,
);

const String kRawReleaseChannel = String.fromEnvironment(
  'KOMARA_CHANNEL',
  defaultValue: 'alpha',
);

const String kAppVersion = String.fromEnvironment(
  'KOMARA_VERSION',
  defaultValue: '0.1.0',
);

enum KomaraReleaseChannel {
  alpha,
  beta,
  stable;

  static KomaraReleaseChannel parse(String raw) {
    return switch (raw.trim().toLowerCase()) {
      'stable' => KomaraReleaseChannel.stable,
      'beta' => KomaraReleaseChannel.beta,
      _ => KomaraReleaseChannel.alpha,
    };
  }

  String get displayName => switch (this) {
        KomaraReleaseChannel.alpha => 'Alpha',
        KomaraReleaseChannel.beta => 'Beta',
        KomaraReleaseChannel.stable => 'Stable',
      };
}

final KomaraReleaseChannel kReleaseChannel =
    KomaraReleaseChannel.parse(kRawReleaseChannel);

String get kFlavorLabel =>
    kAllowExtensionRuntime ? 'GitHub Flavor' : 'Play Store Clean';
