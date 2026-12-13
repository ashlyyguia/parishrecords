// In-memory stand-in for the slice of the Firestore Admin API the backup
// code uses. Documents are stored by full path, e.g. "users/u1" or
// "households/h1/members/m1".

class FakeSnap {
  constructor(db, path, data) {
    this.ref = new FakeDoc(db, path);
    this.id = this.ref.id;
    this.exists = data !== undefined;
    this._data = data;
  }

  data() { return this._data; }
}

class FakeDoc {
  constructor(db, path) {
    this.db = db;
    this.path = path;
    this.id = path.split('/').pop();
  }

  async get() { return new FakeSnap(this.db, this.path, this.db.docs.get(this.path)); }

  setSync(data, opts) {
    const prev = opts && opts.merge ? (this.db.docs.get(this.path) || {}) : {};
    this.db.docs.set(this.path, { ...prev, ...data });
  }

  async set(data, opts) { this.setSync(data, opts); }

  async listCollections() { return this.db.childCollections(this.path); }
}

class FakeCollection {
  constructor(db, path) {
    this.db = db;
    this.path = path;
    this.id = path.split('/').pop();
  }

  doc(id) { return new FakeDoc(this.db, `${this.path}/${id}`); }

  async add(data) {
    const id = `auto${this.db.docs.size + 1}`;
    this.db.docs.set(`${this.path}/${id}`, data);
    this.db.added.push({ path: this.path, data });
    return this.doc(id);
  }

  async get() {
    const docs = [];
    for (const [p, d] of this.db.docs) {
      if (!p.startsWith(`${this.path}/`)) continue;
      if (p.slice(this.path.length + 1).includes('/')) continue;
      docs.push(new FakeSnap(this.db, p, d));
    }
    docs.sort((a, b) => a.id.localeCompare(b.id));
    return { docs, size: docs.length };
  }
}

class FakeFirestore {
  constructor(initial = {}) {
    this.docs = new Map(Object.entries(initial));
    this.commits = [];
    this.added = [];
  }

  collection(path) { return new FakeCollection(this, path); }

  doc(path) { return new FakeDoc(this, path); }

  async listCollections() { return this.childCollections(''); }

  childCollections(prefix) {
    const ids = new Set();
    for (const p of this.docs.keys()) {
      if (prefix && !p.startsWith(`${prefix}/`)) continue;
      const parts = (prefix ? p.slice(prefix.length + 1) : p).split('/');
      if (parts.length >= 2) ids.add(parts[0]);
    }
    return [...ids].sort().map((id) => new FakeCollection(this, prefix ? `${prefix}/${id}` : id));
  }

  batch() {
    const ops = [];
    return {
      set: (ref, data) => { ops.push({ path: ref.path, data }); },
      commit: async () => {
        for (const op of ops) this.docs.set(op.path, op.data);
        this.commits.push(ops.length);
      },
    };
  }

  async runTransaction(fn) {
    return fn({ get: (ref) => ref.get(), set: (ref, data, opts) => ref.setSync(data, opts) });
  }
}

module.exports = { FakeFirestore };
