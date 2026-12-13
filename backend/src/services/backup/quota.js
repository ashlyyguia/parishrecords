// Firestore answers with gRPC RESOURCE_EXHAUSTED (code 8) when the project's
// read/write quota is used up. Admins need to know to wait, not a stack trace.
const QUOTA_MESSAGE =
  "Firestore's daily read limit has been reached. It resets at midnight US Pacific time (3–4 PM Manila).";

function isQuotaError(err) {
  return Boolean(err) && (err.code === 8 || /RESOURCE_EXHAUSTED|Quota exceeded/i.test(String(err.message || '')));
}

module.exports = { QUOTA_MESSAGE, isQuotaError };
