/// App-wide reaction to an expired session: any request that gets HTTP 401
/// calls [onSessionExpired], which the signed-in shell sets to "clear the
/// session and go to login".
library;

void Function()? onSessionExpired;

/// Reports [statusCode]; a 401 ends the session.
void reportStatus(int statusCode) {
  if (statusCode == 401) onSessionExpired?.call();
}
