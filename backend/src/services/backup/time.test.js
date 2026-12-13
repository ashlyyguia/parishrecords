const { manilaParts, backupFilename } = require('./time');

test('manilaParts shifts UTC to UTC+8, crossing midnight', () => {
  expect(manilaParts(new Date('2026-12-12T18:05:00Z'))).toEqual({ date: '2026-12-13', time: '02:05' });
  expect(manilaParts(new Date('2026-12-13T15:59:00Z'))).toEqual({ date: '2026-12-13', time: '23:59' });
});

test('backupFilename uses Manila date and time', () => {
  expect(backupFilename(new Date('2026-12-12T18:05:00Z'))).toBe('parish-backup-2026-12-13-0205.json.gz');
});
