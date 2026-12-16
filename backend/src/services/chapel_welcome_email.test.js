// https is mocked so the EmailJS path can be exercised without the network.
jest.mock('https', () => {
  const calls = [];
  return {
    __calls: calls,
    request: jest.fn((_opts, cb) => {
      const handlers = {};
      const req = {
        on: () => req,
        write: (d) => calls.push(JSON.parse(d.toString())),
        end: () => {
          const res = { statusCode: 200, on: (ev, fn) => { handlers[ev] = fn; } };
          cb(res);
          if (handlers.end) handlers.end();
        },
      };
      return req;
    }),
  };
});

const ENV_KEYS = [
  'SMTP_HOST',
  'EMAILJS_SERVICE_ID',
  'EMAILJS_PUBLIC_KEY',
  'EMAILJS_PRIVATE_KEY',
  'EMAILJS_WELCOME_TEMPLATE_ID',
  'EMAILJS_CHAPEL_WELCOME_TEMPLATE_ID',
];
const savedEnv = {};

beforeEach(() => {
  for (const k of ENV_KEYS) {
    savedEnv[k] = process.env[k];
    delete process.env[k];
  }
  require('https').__calls.length = 0;
});

afterEach(() => {
  for (const k of ENV_KEYS) {
    if (savedEnv[k] === undefined) delete process.env[k];
    else process.env[k] = savedEnv[k];
  }
});

// email.js reads some env vars when it loads, so load a fresh copy per test.
function loadEmail() {
  let mod;
  jest.isolateModules(() => {
    mod = require('./email');
  });
  return mod;
}

describe('buildChapelPresidentWelcomeEmail', () => {
  test('names the role, the barangay and the sign-in email', () => {
    const { buildChapelPresidentWelcomeEmail } = loadEmail();
    const m = buildChapelPresidentWelcomeEmail({
      displayName: 'Jose Rizal',
      email: 'jose@example.com',
      barangay: 'San Isidro',
    });
    expect(m.subject).toMatch(/Welcome to .+ — your Chapel President account is ready/);
    expect(m.text).toContain('Dear Jose,');
    expect(m.text).toContain('Chapel President for Barangay San Isidro');
    expect(m.text).toContain('jose@example.com');
    expect(m.text).toContain('The parish office will give you your password.');
    expect(m.html).toContain('Barangay San Isidro');
    expect(m.html).toContain('jose@example.com');
    expect(m.htmlBody).not.toMatch(/<body|<html|<!doctype/i);
  });

  test('falls back to "Chapel President" and escapes HTML', () => {
    const { buildChapelPresidentWelcomeEmail } = loadEmail();
    const m = buildChapelPresidentWelcomeEmail({
      displayName: '  ',
      email: 'p@example.com',
      barangay: '<b>Pob</b>',
    });
    expect(m.text).toContain('Dear Chapel President,');
    expect(m.html).toContain('&lt;b&gt;Pob&lt;/b&gt;');
    expect(m.html).not.toContain('<b>Pob</b>');
  });

  test('never mentions a password value or a reset link', () => {
    const { buildChapelPresidentWelcomeEmail } = loadEmail();
    const m = buildChapelPresidentWelcomeEmail({
      displayName: 'Ana',
      email: 'ana@example.com',
      barangay: 'Poblacion',
    });
    for (const part of [m.text, m.html]) {
      expect(part).not.toMatch(/password:/i);
      expect(part).not.toMatch(/reset/i);
    }
  });
});

describe('sendChapelPresidentWelcomeEmail', () => {
  test('returns sent:false / none when no transport is configured', async () => {
    const { sendChapelPresidentWelcomeEmail } = loadEmail();
    const r = await sendChapelPresidentWelcomeEmail('a@example.com', 'Ana', 'Poblacion');
    expect(r).toEqual({ sent: false, transport: 'none' });
    expect(require('https').__calls).toHaveLength(0);
  });

  test('ignores the parishioner EmailJS template', async () => {
    process.env.EMAILJS_SERVICE_ID = 'svc';
    process.env.EMAILJS_PUBLIC_KEY = 'pub';
    process.env.EMAILJS_WELCOME_TEMPLATE_ID = 'tpl_parishioner';
    const { sendChapelPresidentWelcomeEmail } = loadEmail();
    const r = await sendChapelPresidentWelcomeEmail('a@example.com', 'Ana', 'Poblacion');
    expect(r).toEqual({ sent: false, transport: 'none' });
    expect(require('https').__calls).toHaveLength(0);
  });

  test('sends through the chapel EmailJS template with the barangay', async () => {
    process.env.EMAILJS_SERVICE_ID = 'svc';
    process.env.EMAILJS_PUBLIC_KEY = 'pub';
    process.env.EMAILJS_CHAPEL_WELCOME_TEMPLATE_ID = 'tpl_chapel';
    const { sendChapelPresidentWelcomeEmail } = loadEmail();
    const r = await sendChapelPresidentWelcomeEmail('a@example.com', 'Ana Cruz', 'Poblacion');
    expect(r).toEqual({ sent: true, transport: 'emailjs' });
    const calls = require('https').__calls;
    expect(calls).toHaveLength(1);
    expect(calls[0].template_id).toBe('tpl_chapel');
    expect(calls[0].template_params).toMatchObject({
      email: 'a@example.com',
      to_email: 'a@example.com',
      first_name: 'Ana',
      barangay: 'Poblacion',
    });
  });
});
