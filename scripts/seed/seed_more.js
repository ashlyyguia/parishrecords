// Larger batch of fictional sample data, spread across Jan–Oct 2026.
//   node seed_more.js   (re-runnable: same IDs every run, so documents are overwritten, not duplicated)
// Removal: `node seed.js --clean` deletes these too (same seed_batch tag).
const f = require('./fs.js');
const BATCH = 'sample-2026-10';
const PROJECT_DOCS = 'projects/holyparish/databases/(default)/documents';

// ---------- deterministic random ----------
let _s = 20261008;
const rnd = () => { _s = (_s * 1664525 + 1013904223) % 4294967296; return _s / 4294967296; };
const pick = (a) => a[Math.floor(rnd() * a.length)];
const int = (a, b) => a + Math.floor(rnd() * (b - a + 1));
const pad = (n, w = 2) => String(n).padStart(w, '0');
const dateIn = (y1, y2) => new Date(`${int(y1, y2)}-${pad(int(1, 12))}-${pad(int(1, 28))}T09:00:00+08:00`);
const d26 = (m1 = 1, m2 = 10) => { const m = int(m1, m2); const day = m === 10 ? int(1, 7) : int(1, 28); return new Date(`2026-${pad(m)}-${pad(day)}T${pad(int(8, 16))}:${pad(int(0, 59))}:00+08:00`); };
const ymd = (d) => d.toISOString().slice(0, 10);

// ---------- pools (fictional) ----------
const MALE = ['Jose', 'Juan', 'Mark', 'John Paul', 'Christian', 'Jerome', 'Rodel', 'Arnel', 'Alvin', 'Ramil', 'Jun', 'Rey', 'Noel', 'Ronald', 'Edgar', 'Felix', 'Vicente', 'Joel', 'Ryan', 'Kenneth', 'Paolo', 'Nathaniel', 'Elijah', 'Gabriel', 'Lorenzo', 'Benjamin', 'Ismael', 'Rommel', 'Dante', 'Nestor'];
const FEMALE = ['Maria', 'Ana', 'Rosalie', 'Marites', 'Jocelyn', 'Lorna', 'Cristina', 'Michelle', 'Jennifer', 'Rowena', 'Grace', 'Joy', 'Angel', 'Kimberly', 'Princess', 'Erlinda', 'Teresa', 'Divina', 'Shiela', 'Mae', 'Hannah', 'Althea', 'Bea', 'Chloe', 'Ella', 'Trisha', 'Nicole', 'Liezel', 'Mylene', 'Remedios'];
const SURN = ['Abellana', 'Bacus', 'Cagas', 'Dumdum', 'Enriquez', 'Fuentes', 'Gonzaga', 'Hinayon', 'Ignacio', 'Jumawan', 'Labrador', 'Mendoza', 'Nacua', 'Ocampo', 'Pagaran', 'Quiamco', 'Rosales', 'Salazar', 'Tabanao', 'Ubaldo', 'Velasco', 'Yap', 'Zamora', 'Amper', 'Baguio', 'Cuizon', 'Daligdig', 'Estrada', 'Flores', 'Galagar', 'Lumapas', 'Manlangit', 'Navarro', 'Paña', 'Remulla', 'Sumampong', 'Tingcang', 'Villarin', 'Wenceslao', 'Ybañez'];
const BRGY = ['Villaflor', 'Lower Lamac', 'Upper Lamac', 'Mobod', 'Canubay', 'Talairon', 'Poblacion I', 'Poblacion II', 'Taboc Norte', 'Taboc Sur', 'Layawan', 'Pines', 'Bunga', 'Dolipos Bajo', 'Senote', 'Lower Langcangan', 'Upper Langcangan', 'Mialen', 'Buenavista', 'Toliyok'];
const OCC_M = ['Farmer', 'Fisherman', 'Driver', 'Carpenter', 'Teacher', 'Government Employee', 'Mechanic', 'Vendor', 'Engineer', 'OFW', 'Security Guard', 'Businessman'];
const OCC_F = ['Teacher', 'Nurse', 'Housewife', 'Vendor', 'Government Employee', 'Midwife', 'Sari-sari Store Owner', 'Bank Teller', 'OFW', 'Seamstress', 'Accountant', 'BHW'];
const PRIESTS = ['Rev. Fr. Danilo R. Rudinas', 'Rev. Fr. Joel M. Lumacang', 'Rev. Fr. Rex B. Ramirez'];
const BISHOP = 'Most Rev. Martin S. Jumoad, D.D.';
const PARISH = 'Holy Rosary Parish', CITY = 'Oroquieta City', PROV = 'Misamis Occidental';
const EMAILS = require('./accounts.js');

// ---------- encoding + batched commit ----------
function enc(v) {
  if (v === null || v === undefined) return { nullValue: null };
  if (v instanceof Date) return { timestampValue: v.toISOString() };
  if (typeof v === 'boolean') return { booleanValue: v };
  if (typeof v === 'number') return Number.isInteger(v) ? { integerValue: String(v) } : { doubleValue: v };
  if (typeof v === 'string') return { stringValue: v };
  if (Array.isArray(v)) return { arrayValue: { values: v.map(enc) } };
  return { mapValue: { fields: Object.fromEntries(Object.entries(v).map(([k, x]) => [k, enc(x)])) } };
}
const writes = [];
const put = (col, id, data) => writes.push({ update: { name: `${PROJECT_DOCS}/${col}/${id}`, fields: Object.fromEntries(Object.entries({ ...data, seed_batch: BATCH }).map(([k, v]) => [k, enc(v)])) } });
async function flush() {
  const url = `https://firestore.googleapis.com/v1/projects/holyparish/databases/(default)/documents:commit`;
  for (let i = 0; i < writes.length; i += 400) {
    await f.api(url, { method: 'POST', body: JSON.stringify({ writes: writes.slice(i, i + 400) }) });
    console.log('committed', Math.min(i + 400, writes.length), '/', writes.length);
  }
}
const count = {};
const tally = (k) => { count[k] = (count[k] || 0) + 1; };

(async () => {
  const users = await f.lookupUsers(Object.values(EMAILS));
  const U = {}; for (const [k, e] of Object.entries(EMAILS)) U[k] = users.find((u) => u.email === e)?.uid;
  const recMeta = (book) => ({ createdAt: new Date().toISOString(), dateEncoded: new Date().toISOString(), recordId: '', bookNo: String(book), pageNo: String(int(1, 120)), lineNo: String(int(1, 24)), certificateIssued: false, staffName: 'Parish Staff', attachmentsChecklist: {}, encoderSignaturePath: null, priestSignaturePath: null, ocrRawText: null });
  const addRecord = (col, type, id, name, date, notes) => { put(col, id, { text: name, type, source: PARISH, image_ref: null, notes: JSON.stringify(notes), record_status: 'official', certificate_status: rnd() < 0.3 ? 'approved' : 'pending', created_by_uid: rnd() < 0.8 ? U.staff : U.admin, created_at: date }); tally(col); };

  const recordPool = []; // [id, type, name, requester]
  const people = [];     // for donations

  // ---------- households, members, and their sacraments ----------
  for (let h = 1; h <= 30; h++) {
    const hid = `seed_x_hh_${pad(h, 3)}`;
    const last = SURN[(h - 1) % SURN.length];
    const brgy = pick(BRGY);
    const reg = d26(1, 10);
    const father = { first: pick(MALE), middle: pick(SURN), last, role: 'Father', g: 'Male', dob: dateIn(1960, 1992), civil: 'Married', occ: pick(OCC_M) };
    const motherMaiden = pick(SURN);
    const mother = { first: pick(FEMALE), middle: pick(SURN), last, maiden: motherMaiden, role: 'Mother', g: 'Female', dob: new Date(father.dob.getTime() + int(-4, 6) * 365 * 864e5), civil: 'Married', occ: pick(OCC_F) };
    const kids = [];
    const nk = int(0, 4);
    for (let k = 0; k < nk; k++) {
      const g = rnd() < 0.5 ? 'Male' : 'Female';
      const dob = new Date(Math.min(Date.now() - 200 * 864e5, mother.dob.getTime() + int(20, 40) * 365 * 864e5 + int(0, 300) * 864e5));
      kids.push({ first: pick(g === 'Male' ? MALE : FEMALE), middle: motherMaiden, last, role: 'Child', g, dob, civil: 'Single', occ: dob.getFullYear() > 2008 ? 'Student' : pick(g === 'Male' ? OCC_M : OCC_F) });
    }
    const members = [father, mother, ...kids];
    if (rnd() < 0.2) members.push({ first: pick(rnd() < 0.5 ? MALE : FEMALE), middle: pick(SURN), last, role: 'Grandparent', g: rnd() < 0.5 ? 'Male' : 'Female', dob: dateIn(1940, 1955), civil: 'Widowed', occ: 'Retired' });
    const owner = U.staff;
    const mids = members.map((_, i) => `${hid}_m${i + 1}`);
    put('households', hid, { householdId: `HH-2026-${pad(200 + h, 3)}`, familyName: last, headOfFamilyId: mids[0], address: `Purok ${int(1, 7)}, ${brgy}, ${CITY}`, barangay: brgy, city: CITY, province: PROV, zipCode: '7207', contactNumber: `09${int(15, 99)}${pad(int(0, 9999999), 7)}`, email: null, notes: null, metadata: {}, isArchived: h === 30, memberCount: members.length, registeredAt: reg, created_at: reg, created_by: owner, userId: owner });
    tally('households');

    const full = (m) => `${m.first} ${m.middle} ${m.last}`;
    const links = members.map(() => ({}));
    // parents' marriage
    if (rnd() < 0.7) {
      const id = `seed_x_mar_${pad(h, 3)}`; const md = new Date(Math.max(father.dob, mother.dob) + int(22, 30) * 365 * 864e5); const date = md > new Date('2026-09-30') ? new Date('2026-05-16T09:00:00+08:00') : md;
      const bride = `${mother.first} ${pick(SURN)} ${mother.maiden}`;
      addRecord('marriage_records', 'marriage', id, `${full(father)} & ${bride}`, date, { marriage: { date: ymd(date), place: PARISH, officiant: pick(PRIESTS), licenseNumber: `${date.getFullYear()}-${pad(int(1, 1500), 4)}` }, groom: { fullName: full(father), ageOrDob: ymd(father.dob), civilStatus: 'Single', religion: 'Roman Catholic', address: `${brgy}, ${CITY}`, father: `${pick(MALE)} ${last}`, mother: `${pick(FEMALE)} ${pick(SURN)}` }, bride: { fullName: bride, ageOrDob: ymd(mother.dob), civilStatus: 'Single', religion: 'Roman Catholic', address: `${pick(BRGY)}, ${CITY}`, father: `${pick(MALE)} ${mother.maiden}`, mother: `${pick(FEMALE)} ${pick(SURN)}` }, witnesses: { witness1: `${pick(MALE)} ${pick(SURN)}`, witness2: `${pick(FEMALE)} ${pick(SURN)}` }, remarks: '', attachments: [], meta: recMeta(int(15, 26)) });
      links[0].marriageRecordId = id; links[1].marriageRecordId = id; recordPool.push([id, 'marriage', `${full(father)} & ${bride}`, full(mother)]);
    }
    // children's baptism and confirmation
    kids.forEach((k, i) => {
      const mi = 2 + i;
      if (rnd() < 0.85) {
        const id = `seed_x_bap_${pad(h, 3)}_${i + 1}`; const bd = new Date(k.dob.getTime() + int(30, 300) * 864e5); const date = bd > new Date('2026-10-04') ? new Date('2026-10-04T10:00:00+08:00') : bd;
        addRecord('baptism_records', 'baptism', id, full(k), date, { registry: { registryNo: `B-${date.getFullYear()}-${pad(int(1, 250), 3)}`, bookNo: String(int(35, 52)), pageNo: String(int(1, 120)), lineNo: String(int(1, 24)) }, child: { fullName: full(k), dateOfBirth: ymd(k.dob), placeOfBirth: CITY, gender: k.g, address: `${brgy}, ${CITY}` }, parents: { father: full(father), mother: `${mother.first} ${mother.maiden}`, marriageInfo: links[0].marriageRecordId ? 'Church' : 'Civil' }, godparents: { godfather1: `${pick(MALE)} ${pick(SURN)}`, godmother1: `${pick(FEMALE)} ${pick(SURN)}`, godfather2: '', godmother2: '' }, baptism: { date: ymd(date), time: pick(['9:00 AM', '10:00 AM', '11:00 AM']), place: PARISH, minister: pick(PRIESTS) }, metadata: { remarks: '', certificateIssued: false, staffName: 'Parish Staff', dateEncoded: new Date().toISOString(), recordId: '', attachmentsChecklist: {} }, attachments: [] });
        links[mi].baptismRecordId = id; recordPool.push([id, 'baptism', full(k), full(mother)]);
      }
      const age = (Date.now() - k.dob) / (365 * 864e5);
      if (age > 13 && rnd() < 0.75) {
        const id = `seed_x_con_${pad(h, 3)}_${i + 1}`; const cd = new Date(Math.min(new Date('2026-08-22').getTime(), k.dob.getTime() + int(12, 16) * 365 * 864e5));
        addRecord('confirmation_records', 'confirmation', id, full(k), cd, { confirmand: { fullName: full(k), dateOfBirth: ymd(k.dob), placeOfBirth: CITY, address: `${brgy}, ${CITY}` }, parents: { father: full(father), mother: `${mother.first} ${mother.maiden}` }, sponsor: { fullName: `${pick(FEMALE)} ${pick(SURN)}`, relationship: pick(['Godmother', 'Aunt', 'Uncle', 'Godfather']) }, confirmation: { date: ymd(cd), place: PARISH, officiant: BISHOP }, remarks: '', attachments: [], meta: recMeta(int(8, 13)) });
        links[mi].confirmationRecordId = id; recordPool.push([id, 'confirmation', full(k), full(mother)]);
      }
    });
    members.forEach((m, i) => {
      put('household_members', mids[i], { householdId: hid, firstName: m.first, middleName: m.middle, lastName: m.last, suffix: null, fullName: full(m), role: m.role, birthDate: m.dob, birthPlace: CITY, gender: m.g, civilStatus: m.civil, occupation: m.occ, contactNumber: i === 0 ? `09${int(15, 99)}${pad(int(0, 9999999), 7)}` : null, email: null, isActive: true, baptismRecordId: null, confirmationRecordId: null, marriageRecordId: null, deathRecordId: null, ...links[i], metadata: {}, dateAdded: reg, created_by: owner, userId: owner });
      tally('household_members');
    });
    people.push(full(father), full(mother));
  }

  // ---------- funerals (deceased, not household members) ----------
  for (let i = 1; i <= 12; i++) {
    const g = rnd() < 0.5 ? 'Male' : 'Female'; const last = pick(SURN);
    const name = `${pick(g === 'Male' ? MALE : FEMALE)} ${pick(SURN)} ${last}`;
    const dod = rnd() < 0.5 ? d26(1, 10) : dateIn(2019, 2025); const dob = dateIn(1935, 1965);
    const burial = new Date(dod.getTime() + int(3, 7) * 864e5);
    const id = `seed_x_fun_${pad(i, 3)}`;
    addRecord('funeral_records', 'funeral', id, name, burial, { deceased: { fullName: name, gender: g, age: String(Math.floor((dod - dob) / (365 * 864e5))), dateOfBirth: ymd(dob), dateOfDeath: ymd(dod), placeOfDeath: `${pick(BRGY)}, ${CITY}`, causeOfDeath: pick(['Cardiac arrest', 'Pneumonia', 'Stroke', 'Kidney failure', 'Old age', 'Diabetes complications']), civilStatus: pick(['Married', 'Widowed']), address: `Purok ${int(1, 7)}, ${pick(BRGY)}, ${CITY}` }, family: { father: '', mother: '', spouse: `${pick(g === 'Male' ? FEMALE : MALE)} ${last}` }, representative: { name: `${pick(MALE)} ${last}`, relationship: pick(['Son', 'Daughter', 'Spouse', 'Grandson']) }, burial: { date: ymd(burial), place: 'Oroquieta City Catholic Cemetery', officiant: pick(PRIESTS) }, remarks: '', attachments: [], meta: recMeta(int(5, 8)) });
    recordPool.push([id, 'death', name, `${pick(MALE)} ${last}`]);
  }

  // ---------- certificate requests + matching fee payments ----------
  const FEE = { baptism: ['Baptism', 150], confirmation: ['Confirmation', 150], marriage: ['Marriage', 300], death: ['Death', 150] };
  const STATUSES = ['pending', 'pending', 'pending', 'approved', 'approved', 'ready', 'completed', 'completed', 'completed', 'completed', 'rejected', 'cancelled'];
  for (let r = 1; r <= 45; r++) {
    const [rid, type, name, by] = pick(recordPool);
    const status = r > 38 ? 'pending' : pick(STATUSES);
    const t = status === 'pending' ? d26(9, 10) : d26(3, 10);
    const fromUser = rnd() < 0.15;
    const id = `seed_x_req_${pad(r, 3)}`;
    const done = !['pending', 'cancelled'].includes(status);
    put('requests', id, { request_type: type, requester_name: name, certificate_for_name: name, submitted_by_name: by, record_id: rid, parish_id: null, status, requested_at: t, created_at: t, updated_at: new Date(t.getTime() + 2 * 864e5), created_by_uid: fromUser ? U.user : U.staff, notification_sent: done, ...(done ? { processed_at: new Date(t.getTime() + int(1, 4) * 864e5), processed_by: U.staff } : {}), ...(status === 'rejected' ? { remarks: pick(['Record not found in the register for the given date.', 'Details do not match the register entry. Please visit the parish office.']) } : {}), ...(status === 'cancelled' ? { cancelled_at: new Date(t.getTime() + 864e5) } : {}) });
    tally('requests');
    if (['ready', 'completed'].includes(status)) {
      const [cert, amt] = FEE[type];
      put('donations', `seed_x_fee_${pad(r, 3)}`, { amount: amt, method: rnd() < 0.7 ? 'cash' : 'gcash', campaign: 'certificate', certificate_type: cert, donor_name: by, anonymous: false, donor_id: U.finance, reconciled: rnd() < 0.85, online: false, created_at: new Date(t.getTime() + int(1, 3) * 864e5) });
      tally('certificate fees');
    }
  }

  // ---------- donations across the year ----------
  const TYPES = ['Tithes / General Fund', 'Church Maintenance', 'Parish Relief Fund', 'Youth Ministry', 'Community Outreach', 'Scholarship Program', 'Mass Intention', 'Building Fund'];
  const AMTS = [50, 100, 100, 200, 200, 300, 500, 500, 500, 1000, 1000, 1500, 2000, 2500, 3000, 5000, 10000];
  for (let i = 1; i <= 110; i++) {
    const t = d26(1, 10); const online = rnd() < 0.45; const method = online ? pick(['gcash', 'gcash', 'gcash', 'maya', 'gotyme']) : 'cash';
    const anon = rnd() < 0.12; const name = anon ? null : pick(people); const type = pick(TYPES);
    const recent = t > new Date('2026-09-25');
    const reconciled = recent ? rnd() < 0.3 : rnd() < 0.92;
    put('donations', `seed_x_don_${pad(i, 3)}`, { amount: pick(AMTS), method, campaign: type, donation_type: type, payment_method: method, payment_channel: { gcash: 'GCash', maya: 'Maya', gotyme: 'GoTyme', cash: 'Cash' }[method], donor_name: name, donor_email: null, donor_phone: online ? `09${int(15, 99)}${pad(int(0, 9999999), 7)}` : null, donor_message: online && rnd() < 0.3 ? pick(['For the parish fiesta.', 'Thanksgiving for a safe delivery.', 'In memory of my parents.', 'For the typhoon victims.']) : null, anonymous: anon, donor_id: U.finance, reconciled, online, source: online ? 'online' : 'manual_cash', amount_pending: false, status: online ? (reconciled ? 'verified' : 'pending_verification') : 'recorded', qr_transfer_confirmed: online, created_at: t, updated_at: t, finance_notified: true });
    tally('donations');
  }

  // ---------- more announcements (incl. past ones) and events ----------
  const ANN = [
    ['Parish Pastoral Council Meeting', 'All council members are requested to attend the quarterly meeting. Agenda: fiesta preparations and the 2027 budget.', '2026-09-12T14:00:00+08:00', 'Parish Hall', 'general'],
    ['Feeding Program for Children', 'The Social Action Ministry will hold a feeding program for children in Barangay Senote. Volunteers are welcome.', '2026-09-26T08:00:00+08:00', 'Barangay Senote Covered Court', 'general'],
    ['Altar Servers Recruitment', 'Boys and girls aged 10 to 16 who wish to serve at the altar may sign up after any Sunday Mass.', '2026-08-30T10:00:00+08:00', 'Parish Office', 'general'],
    ['Second Collection for Typhoon Victims', 'A second collection will be taken at all Masses this weekend for families affected by the recent typhoon.', '2026-09-20T06:00:00+08:00', 'Holy Rosary Parish Church', 'general'],
    ['Marriage Banns', 'Anyone who knows of an impediment to this marriage is asked to inform the parish priest.', '2026-11-07T15:00:00+08:00', 'Holy Rosary Parish Church', 'marriage', 'Christian Abellana Bacus', 'Michelle Gonzaga Fuentes'],
    ['Marriage Banns', 'Anyone who knows of an impediment to this marriage is asked to inform the parish priest.', '2026-11-14T10:00:00+08:00', 'Holy Rosary Parish Church', 'marriage', 'Kenneth Rosales Yap', 'Trisha Navarro Lumapas'],
    ['Advent Recollection', 'A half-day recollection to prepare for Advent, open to all parishioners.', '2026-11-28T08:00:00+08:00', 'Parish Hall', 'general'],
    ['Simbang Gabi Schedule', 'Dawn Masses from December 16 to 24 at 4:30 AM, and anticipated evening Masses at 7:30 PM.', '2026-12-16T04:30:00+08:00', 'Holy Rosary Parish Church', 'general'],
  ];
  ANN.forEach(([title, desc, when, loc, type, p1, p2], i) => {
    put('announcements', `seed_x_ann_${pad(i + 1, 3)}`, { title, description: desc, imageUrl: null, imageStoragePath: null, imageUrl2: null, imageStoragePath2: null, attachmentUrl: null, attachmentStoragePath: null, person1Name: p1 || null, person2Name: p2 || null, eventDateTime: new Date(when), location: loc, status: 'active', pinned: false, createdByUid: U.admin, createdAt: new Date(new Date(when).getTime() - int(5, 20) * 864e5), updatedAt: new Date(), views: int(5, 140), announcementType: type });
    tally('announcements');
  });
  const EV = [
    ['Confession Schedule', 'Sacrament of Reconciliation before the evening Mass.', 'recurring', null, 'weekly', ['Saturday'], '16:00', '17:30'],
    ['Baptism Schedule', 'Baptisms are held every Sunday after the 10:00 AM Mass. Register at the parish office at least one week before.', 'recurring', null, 'weekly', ['Sunday'], '11:00', '12:00'],
    ['Couples for Christ Prayer Meeting', 'Monthly prayer meeting for couples.', 'one-time', '2026-10-24T18:00:00+08:00'],
    ['Catechists Formation Seminar', 'Formation seminar for volunteer catechists.', 'one-time', '2026-11-08T08:00:00+08:00'],
  ];
  EV.forEach(([title, desc, type, when, pat, days, t1, t2], i) => {
    put('events', `seed_x_evt_${pad(i + 1, 3)}`, { title, description: desc, imageUrl: null, imageStoragePath: null, location: 'Holy Rosary Parish Church', eventType: type, eventDateTime: when ? new Date(when) : null, eventEndDateTime: when ? new Date(new Date(when).getTime() + 3 * 3600e3) : null, recurrencePattern: pat || null, recurrenceDays: days || null, recurrenceTime: t1 || null, recurrenceEndTime: t2 || null, status: 'active', pinned: false, createdByUid: U.admin, createdAt: new Date(), updatedAt: new Date() });
    tally('events');
  });

  // ---------- notifications and audit log ----------
  for (let i = 1; i <= 24; i++) {
    const kind = pick(['req', 'don', 'user']); const t = new Date(Date.now() - int(1, 400) * 3600e3);
    const n = kind === 'req' ? { audience: ['admin', 'staff'], title: 'New certificate request', body: `${pick(people)} requested a ${pick(['Baptism', 'Confirmation', 'Marriage', 'Death'])} certificate.`, type: 'new_request', route: '/staff/requests' }
      : kind === 'don' ? { audience: ['finance', 'admin'], title: 'New online donation', body: `${pick(people)} donated ₱${pick(AMTS).toLocaleString('en-US')}.00 via ${pick(['GCash', 'Maya'])}.`, type: 'donation', route: '/finance/donations' }
      : { user_id: U.user, title: 'Parish announcement', body: pick(['The Fiesta Mass is on October 7 at 9:00 AM.', 'Catechism registration closes on October 31.', 'All Souls Day Masses: November 2 at 6:00 AM.']), type: 'announcement', route: '/user/announcements' };
    put('notifications', `seed_x_ntf_${pad(i, 3)}`, { ...n, read: rnd() < 0.5, archived: false, created_at: t, created_by_uid: 'system' });
    tally('notifications');
  }
  const ACTS = [['record_create', 'Created'], ['record_update', 'Updated'], ['request_status_change', 'Changed status of'], ['login', 'Signed in'], ['record_bulk_create', 'Bulk created']];
  for (let i = 1; i <= 30; i++) {
    const who = pick(['staff', 'staff', 'admin', 'finance']); const [action, verb] = pick(ACTS); const [rid, type, name] = pick(recordPool);
    const details = action === 'login' ? `${verb} from web` : action === 'record_bulk_create' ? `${verb} ${int(5, 24)} baptism records from OCR` : action === 'request_status_change' ? `${verb} a ${type} certificate request` : `${verb} ${type} record "${name}" (ID: ${rid})`;
    const t = d26(6, 10);
    put('audit_logs', `seed_x_aud_${pad(i, 3)}`, { action, details, user_id: U[who], user_email: EMAILS[who], user_name: who[0].toUpperCase() + who.slice(1), user_role: who, new_values: null, timestamp: t, created_at: t });
    tally('audit_logs');
  }

  await flush();
  console.log('DONE', JSON.stringify(count), 'total', writes.length);
})().catch((e) => { console.error('FAILED', e.message); process.exit(1); });
