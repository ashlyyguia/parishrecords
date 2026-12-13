const { matchParishioners } = require('./parishioner_search');

const users = [
  { id: 'u1', displayName: 'Maria Santos', email: 'maria@example.com', role: 'parishioner' },
  { id: 'u2', displayName: 'Mario Reyes', email: 'mreyes@example.com', role: 'parishioner' },
  { id: 'u3', displayName: 'Finance Clerk', email: 'maria.fin@example.com', role: 'finance' },
  { id: 'u4', displayName: 'Maria Disabled', email: 'md@example.com', role: 'parishioner', disabled: true },
  { id: 'u5', displayName: '', email: 'SANTOS.j@Example.com', role: 'parishioner' },
];

describe('matchParishioners', () => {
  test('matches display name case-insensitively, parishioners only', () => {
    expect(matchParishioners(users, 'MARI').map((u) => u.id)).toEqual(['u1', 'u2']);
  });

  test('matches email case-insensitively', () => {
    // u5 has an empty display name, so it sorts first.
    expect(matchParishioners(users, 'santos').map((u) => u.id)).toEqual(['u5', 'u1']);
  });

  test('excludes disabled accounts and other roles', () => {
    const ids = matchParishioners(users, 'maria').map((u) => u.id);
    expect(ids).not.toContain('u3');
    expect(ids).not.toContain('u4');
  });

  test('returns only id, displayName, email', () => {
    expect(matchParishioners(users, 'mario')).toEqual([
      { id: 'u2', displayName: 'Mario Reyes', email: 'mreyes@example.com' },
    ]);
  });

  test('caps results at the limit', () => {
    const many = Array.from({ length: 15 }, (_, i) => ({
      id: `p${i}`, displayName: `Ana ${i}`, email: `ana${i}@x.com`, role: 'parishioner',
    }));
    expect(matchParishioners(many, 'ana')).toHaveLength(10);
  });

  test('sorts by display name', () => {
    const list = [
      { id: 'b', displayName: 'Zed Ana', email: 'z@x.com', role: 'parishioner' },
      { id: 'a', displayName: 'Ana Zed', email: 'a@x.com', role: 'parishioner' },
    ];
    expect(matchParishioners(list, 'ana').map((u) => u.id)).toEqual(['a', 'b']);
  });
});
