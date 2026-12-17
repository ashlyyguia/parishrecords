const { sendDocument, telegramConfigured, redact, TELEGRAM_MAX_BYTES, TELEGRAM_TIMEOUT_MS } = require('./telegram');

const TOKEN = '123:secret-token';

function okFetch() {
  return jest.fn(async () => ({ ok: true, status: 200, json: async () => ({ ok: true, result: { message_id: 7 } }) }));
}

test('telegramConfigured needs both env vars', () => {
  expect(telegramConfigured({ TELEGRAM_BOT_TOKEN: 't', TELEGRAM_CHAT_ID: '1' })).toBe(true);
  expect(telegramConfigured({ TELEGRAM_BOT_TOKEN: 't' })).toBe(false);
  expect(telegramConfigured({})).toBe(false);
});

test('redact hides the token', () => {
  expect(redact(`bad url /bot${TOKEN}/x`, TOKEN)).toBe('bad url /bot***/x');
  expect(redact('nothing', '')).toBe('nothing');
});

test('posts the file as multipart sendDocument', async () => {
  const fetchImpl = okFetch();
  const result = await sendDocument({
    token: TOKEN, chatId: '-100', filename: 'b.json.gz', buffer: Buffer.from('abc'), caption: 'hi', fetchImpl,
  });
  expect(result).toEqual({ message_id: 7 });
  const [url, init] = fetchImpl.mock.calls[0];
  expect(url).toBe(`https://api.telegram.org/bot${TOKEN}/sendDocument`);
  expect(init.method).toBe('POST');
  expect(init.body.get('chat_id')).toBe('-100');
  expect(init.body.get('caption')).toBe('hi');
  const file = init.body.get('document');
  expect(file.name).toBe('b.json.gz');
  expect(Buffer.from(await file.arrayBuffer()).toString()).toBe('abc');
});

test('refuses a chat ID equal to the bot\'s own ID without calling Telegram', async () => {
  const fetchImpl = okFetch();
  await expect(sendDocument({ token: TOKEN, chatId: '123', filename: 'f', buffer: Buffer.from('x'), fetchImpl }))
    .rejects.toThrow("TELEGRAM_CHAT_ID is set to the bot's own ID");
  expect(fetchImpl).not.toHaveBeenCalled();
});

test('throws Telegram\'s description when it refuses', async () => {
  const fetchImpl = jest.fn(async () => ({
    ok: false, status: 400, json: async () => ({ ok: false, description: 'Bad Request: chat not found' }),
  }));
  await expect(sendDocument({ token: TOKEN, chatId: '1', filename: 'f', buffer: Buffer.from('x'), fetchImpl }))
    .rejects.toThrow('Telegram rejected the backup: Bad Request: chat not found');
});

test('network errors never leak the token', async () => {
  const fetchImpl = jest.fn(async () => { throw new Error(`connect failed for /bot${TOKEN}/sendDocument`); });
  const err = await sendDocument({ token: TOKEN, chatId: '1', filename: 'f', buffer: Buffer.from('x'), fetchImpl })
    .catch((e) => e);
  expect(err.message).toContain('Telegram request failed');
  expect(err.message).not.toContain(TOKEN);
});

test('refuses files over 50 MB without calling Telegram', async () => {
  const fetchImpl = okFetch();
  const buffer = { length: TELEGRAM_MAX_BYTES + 1 };
  await expect(sendDocument({ token: TOKEN, chatId: '1', filename: 'f', buffer, fetchImpl }))
    .rejects.toThrow("Backup is larger than Telegram's 50 MB limit");
  expect(fetchImpl).not.toHaveBeenCalled();
});

test('passes an abort signal so a hung request times out', async () => {
  expect(TELEGRAM_TIMEOUT_MS).toBe(120000);
  const fetchImpl = okFetch();
  await sendDocument({ token: TOKEN, chatId: '1', filename: 'f', buffer: Buffer.from('x'), fetchImpl });
  expect(fetchImpl.mock.calls[0][1].signal).toBeInstanceOf(AbortSignal);
});

test('a timeout still surfaces as a redacted request failure', async () => {
  const fetchImpl = jest.fn(async () => { throw new Error(`The operation was aborted due to timeout /bot${TOKEN}`); });
  const err = await sendDocument({ token: TOKEN, chatId: '1', filename: 'f', buffer: Buffer.from('x'), fetchImpl })
    .catch((e) => e);
  expect(err.message).toMatch(/^Telegram request failed: .*timeout/);
  expect(err.message).not.toContain(TOKEN);
});
