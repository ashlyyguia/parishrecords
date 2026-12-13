// Telegram bots can send documents up to 50 MB.
const TELEGRAM_MAX_BYTES = 50 * 1024 * 1024;
const TELEGRAM_TIMEOUT_MS = 120000;

function telegramConfigured(env = process.env) {
  return !!(env.TELEGRAM_BOT_TOKEN && env.TELEGRAM_CHAT_ID);
}

/** Replaces every occurrence of the bot token with *** */
function redact(message, token) {
  const text = String(message == null ? '' : message);
  return token ? text.split(token).join('***') : text;
}

async function sendDocument({ token, chatId, filename, buffer, caption, fetchImpl = (...a) => fetch(...a) }) {
  if (buffer.length > TELEGRAM_MAX_BYTES) {
    throw new Error("Backup is larger than Telegram's 50 MB limit");
  }
  const form = new FormData();
  form.append('chat_id', String(chatId));
  if (caption) form.append('caption', caption);
  form.append('document', new Blob([buffer], { type: 'application/gzip' }), filename);

  let res;
  let body;
  try {
    res = await fetchImpl(`https://api.telegram.org/bot${token}/sendDocument`, {
      method: 'POST', body: form, signal: AbortSignal.timeout(TELEGRAM_TIMEOUT_MS),
    });
    body = await res.json().catch(() => null);
  } catch (err) {
    throw new Error(redact(`Telegram request failed: ${err && err.message ? err.message : err}`, token));
  }
  if (!res.ok || !body || body.ok !== true) {
    const description = body && body.description ? body.description : `HTTP ${res.status}`;
    throw new Error(redact(`Telegram rejected the backup: ${description}`, token));
  }
  return body.result;
}

module.exports = { sendDocument, telegramConfigured, redact, TELEGRAM_MAX_BYTES, TELEGRAM_TIMEOUT_MS };
