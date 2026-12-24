import '../../app/sync.dart';
import '../../data/sync/api.dart';
import '../../l10n/l10n.dart';

/// User-facing text for API errors that can happen anywhere. Screens map
/// their own codes first and fall back to this.
String apiErrorText(AppLocalizations l, ApiException e) => switch (e.code) {
  'offline' || 'timeout' => l.errorServerUnreachable,
  'rate_limited' => l.errorRateLimited,
  'forbidden' => l.accountErrorForbidden,
  'signed_out' => l.errorSignedOut,
  'not_readr' => l.errorNotReadr,
  _ when e.status >= 500 => l.errorServer(e.status),
  _ => e.message,
};

/// Text for errors of account management calls (password, users).
String accountErrorText(AppLocalizations l, ApiException e) => switch (e.code) {
  'invalid_credentials' => l.accountErrorWrongPassword,
  'invalid_request' => l.accountErrorInvalid,
  'username_taken' => l.errorUsernameTaken,
  'last_admin' => l.accountErrorLastAdmin,
  'cannot_delete_self' => l.accountErrorDeleteSelf,
  'not_found' => l.accountErrorUserGone,
  _ => apiErrorText(l, e),
};

/// Text for errors of saving a web page as an article.
String articleErrorText(AppLocalizations l, ApiException e) => switch (e.code) {
  'blocked_address' => l.errorBlockedAddress,
  'invalid_url' => l.errorInvalidUrl,
  'fetch_failed' => l.errorFetchFailed,
  'extraction_failed' || 'unsupported_content' => l.errorNoArticle,
  _ => apiErrorText(l, e),
};

/// Text for errors of signing in or creating an account.
String signInErrorText(AppLocalizations l, ApiException e) => switch (e.code) {
  'invalid_credentials' => l.errorInvalidCredentials,
  'registration_closed' => l.errorRegistrationClosed,
  'username_taken' => l.errorUsernameTaken,
  'offline' || 'timeout' => l.errorServerUnreachableCheckAddress,
  _ => apiErrorText(l, e),
};

String signOutReasonText(AppLocalizations l, SignOutReason r) => switch (r) {
  SignOutReason.sessionExpired => l.syncSessionExpired,
  SignOutReason.sessionRevoked => l.syncSessionRevoked,
  SignOutReason.sessionInvalid => l.syncSessionInvalid,
};

String transferText(AppLocalizations l, SyncTransfer t) => switch (t.kind) {
  TransferKind.upload => l.syncUploading(t.index, t.total, t.title),
  TransferKind.convert => l.syncConverting(t.title),
  TransferKind.download => l.syncDownloading(t.title),
};

/// Text for the error of a failed sync run.
String syncErrorText(AppLocalizations l, Object? error) => switch (error) {
  final ApiException e => apiErrorText(l, e),
  null => l.profileSyncFailed,
  _ => '$error',
};
