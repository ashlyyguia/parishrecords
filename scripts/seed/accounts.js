// Emails of the seeded role accounts, read from scripts/seed/accounts.json.
// That file is gitignored so real addresses stay out of the (public) repo;
// copy accounts.example.json to accounts.json and fill it in.
const fs = require('fs');
const path = require('path');

const file = path.join(__dirname, 'accounts.json');
if (!fs.existsSync(file)) {
  throw new Error('Missing scripts/seed/accounts.json - copy accounts.example.json and fill in the role emails.');
}
const EMAILS = JSON.parse(fs.readFileSync(file, 'utf8'));
for (const role of ['admin', 'staff', 'finance', 'user']) {
  if (!EMAILS[role]) throw new Error(`accounts.json is missing the "${role}" email.`);
}
module.exports = EMAILS;
