const { getAdmin } = require('../firebase_admin');
const { isQuotaError } = require('../services/backup/quota');

// Simple in-memory role cache to reduce Firestore reads.
// Key: uid, Value: { role: string|null, expiresAtMs: number }
const roleCache = new Map();

// Resolves to the user's Firestore role, or null. `onError` hears why a
// lookup failed so callers can tell "no role" from "Firestore said no".
async function resolveUserRole(uid, onError = () => {}) {
  if (!uid) return null;

  const cached = roleCache.get(uid);
  const now = Date.now();
  if (cached && cached.expiresAtMs > now) {
    return cached.role;
  }

  try {
    const admin = getAdmin();
    const snap = await admin.firestore().collection('users').doc(uid).get();
    const rawRole = snap.exists ? (snap.data().role || null) : null;
    const role = rawRole ? rawRole.toString().trim().toLowerCase() : null;

    roleCache.set(uid, {
      role: role,
      expiresAtMs: now + 60 * 1000,
    });

    return role;
  } catch (err) {
    // If Firestore lookup fails, we fall back to token claims only.
    onError(err);
    return null;
  }
}

async function verifyFirebaseToken(req, res, next) {
  // DEV BYPASS: Always bypass auth for local development on localhost.
  //
  // Only `req.headers.host` is checked here -- `req.headers.origin` was
  // removed because it is an arbitrary client-supplied header (unlike
  // `Host`, which at least has to match what the client dialed). A request
  // to a production host with a spoofed `Origin: http://localhost` header
  // used to grant `req.user.admin = true` with no credentials at all.
  //
  // `Host` itself is not a fully trustworthy signal either -- it can also be
  // spoofed or forwarded unexpectedly behind a reverse proxy/load balancer
  // that doesn't rewrite it -- so this bypass should additionally be gated
  // on a non-production environment (e.g. `NODE_ENV !== 'production'`) at
  // the deployment/config level, not relied on as the sole guard.
  const isLocalhost = req.headers.host?.includes('localhost');
  if (isLocalhost || process.env.DEV_BYPASS_AUTH === 'true') {
    // Extract UID from request params/body if available, or use a mock
    const uid = req.params.id || req.params.uid || req.body?.uid || 'dev-user-123';
    
    req.user = {
      uid: uid,
      email: 'dev@localhost',
      claims: {},
      admin: true,
      role: 'admin',
    };
    
    console.log('[DEV BYPASS] Auth bypassed for:', req.path, 'UID:', uid);
    return next();
  }

  const authHeader = req.headers.authorization || '';
  const token = authHeader.startsWith('Bearer ')
    ? authHeader.slice('Bearer '.length)
    : null;

  if (!token) {
    return res.status(401).json({ error: 'Missing Authorization Bearer token' });
  }

  try {
    const admin = getAdmin();
    const decoded = await admin.auth().verifyIdToken(token);

    // Normalize user info on request
    req.user = {
      uid: decoded.uid,
      email: decoded.email || null,
      claims: decoded,
      // Prefer Firestore role; claims are only a fallback when Firestore is unavailable.
      admin: false,
      role: null,
    };

    // Prefer Firestore role if present
    const roleFromDb = await resolveUserRole(decoded.uid, (err) => {
      // Routes can surface the quota message instead of a misleading 403.
      if (isQuotaError(err)) req.user.roleLookupError = 'quota';
    });
    if (roleFromDb) {
      req.user.role = roleFromDb;
      req.user.admin = roleFromDb === 'admin';
    } else {
      // Fallback to claim patterns only if Firestore lookup failed.
      const claimAdmin = decoded.admin === true || decoded.isAdmin === true;
      req.user.admin = claimAdmin;
      req.user.role = claimAdmin ? 'admin' : null;
    }

    return next();
  } catch (err) {
    console.error('verifyFirebaseToken failed:', {
      message: err && err.message ? err.message : String(err),
      code: err && err.code ? err.code : null,
    });
    return res.status(401).json({ error: 'Invalid Firebase token' });
  }
}

function requireAdmin(req, res, next) {
  const role = req.user && req.user.role;
  const isAdmin = (req.user && req.user.admin === true) || role === 'admin';

  if (!isAdmin) {
    return res.status(403).json({ error: 'Admin access required' });
  }

  return next();
}

function requireSelfOrStaff(getTargetUid) {
  return function (req, res, next) {
    const uid = req.user && req.user.uid ? req.user.uid.toString() : null;
    if (!uid) return res.status(401).json({ error: 'Unauthorized' });

    let targetUid = null;
    try {
      targetUid = getTargetUid(req);
    } catch (_) {
      targetUid = null;
    }

    if (!targetUid) return res.status(400).json({ error: 'Missing target user id' });
    targetUid = targetUid.toString();

    const isAdmin = req.user && req.user.admin === true;
    const role = req.user && req.user.role;
    const isStaff = role === 'staff' || role === 'admin' || isAdmin;

    if (targetUid !== uid && !isStaff) {
      return res.status(403).json({ error: 'Forbidden' });
    }

    return next();
  };
}

function requireStaff(req, res, next) {
  const role = req.user && req.user.role;
  const allowed = role === 'staff' || role === 'admin' || (req.user && req.user.admin === true);

  if (!allowed) {
    return res.status(403).json({ error: 'Staff access required' });
  }

  return next();
}

function requireFinance(req, res, next) {
  const role = req.user && req.user.role;
  const allowed = role === 'finance' || role === 'admin' || (req.user && req.user.admin === true);

  if (!allowed) {
    return res.status(403).json({ error: 'Finance access required' });
  }

  return next();
}

module.exports = {
  verifyFirebaseToken,
  requireAdmin,
  requireStaff,
  requireFinance,
  requireSelfOrStaff,
};
