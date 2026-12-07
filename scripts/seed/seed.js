// Sample data for the Holy Rosary Parish system (project: holyparish).
//   node seed.js          -> writes the sample data (safe to re-run; same IDs are overwritten)
//   node seed.js --clean  -> deletes every document this script created (IDs start with "seed_")
// All people below are fictional. Every document carries seed_batch: 'sample-2026-10'.
const f = require('./fs.js');
const BATCH = 'sample-2026-10';
const D = (s) => new Date(s + (s.length <= 10 ? 'T09:00:00+08:00' : ''));
const iso = (d) => d.toISOString();

const EMAILS = require('./accounts.js');
const PARISH = 'Holy Rosary Parish';
const CITY = 'Oroquieta City', PROV = 'Misamis Occidental', ZIP = '7207';
const PRIESTS = ['Rev. Fr. Danilo R. Rudinas', 'Rev. Fr. Joel M. Lumacang', 'Most Rev. Martin S. Jumoad, D.D.'];

// ---------------- households and members ----------------
const HOUSEHOLDS = [
  { key: 'user', family: 'Villanueva', brgy: 'Villaflor', street: 'Purok 3, Villaflor', phone: '09171234501', owner: 'user', members: [
    ['Roberto', 'Cruz', 'Villanueva', 'Father', 'M', '1984-03-12', 'Married', 'Fisherman'],
    ['Liza', 'Montero', 'Villanueva', 'Mother', 'F', '1987-07-25', 'Married', 'Teacher'],
    ['Andrea', 'Montero', 'Villanueva', 'Child', 'F', '2012-05-04', 'Single', 'Student'],
    ['Miguel', 'Montero', 'Villanueva', 'Child', 'M', '2016-11-18', 'Single', 'Student'],
  ] },
  { key: 'h2', family: 'Dela Peña', brgy: 'Lower Lamac', street: 'Purok 1, Lower Lamac', phone: '09181234502', members: [
    ['Ernesto', 'Lim', 'Dela Peña', 'Father', 'M', '1975-01-30', 'Married', 'Farmer'],
    ['Teresita', 'Gomez', 'Dela Peña', 'Mother', 'F', '1978-09-14', 'Married', 'Vendor'],
    ['Joshua', 'Gomez', 'Dela Peña', 'Child', 'M', '2004-02-22', 'Single', 'Seminarian'],
  ] },
  { key: 'h3', family: 'Sarmiento', brgy: 'Mobod', street: 'Zone 2, Mobod', phone: '09191234503', members: [
    ['Carlo', 'Reyes', 'Sarmiento', 'Father', 'M', '1990-06-08', 'Married', 'Electrician'],
    ['Joanna', 'Abella', 'Sarmiento', 'Mother', 'F', '1993-12-02', 'Married', 'Nurse'],
    ['Gabriel', 'Abella', 'Sarmiento', 'Child', 'M', '2021-08-15', 'Single', ''],
  ] },
  { key: 'h4', family: 'Bacalso', brgy: 'Canubay', street: 'Purok 5, Canubay', phone: '09201234504', members: [
    ['Fe', 'Ramos', 'Bacalso', 'Grandparent', 'F', '1950-04-19', 'Widowed', 'Retired'],
    ['Rogelio', 'Ramos', 'Bacalso', 'Father', 'M', '1972-10-10', 'Married', 'Driver'],
    ['Maricel', 'Tan', 'Bacalso', 'Mother', 'F', '1976-02-28', 'Married', 'Housewife'],
  ] },
  { key: 'h5', family: 'Quijano', brgy: 'Talairon', street: 'Sitio Lumbay, Talairon', phone: '09211234505', members: [
    ['Dennis', 'Uy', 'Quijano', 'Father', 'M', '1995-03-03', 'Married', 'Barangay Tanod'],
    ['Kristine', 'Sabado', 'Quijano', 'Spouse', 'F', '1997-07-07', 'Married', 'Call Center Agent'],
  ] },
  { key: 'h6', family: 'Ompad', brgy: 'Poblacion II', street: 'Rizal St., Poblacion II', phone: '09221234506', members: [
    ['Antonio', 'Lagura', 'Ompad', 'Father', 'M', '1968-05-21', 'Married', 'Businessman'],
    ['Gloria', 'Pacana', 'Ompad', 'Mother', 'F', '1970-08-09', 'Married', 'Accountant'],
    ['Patricia', 'Pacana', 'Ompad', 'Child', 'F', '2009-01-16', 'Single', 'Student'],
    ['Ramon', 'Pacana', 'Ompad', 'Child', 'M', '2011-04-27', 'Single', 'Student'],
  ] },
  { key: 'h7', family: 'Cabahug', brgy: 'Taboc Norte', street: 'Purok 2, Taboc Norte', phone: '09231234507', members: [
    ['Leonardo', 'Sy', 'Cabahug', 'Father', 'M', '1958-12-12', 'Widowed', 'Retired Teacher'],
    ['Angelica', 'Sy', 'Cabahug', 'Child', 'F', '1992-09-30', 'Single', 'Pharmacist'],
  ] },
  { key: 'h8', family: 'Tagalog', brgy: 'Layawan', street: 'Purok 4, Layawan', phone: '09241234508', members: [
    ['Jerome', 'Bautista', 'Tagalog', 'Father', 'M', '1988-02-14', 'Married', 'Carpenter'],
    ['Rhea', 'Ladera', 'Tagalog', 'Mother', 'F', '1991-06-21', 'Married', 'Sari-sari Store Owner'],
    ['Sofia', 'Ladera', 'Tagalog', 'Child', 'F', '2018-03-09', 'Single', 'Student'],
  ] },
];

// ---------------- sacramental records ----------------
// [id, type, dateOfSacrament, name, notes-builder]
function meta(book, page, line, staff = 'Parish Staff') {
  return { createdAt: iso(new Date()), dateEncoded: iso(new Date()), recordId: '', bookNo: book, pageNo: page, lineNo: line, certificateIssued: false, staffName: staff, attachmentsChecklist: {}, encoderSignaturePath: null, priestSignaturePath: null, ocrRawText: null };
}
const RECORDS = [
  ['seed_bap_andrea', 'baptism', '2012-06-10', 'Andrea Montero Villanueva', { registry: { registryNo: 'B-2012-114', bookNo: '42', pageNo: '57', lineNo: '3' }, child: { fullName: 'Andrea Montero Villanueva', dateOfBirth: '2012-05-04', placeOfBirth: 'Oroquieta City', gender: 'Female', address: 'Purok 3, Villaflor, Oroquieta City' }, parents: { father: 'Roberto Cruz Villanueva', mother: 'Liza Montero', marriageInfo: 'Church' }, godparents: { godfather1: 'Nestor Abad', godmother1: 'Corazon Lim', godfather2: '', godmother2: '' }, baptism: { date: '2012-06-10', time: '10:00 AM', place: PARISH, minister: PRIESTS[0] }, metadata: { remarks: '', certificateIssued: false, staffName: 'Parish Staff', dateEncoded: iso(new Date()), recordId: 'B-2012-114', attachmentsChecklist: {} }, attachments: [] }],
  ['seed_bap_miguel', 'baptism', '2017-01-08', 'Miguel Montero Villanueva', { registry: { registryNo: 'B-2017-006', bookNo: '47', pageNo: '3', lineNo: '6' }, child: { fullName: 'Miguel Montero Villanueva', dateOfBirth: '2016-11-18', placeOfBirth: 'Oroquieta City', gender: 'Male', address: 'Purok 3, Villaflor, Oroquieta City' }, parents: { father: 'Roberto Cruz Villanueva', mother: 'Liza Montero', marriageInfo: 'Church' }, godparents: { godfather1: 'Arnel Sabado', godmother1: 'Wilma Tan', godfather2: '', godmother2: '' }, baptism: { date: '2017-01-08', time: '9:00 AM', place: PARISH, minister: PRIESTS[1] }, metadata: { remarks: '', certificateIssued: true, staffName: 'Parish Staff', dateEncoded: iso(new Date()), recordId: 'B-2017-006', attachmentsChecklist: {} }, attachments: [] }],
  ['seed_bap_gabriel', 'baptism', '2021-10-03', 'Gabriel Abella Sarmiento', { registry: { registryNo: 'B-2021-188', bookNo: '51', pageNo: '94', lineNo: '2' }, child: { fullName: 'Gabriel Abella Sarmiento', dateOfBirth: '2021-08-15', placeOfBirth: 'Misamis Occidental Provincial Hospital', gender: 'Male', address: 'Zone 2, Mobod, Oroquieta City' }, parents: { father: 'Carlo Reyes Sarmiento', mother: 'Joanna Abella', marriageInfo: 'Church' }, godparents: { godfather1: 'Paolo Reyes', godmother1: 'Grace Abella', godfather2: '', godmother2: '' }, baptism: { date: '2021-10-03', time: '11:00 AM', place: PARISH, minister: PRIESTS[0] }, metadata: { remarks: '', certificateIssued: false, staffName: 'Parish Staff', dateEncoded: iso(new Date()), recordId: 'B-2021-188', attachmentsChecklist: {} }, attachments: [] }],
  ['seed_bap_sofia', 'baptism', '2018-05-20', 'Sofia Ladera Tagalog', { registry: { registryNo: 'B-2018-097', bookNo: '48', pageNo: '49', lineNo: '1' }, child: { fullName: 'Sofia Ladera Tagalog', dateOfBirth: '2018-03-09', placeOfBirth: 'Oroquieta City', gender: 'Female', address: 'Purok 4, Layawan, Oroquieta City' }, parents: { father: 'Jerome Bautista Tagalog', mother: 'Rhea Ladera', marriageInfo: 'Civil' }, godparents: { godfather1: 'Ruel Ladera', godmother1: 'Mary Bautista', godfather2: '', godmother2: '' }, baptism: { date: '2018-05-20', time: '10:00 AM', place: PARISH, minister: PRIESTS[1] }, metadata: { remarks: '', certificateIssued: false, staffName: 'Parish Staff', dateEncoded: iso(new Date()), recordId: 'B-2018-097', attachmentsChecklist: {} }, attachments: [] }],

  ['seed_con_andrea', 'confirmation', '2024-08-17', 'Andrea Montero Villanueva', { confirmand: { fullName: 'Andrea Montero Villanueva', dateOfBirth: '2012-05-04', placeOfBirth: 'Oroquieta City', address: 'Purok 3, Villaflor, Oroquieta City' }, parents: { father: 'Roberto Cruz Villanueva', mother: 'Liza Montero' }, sponsor: { fullName: 'Corazon Lim', relationship: 'Godmother' }, confirmation: { date: '2024-08-17', place: PARISH, officiant: PRIESTS[2] }, remarks: '', attachments: [], meta: meta('12', '33', '8') }],
  ['seed_con_joshua', 'confirmation', '2017-08-19', 'Joshua Gomez Dela Peña', { confirmand: { fullName: 'Joshua Gomez Dela Peña', dateOfBirth: '2004-02-22', placeOfBirth: 'Oroquieta City', address: 'Purok 1, Lower Lamac, Oroquieta City' }, parents: { father: 'Ernesto Lim Dela Peña', mother: 'Teresita Gomez' }, sponsor: { fullName: 'Alfredo Gomez', relationship: 'Uncle' }, confirmation: { date: '2017-08-19', place: PARISH, officiant: PRIESTS[2] }, remarks: '', attachments: [], meta: meta('9', '71', '14') }],
  ['seed_con_patricia', 'confirmation', '2022-08-20', 'Patricia Pacana Ompad', { confirmand: { fullName: 'Patricia Pacana Ompad', dateOfBirth: '2009-01-16', placeOfBirth: 'Cebu City', address: 'Rizal St., Poblacion II, Oroquieta City' }, parents: { father: 'Antonio Lagura Ompad', mother: 'Gloria Pacana' }, sponsor: { fullName: 'Lourdes Pacana', relationship: 'Aunt' }, confirmation: { date: '2022-08-20', place: PARISH, officiant: PRIESTS[2] }, remarks: '', attachments: [], meta: meta('11', '18', '5') }],

  ['seed_mar_villanueva', 'marriage', '2010-12-18', 'Roberto Cruz Villanueva & Liza Montero', { marriage: { date: '2010-12-18', place: PARISH, officiant: PRIESTS[0], licenseNumber: '2010-1187' }, groom: { fullName: 'Roberto Cruz Villanueva', ageOrDob: '1984-03-12', civilStatus: 'Single', religion: 'Roman Catholic', address: 'Villaflor, Oroquieta City', father: 'Felipe Villanueva', mother: 'Rosario Cruz' }, bride: { fullName: 'Liza Montero', ageOrDob: '1987-07-25', civilStatus: 'Single', religion: 'Roman Catholic', address: 'Canubay, Oroquieta City', father: 'Ramon Montero', mother: 'Elena Diaz' }, witnesses: { witness1: 'Nestor Abad', witness2: 'Corazon Lim' }, remarks: '', attachments: [], meta: meta('21', '40', '2') }],
  ['seed_mar_sarmiento', 'marriage', '2019-02-14', 'Carlo Reyes Sarmiento & Joanna Abella', { marriage: { date: '2019-02-14', place: PARISH, officiant: PRIESTS[1], licenseNumber: '2019-0231' }, groom: { fullName: 'Carlo Reyes Sarmiento', ageOrDob: '1990-06-08', civilStatus: 'Single', religion: 'Roman Catholic', address: 'Mobod, Oroquieta City', father: 'Danilo Sarmiento', mother: 'Luz Reyes' }, bride: { fullName: 'Joanna Abella', ageOrDob: '1993-12-02', civilStatus: 'Single', religion: 'Roman Catholic', address: 'Talairon, Oroquieta City', father: 'Jose Abella', mother: 'Nenita Cuizon' }, witnesses: { witness1: 'Paolo Reyes', witness2: 'Grace Abella' }, remarks: '', attachments: [], meta: meta('24', '12', '4') }],
  ['seed_mar_quijano', 'marriage', '2025-06-07', 'Dennis Uy Quijano & Kristine Sabado', { marriage: { date: '2025-06-07', place: PARISH, officiant: PRIESTS[0], licenseNumber: '2025-0642' }, groom: { fullName: 'Dennis Uy Quijano', ageOrDob: '1995-03-03', civilStatus: 'Single', religion: 'Roman Catholic', address: 'Talairon, Oroquieta City', father: 'Ricardo Quijano', mother: 'Amelia Uy' }, bride: { fullName: 'Kristine Sabado', ageOrDob: '1997-07-07', civilStatus: 'Single', religion: 'Roman Catholic', address: 'Lower Lamac, Oroquieta City', father: 'Arnel Sabado', mother: 'Josefina Lim' }, witnesses: { witness1: 'Marlon Uy', witness2: 'Cristina Sabado' }, remarks: '', attachments: [], meta: meta('26', '58', '1') }],

  ['seed_fun_rufino', 'funeral', '2023-03-02', 'Rufino Ramos Bacalso', { deceased: { fullName: 'Rufino Ramos Bacalso', gender: 'Male', age: '76', dateOfBirth: '1946-09-02', dateOfDeath: '2023-02-27', placeOfDeath: 'Canubay, Oroquieta City', causeOfDeath: 'Cardiac arrest', civilStatus: 'Married', address: 'Purok 5, Canubay, Oroquieta City' }, family: { father: '', mother: '', spouse: 'Fe Ramos Bacalso' }, representative: { name: 'Rogelio Ramos Bacalso', relationship: 'Son' }, burial: { date: '2023-03-02', place: 'Oroquieta City Catholic Cemetery', officiant: PRIESTS[1] }, remarks: '', attachments: [], meta: meta('7', '22', '9') }],
  ['seed_fun_consuelo', 'funeral', '2020-07-15', 'Consuelo Sy Cabahug', { deceased: { fullName: 'Consuelo Sy Cabahug', gender: 'Female', age: '61', dateOfBirth: '1959-01-20', dateOfDeath: '2020-07-12', placeOfDeath: 'Oroquieta City', causeOfDeath: 'Pneumonia', civilStatus: 'Married', address: 'Purok 2, Taboc Norte, Oroquieta City' }, family: { father: '', mother: '', spouse: 'Leonardo Sy Cabahug' }, representative: { name: 'Angelica Sy Cabahug', relationship: 'Daughter' }, burial: { date: '2020-07-15', place: 'Oroquieta City Catholic Cemetery', officiant: PRIESTS[0] }, remarks: '', attachments: [], meta: meta('6', '80', '3') }],
];
const COL = { baptism: 'baptism_records', confirmation: 'confirmation_records', marriage: 'marriage_records', funeral: 'funeral_records' };
// member full name -> record links
const LINKS = {
  'Andrea Montero Villanueva': { baptismRecordId: 'seed_bap_andrea', confirmationRecordId: 'seed_con_andrea' },
  'Miguel Montero Villanueva': { baptismRecordId: 'seed_bap_miguel' },
  'Roberto Cruz Villanueva': { marriageRecordId: 'seed_mar_villanueva' },
  'Liza Montero Villanueva': { marriageRecordId: 'seed_mar_villanueva' },
  'Gabriel Abella Sarmiento': { baptismRecordId: 'seed_bap_gabriel' },
  'Carlo Reyes Sarmiento': { marriageRecordId: 'seed_mar_sarmiento' },
  'Joanna Abella Sarmiento': { marriageRecordId: 'seed_mar_sarmiento' },
  'Joshua Gomez Dela Peña': { confirmationRecordId: 'seed_con_joshua' },
  'Patricia Pacana Ompad': { confirmationRecordId: 'seed_con_patricia' },
  'Sofia Ladera Tagalog': { baptismRecordId: 'seed_bap_sofia' },
  'Dennis Uy Quijano': { marriageRecordId: 'seed_mar_quijano' },
  'Kristine Sabado Quijano': { marriageRecordId: 'seed_mar_quijano' },
};

async function seed() {
  const users = await f.lookupUsers(Object.values(EMAILS));
  const U = {}; for (const [k, e] of Object.entries(EMAILS)) U[k] = users.find((u) => u.email === e)?.uid;
  if (Object.values(U).some((x) => !x)) throw new Error('Could not resolve all user accounts: ' + JSON.stringify(U));
  const tag = { seed_batch: BATCH };
  let n = 0; const put = async (c, id, d) => { await f.set(c, id, { ...d, ...tag }); n++; };

  // settings: certificate fees
  await put('settings', 'certificate_fees', { Baptism: 150, Confirmation: 150, Marriage: 300, Death: 150, updated_at: new Date() });

  // records
  for (const [id, type, date, name, notes] of RECORDS) {
    await put(COL[type], id, { text: name, type, source: PARISH, image_ref: null, notes: JSON.stringify(notes), record_status: 'official', certificate_status: notes?.metadata?.certificateIssued ? 'approved' : 'pending', created_by_uid: U.staff, created_at: D(date) });
  }

  // households + members
  let hh = 1;
  for (const h of HOUSEHOLDS) {
    const owner = h.owner ? U[h.owner] : U.staff;
    const hid = `seed_hh_${h.key}`;
    const reg = D(`2026-0${(hh % 3) + 7}-${String(5 + hh * 3).padStart(2, '0')}`);
    const memberIds = h.members.map((_, i) => `${hid}_m${i + 1}`);
    await put('households', hid, { householdId: `HH-2026-${String(100 + hh).padStart(3, '0')}`, familyName: h.family, headOfFamilyId: memberIds[0], address: `${h.street}, ${CITY}`, barangay: h.brgy, city: CITY, province: PROV, zipCode: ZIP, contactNumber: h.phone, email: h.owner ? EMAILS.user : null, notes: null, metadata: {}, isArchived: false, memberCount: h.members.length, registeredAt: reg, created_at: reg, created_by: owner, userId: owner });
    for (let i = 0; i < h.members.length; i++) {
      const [first, middle, last, role, g, dob, civil, occ] = h.members[i];
      const full = `${first} ${middle} ${last}`;
      await put('household_members', memberIds[i], { householdId: hid, firstName: first, middleName: middle, lastName: last, suffix: null, fullName: full, role, birthDate: D(dob), birthPlace: 'Oroquieta City', gender: g === 'M' ? 'Male' : 'Female', civilStatus: civil, occupation: occ, contactNumber: i === 0 ? h.phone : null, email: null, isActive: true, baptismRecordId: null, confirmationRecordId: null, marriageRecordId: null, deathRecordId: null, ...(LINKS[full] || {}), metadata: {}, dateAdded: reg, created_by: owner, userId: owner });
    }
    hh++;
  }

  // certificate requests
  const REQ = [
    ['seed_req_1', 'user', 'baptism', 'Miguel Montero Villanueva', 'Liza Montero Villanueva', 'seed_bap_miguel', 'completed', '2026-09-08'],
    ['seed_req_2', 'user', 'confirmation', 'Andrea Montero Villanueva', 'Liza Montero Villanueva', 'seed_con_andrea', 'approved', '2026-10-02'],
    ['seed_req_3', 'user', 'marriage', 'Roberto Cruz Villanueva & Liza Montero', 'Roberto Cruz Villanueva', 'seed_mar_villanueva', 'pending', '2026-10-06'],
    ['seed_req_4', 'staff', 'baptism', 'Gabriel Abella Sarmiento', 'Joanna Abella Sarmiento', 'seed_bap_gabriel', 'ready', '2026-09-29'],
    ['seed_req_5', 'staff', 'confirmation', 'Joshua Gomez Dela Peña', 'Teresita Gomez Dela Peña', 'seed_con_joshua', 'completed', '2026-09-15'],
    ['seed_req_6', 'staff', 'death', 'Rufino Ramos Bacalso', 'Rogelio Ramos Bacalso', 'seed_fun_rufino', 'pending', '2026-10-05'],
    ['seed_req_7', 'staff', 'marriage', 'Dennis Uy Quijano & Kristine Sabado', 'Kristine Sabado Quijano', 'seed_mar_quijano', 'rejected', '2026-09-22'],
    ['seed_req_8', 'user', 'baptism', 'Andrea Montero Villanueva', 'Liza Montero Villanueva', 'seed_bap_andrea', 'cancelled', '2026-08-28'],
  ];
  for (const [id, who, type, forName, by, rec, status, date] of REQ) {
    const t = D(date); const done = status !== 'pending';
    await put('requests', id, { request_type: type, requester_name: forName, certificate_for_name: forName, submitted_by_name: by, record_id: rec, parish_id: null, status, requested_at: t, created_at: t, updated_at: new Date(t.getTime() + 2 * 864e5), created_by_uid: U[who], notification_sent: done, ...(done && status !== 'cancelled' ? { processed_at: new Date(t.getTime() + 2 * 864e5), processed_by: U.staff } : {}), ...(status === 'rejected' ? { remarks: 'Record details did not match the marriage register entry. Please visit the parish office.' } : {}), ...(status === 'cancelled' ? { cancelled_at: new Date(t.getTime() + 864e5) } : {}) });
  }

  // donations (general) and certificate fee payments
  const DON = [
    ['seed_don_1', 'user', 'Liza Montero Villanueva', 500, 'gcash', 'Tithes / General Fund', '2026-08-10', true, 'online'],
    ['seed_don_2', 'user', 'Liza Montero Villanueva', 1000, 'gcash', 'Building Fund', '2026-09-14', true, 'online'],
    ['seed_don_3', 'user', 'Roberto Cruz Villanueva', 300, 'maya', 'Mass Intention', '2026-10-04', false, 'online'],
    ['seed_don_4', 'finance', 'Antonio Lagura Ompad', 5000, 'cash', 'Church Maintenance', '2026-08-23', true, 'manual_cash'],
    ['seed_don_5', 'finance', 'Leonardo Sy Cabahug', 2000, 'cash', 'Parish Relief Fund', '2026-09-06', true, 'manual_cash'],
    ['seed_don_6', 'finance', 'Anonymous', 1500, 'cash', 'Tithes / General Fund', '2026-09-20', true, 'manual_cash'],
    ['seed_don_7', 'finance', 'Ernesto Lim Dela Peña', 250, 'cash', 'Youth Ministry', '2026-09-27', false, 'manual_cash'],
    ['seed_don_8', 'finance', 'Gloria Pacana Ompad', 3000, 'gcash', 'Scholarship Program', '2026-10-03', false, 'online'],
    ['seed_don_9', 'finance', 'Rhea Ladera Tagalog', 200, 'cash', 'Mass Intention', '2026-10-05', false, 'manual_cash'],
    ['seed_don_10', 'finance', 'Carlo Reyes Sarmiento', 800, 'gotyme', 'Community Outreach', '2026-08-30', true, 'online'],
  ];
  for (const [id, who, name, amt, method, type, date, rec, source] of DON) {
    const online = source === 'online'; const t = D(date); const anon = name === 'Anonymous';
    await put('donations', id, { amount: amt, method, campaign: type, donation_type: type, payment_method: method, payment_channel: { gcash: 'GCash', maya: 'Maya', gotyme: 'GoTyme', cash: 'Cash' }[method], donor_name: anon ? null : name, donor_email: who === 'user' ? EMAILS.user : null, donor_phone: online ? '0917' + id.slice(-1).padStart(7, '3') : null, anonymous: anon, donor_id: U[who], reconciled: rec, online, source, amount_pending: false, status: online ? (rec ? 'verified' : 'pending_verification') : 'recorded', qr_transfer_confirmed: online, created_at: t, updated_at: t, finance_notified: true });
  }
  const FEES = [
    ['seed_fee_1', 'Liza Montero Villanueva', 'Baptism', 150, 'gcash', '2026-09-10'],
    ['seed_fee_2', 'Teresita Gomez Dela Peña', 'Confirmation', 150, 'cash', '2026-09-16'],
    ['seed_fee_3', 'Joanna Abella Sarmiento', 'Baptism', 150, 'cash', '2026-09-30'],
    ['seed_fee_4', 'Liza Montero Villanueva', 'Confirmation', 150, 'gcash', '2026-10-03'],
    ['seed_fee_5', 'Rogelio Ramos Bacalso', 'Death', 150, 'cash', '2026-10-06'],
    ['seed_fee_6', 'Antonio Lagura Ompad', 'Marriage', 300, 'cash', '2026-08-19'],
  ];
  for (const [id, payer, cert, amt, method, date] of FEES) {
    await put('donations', id, { amount: amt, method, campaign: 'certificate', certificate_type: cert, donor_name: payer, anonymous: false, donor_id: U.finance, reconciled: true, online: false, created_at: D(date) });
  }

  // announcements and events
  const ANN = [
    ['seed_ann_1', 'Fiesta of Our Lady of the Holy Rosary', 'Join us in celebrating our patroness. Novena Masses run nightly from September 28 to October 6, followed by the Fiesta Mass on October 7 at 9:00 AM and a solemn procession at 4:00 PM.', '2026-10-07T09:00:00+08:00', 'Holy Rosary Parish Church', true, 'general'],
    ['seed_ann_2', 'October: Month of the Holy Rosary', 'Families are invited to pray the Rosary together every evening this October. Rosary booklets are available at the parish office.', '2026-10-01T18:00:00+08:00', 'Parish Office', false, 'general'],
    ['seed_ann_3', 'All Saints and All Souls Day Mass Schedule', 'Masses will be celebrated at the Oroquieta City Catholic Cemetery chapel on November 1 at 6:00 AM and 4:00 PM, and on November 2 at 6:00 AM. Names for the Book of the Dead may be submitted at the parish office until October 30.', '2026-11-01T06:00:00+08:00', 'Oroquieta City Catholic Cemetery', true, 'general'],
    ['seed_ann_4', 'Catechism Registration for First Holy Communion', 'Registration for the 2027 First Holy Communion class is open until October 31. Bring a copy of the child\'s baptismal certificate.', '2026-10-31T17:00:00+08:00', 'Parish Office', false, 'general'],
    ['seed_ann_5', 'Bloodletting Drive with the Red Cross', 'The Parish Youth Ministry and the Philippine Red Cross invite donors aged 16 to 65 to the parish hall. Please eat a light meal before donating.', '2026-10-17T08:00:00+08:00', 'Parish Hall', false, 'general'],
    ['seed_ann_6', 'Marriage Banns', 'Anyone who knows of an impediment to this marriage is asked to inform the parish priest.', '2026-10-24T15:00:00+08:00', 'Holy Rosary Parish Church', false, 'marriage', 'Mark Anthony Galarrita', 'Jenelyn Pabualan'],
  ];
  for (const [id, title, desc, when, loc, pinned, type, p1, p2] of ANN) {
    await put('announcements', id, { title, description: desc, imageUrl: null, imageStoragePath: null, imageUrl2: null, imageStoragePath2: null, attachmentUrl: null, attachmentStoragePath: null, person1Name: p1 || null, person2Name: p2 || null, eventDateTime: D(when), location: loc, status: 'active', pinned, createdByUid: U.admin, createdAt: new Date(), updatedAt: new Date(), views: 0, announcementType: type });
  }
  const EV = [
    ['seed_evt_1', 'Sunday Masses', 'Masses at 6:00 AM, 8:00 AM, 10:00 AM, and 5:00 PM.', 'recurring', null, 'weekly', ['Sunday'], '06:00', '18:00'],
    ['seed_evt_2', 'Weekday Morning Mass', 'Daily Mass from Monday to Saturday.', 'recurring', null, 'weekly', ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'], '06:00', '06:45'],
    ['seed_evt_3', 'First Friday Holy Hour', 'Adoration of the Blessed Sacrament before the First Friday Mass.', 'recurring', null, 'monthly', ['Friday'], '17:00', '18:00'],
    ['seed_evt_4', 'Parish Youth Ministry Assembly', 'General assembly and election of youth ministry officers.', 'one-time', '2026-10-18T13:00:00+08:00', null, null, null, null],
    ['seed_evt_5', 'Pre-Cana Seminar', 'Required seminar for couples preparing for marriage. Please register at the parish office.', 'one-time', '2026-10-25T08:00:00+08:00', null, null, null, null],
  ];
  for (const [id, title, desc, type, when, pat, days, t1, t2] of EV) {
    await put('events', id, { title, description: desc, imageUrl: null, imageStoragePath: null, location: 'Holy Rosary Parish Church', eventType: type, eventDateTime: when ? D(when) : null, eventEndDateTime: when ? new Date(D(when).getTime() + 3 * 3600e3) : null, recurrencePattern: pat, recurrenceDays: days, recurrenceTime: t1, recurrenceEndTime: t2, status: 'active', pinned: false, createdByUid: U.admin, createdAt: new Date(), updatedAt: new Date() });
  }

  // notifications (one per role audience, plus the parishioner)
  const NOTE = [
    ['seed_ntf_1', { user_id: U.user }, 'Request approved', 'Your Confirmation certificate request for Andrea Montero Villanueva is now: approved.', 'request_status', '/user/requests'],
    ['seed_ntf_2', { user_id: U.user }, 'Request completed', 'Your Baptism certificate request for Miguel Montero Villanueva is now: completed.', 'request_status', '/user/requests'],
    ['seed_ntf_3', { audience: ['admin', 'staff'] }, 'New certificate request', 'Roberto Cruz Villanueva requested a Marriage certificate.', 'new_request', '/staff/requests'],
    ['seed_ntf_4', { audience: ['admin', 'staff'] }, 'New certificate request', 'Rogelio Ramos Bacalso requested a Death certificate.', 'new_request', '/staff/requests'],
    ['seed_ntf_5', { audience: ['finance', 'admin'] }, 'New online donation', 'Roberto Cruz Villanueva donated ₱300.00 via Maya (Mass Intention).', 'donation', '/finance/donations'],
    ['seed_ntf_6', { audience: ['finance', 'admin'] }, 'New online donation', 'Gloria Pacana Ompad donated ₱3,000.00 via GCash (Scholarship Program).', 'donation', '/finance/donations'],
  ];
  let k = 0;
  for (const [id, who, title, body, type, route] of NOTE) {
    await put('notifications', id, { title, body, ...who, type, route, read: false, archived: false, created_at: new Date(Date.now() - (k++) * 3600e3), created_by_uid: 'system' });
  }

  // audit trail entries for the seeded work
  const AUD = [
    ['seed_aud_1', 'staff', 'record_create', 'Created marriage record "Dennis Uy Quijano & Kristine Sabado" (ID: seed_mar_quijano)'],
    ['seed_aud_2', 'staff', 'request_status_change', 'Changed request seed_req_4 status from pending to ready'],
    ['seed_aud_3', 'admin', 'record_update', 'Updated baptism record "Miguel Montero Villanueva" (ID: seed_bap_miguel)'],
  ];
  for (const [id, who, action, details] of AUD) {
    await put('audit_logs', id, { action, details, user_id: U[who], user_email: EMAILS[who], user_name: who === 'admin' ? 'Administrator' : 'Staff', user_role: who, new_values: null, timestamp: new Date(), created_at: new Date() });
  }
  console.log('SEEDED', n, 'documents');
}

async function clean() {
  const cols = ['settings', 'baptism_records', 'confirmation_records', 'marriage_records', 'funeral_records', 'good_moral_records', 'no_record_records', 'households', 'household_members', 'requests', 'donations', 'announcements', 'events', 'notifications', 'audit_logs'];
  let n = 0;
  for (const c of cols) for (const d of await f.list(c)) if (d.seed_batch === BATCH) { await f.del(c, d.id); n++; }
  console.log('REMOVED', n, 'seeded documents');
}

(process.argv.includes('--clean') ? clean() : seed()).catch((e) => { console.error('FAILED', e.message); process.exit(1); });
