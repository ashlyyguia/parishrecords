/**
 * Filter user records down to parishioner accounts whose display name or
 * email contains `q` (case-insensitive). Returns only the fields the finance
 * donation form needs.
 */
function matchParishioners(users, q, limit = 10) {
  const needle = (q || '').toString().trim().toLowerCase();
  if (!needle) return [];

  return users
    .filter((u) => (u.role || '').toString().toLowerCase() === 'parishioner')
    .filter((u) => u.disabled !== true)
    .filter((u) => {
      const name = (u.displayName || '').toString().toLowerCase();
      const email = (u.email || '').toString().toLowerCase();
      return name.includes(needle) || email.includes(needle);
    })
    .map((u) => ({
      id: u.id,
      displayName: (u.displayName || '').toString(),
      email: (u.email || '').toString(),
    }))
    .sort((a, b) => a.displayName.localeCompare(b.displayName))
    .slice(0, limit);
}

module.exports = { matchParishioners };
