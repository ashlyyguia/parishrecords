/** Writes a backup entry to audit_logs. Never throws: auditing must not break a backup. */
async function writeBackupAudit(db, { user = null, action, details, values = {}, req = null }) {
  const now = new Date();
  try {
    await db.collection('audit_logs').add({
      user_id: user && user.uid ? String(user.uid) : 'system',
      user_email: (user && user.email) || 'system',
      user_name: (user && (user.name || user.email)) || 'Automatic backup',
      user_role: (user && user.role) || 'system',
      action,
      resource_type: 'backup',
      details,
      new_values: JSON.stringify(values),
      timestamp: now.toISOString(),
      created_at: now,
      ip_address: req ? req.ip || null : null,
      user_agent: req && typeof req.get === 'function' ? req.get('user-agent') || null : null,
    });
  } catch (err) {
    console.error('[backup] audit log write failed:', err && err.message ? err.message : err);
  }
}

module.exports = { writeBackupAudit };
