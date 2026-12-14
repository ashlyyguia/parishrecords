const express = require('express');
const { getAdmin } = require('../firebase_admin');
const { matchParishioners } = require('../services/parishioner_search');
const { QUOTA_MESSAGE, isQuotaError } = require('../services/backup/quota');

// Each search used to read every parishioner doc, and the form searches as
// the user types, which burned through the Spark plan's daily read quota.
// The list is now read once and reused for a few minutes.
const DEFAULT_CACHE_TTL_MS = 5 * 60 * 1000;

function isFinanceOrAdmin(user) {
  if (!user) return false;
  return user.role === 'finance' || user.role === 'admin' || user.admin === true;
}

/**
 * GET /?q=<text> — finance/admin search of parishioner accounts, used to
 * link a recorded donation to the parishioner who gave it.
 */
function createParishionerSearchRouter({
  getDb = () => getAdmin().firestore(),
  cacheTtlMs = DEFAULT_CACHE_TTL_MS,
  now = () => Date.now(),
} = {}) {
  const router = express.Router();

  // { users, expiresAtMs } once loaded; `pending` shares one in-flight read
  // between concurrent searches.
  let cache = null;
  let pending = null;

  async function loadParishioners() {
    if (cache && cache.expiresAtMs > now()) return cache.users;
    if (!pending) {
      pending = (async () => {
        const snap = await getDb()
          .collection('users')
          .where('role', '==', 'parishioner')
          .get();
        const users = snap.docs.map((d) => ({ id: d.id, ...d.data() }));
        cache = { users, expiresAtMs: now() + cacheTtlMs };
        return users;
      })().finally(() => {
        pending = null;
      });
    }
    return pending;
  }

  router.get('/', async (req, res) => {
    if (!isFinanceOrAdmin(req.user)) {
      // The role lookup itself is a Firestore read; when the quota is spent
      // it fails and the user looks role-less. Say so instead of "forbidden".
      if (req.user && req.user.roleLookupError === 'quota') {
        return res.status(503).json({ error: QUOTA_MESSAGE });
      }
      return res.status(403).json({ error: 'Finance access required' });
    }
    const q = (req.query.q || '').toString().trim();
    if (q.length < 2) {
      return res.status(400).json({ error: 'Type at least 2 characters' });
    }
    try {
      const users = await loadParishioners();
      return res.json(matchParishioners(users, q));
    } catch (error) {
      console.error('Parishioner search failed:', error);
      if (isQuotaError(error)) {
        return res.status(503).json({ error: QUOTA_MESSAGE });
      }
      return res.status(500).json({ error: 'Failed to search parishioners' });
    }
  });

  return router;
}

module.exports = { createParishionerSearchRouter };
