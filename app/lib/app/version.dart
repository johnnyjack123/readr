/// The release this build belongs to (`1.0.<run>`), set by CI with
/// `--dart-define=READR_VERSION=…`; empty in local builds.
const appVersion = String.fromEnvironment('READR_VERSION');
