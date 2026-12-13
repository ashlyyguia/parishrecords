const express = require('express');
const { getAdmin } = require('../firebase_admin');
const { matchParishioners } = require('../services/parishioner_search');

function isFinanceOrAdmin(user) {
  if (!user) return false;
  return user.role === 'finance' || user.role === 'admin' || user.admin === true;
}

/**
 * GET /?q=<text> — finance/admin search of parishioner accounts, used to
 * link a recorded donation to the parishioner who gave it.
 */
function createParishionerSearchRouter({ getDb = () => getAdmin().firestore() } = {}) {
  const router = express.Router();

  router.get('/', async (req, res) => {
    if (!isFinanceOrAdmin(req.user)) {
      return res.status(403).json({ error: 'Finance access required' });
    }
    const q = (req.query.q || '').toString().trim();
    if (q.length < 2) {
      return res.status(400).json({ error: 'Type at least 2 characters' });
    }
    try {
      const snap = await getDb()
        .collection('users')
        .where('role', '==', 'parishioner')
        .get();
      const users = snap.docs.map((d) => ({ id: d.id, ...d.data() }));
      return res.json(matchParishioners(users, q));
    } catch (error) {
      console.error('Parishioner search failed:', error);
      return res.status(500).json({ error: 'Failed to search parishioners' });
    }
  });

  return router;
}

module.exports = { createParishionerSearchRouter };
