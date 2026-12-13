const { isDue, normalizeBackupTime, DEFAULT_BACKUP_TIME } = require('./schedule');

// 2026-12-13 02:00 in Manila
const at0200 = new Date('2026-12-12T18:00:00Z');

test('normalizeBackupTime keeps valid HH:mm and defaults the rest', () => {
  expect(normalizeBackupTime('07:30')).toBe('07:30');
  expect(normalizeBackupTime('23:59')).toBe('23:59');
  expect(DEFAULT_BACKUP_TIME).toBe('02:00');
  for (const bad of ['24:00', '7:30', '', null, undefined, 730]) {
    expect(normalizeBackupTime(bad)).toBe('02:00');
  }
});

test('due once the Manila time reaches the set time', () => {
  expect(isDue({ now: at0200, autoBackup: true, backupTime: '02:00', claimedDate: null })).toBe(true);
  expect(isDue({ now: at0200, autoBackup: true, backupTime: '02:01', claimedDate: null })).toBe(false);
});

test('catches up later the same day', () => {
  const evening = new Date('2026-12-13T12:00:00Z'); // 20:00 Manila
  expect(isDue({ now: evening, autoBackup: true, backupTime: '02:00', claimedDate: '2026-12-12' })).toBe(true);
});

test('not due when already claimed today or when off', () => {
  expect(isDue({ now: at0200, autoBackup: true, backupTime: '02:00', claimedDate: '2026-12-13' })).toBe(false);
  expect(isDue({ now: at0200, autoBackup: false, backupTime: '02:00', claimedDate: null })).toBe(false);
});

test('uses the Manila day, not the UTC day', () => {
  // 2026-12-13T17:00Z is 01:00 on Dec 14 in Manila: yesterday's claim doesn't block, but 01:00 < 02:00.
  const late = new Date('2026-12-13T17:00:00Z');
  expect(isDue({ now: late, autoBackup: true, backupTime: '00:30', claimedDate: '2026-12-13' })).toBe(true);
  expect(isDue({ now: late, autoBackup: true, backupTime: '02:00', claimedDate: '2026-12-13' })).toBe(false);
});
