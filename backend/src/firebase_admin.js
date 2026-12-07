const admin = require('firebase-admin');
const fs = require('fs');
const path = require('path');

let initialized = false;

function resolveProjectId(serviceAccount) {
  if (serviceAccount && serviceAccount.project_id) return serviceAccount.project_id;
  return (
    process.env.FIREBASE_PROJECT_ID ||
    process.env.GCLOUD_PROJECT ||
    process.env.GOOGLE_CLOUD_PROJECT ||
    null
  );
}

function loadServiceAccountFromEnv() {
  const serviceAccountJson = process.env.FIREBASE_SERVICE_ACCOUNT_JSON;
  if (serviceAccountJson) {
    return JSON.parse(serviceAccountJson);
  }

  // Explicit path, e.g. GOOGLE_APPLICATION_CREDENTIALS=E:/keys/holyparish.json
  const explicitPath =
    process.env.FIREBASE_SERVICE_ACCOUNT_PATH ||
    process.env.GOOGLE_APPLICATION_CREDENTIALS;

  // A key downloaded from Firebase console > Project settings > Service
  // accounts is named "<project>-firebase-adminsdk-<id>.json" (gitignored).
  // Pick one up from the project root or backend/ so local dev only needs
  // the file dropped in place.
  const findAdminSdkKeys = (dir) => {
    try {
      return fs
        .readdirSync(dir)
        .filter((f) => /firebase-adminsdk.*\.json$/i.test(f))
        .map((f) => path.join(dir, f));
    } catch (_) {
      return [];
    }
  };

  const serviceAccountPaths = [
    ...(explicitPath ? [path.resolve(explicitPath)] : []),
    ...findAdminSdkKeys(path.join(__dirname, '..', '..')),
    ...findAdminSdkKeys(path.join(__dirname, '..')),
    path.join(__dirname, '../serviceAccountKey.json'),
    path.join(process.cwd(), 'serviceAccountKey.json'),
  ];

  let serviceAccount = null;
  let usedPath = null;

  for (const servicePath of serviceAccountPaths) {
    try {
      if (fs.existsSync(servicePath)) {
        serviceAccount = require(servicePath);
        usedPath = servicePath;
        console.log('Firebase Admin initialized with service account from:', servicePath);
        break;
      }
    } catch (e) {
      // Try next path
    }
  }

  return serviceAccount;
}

function init() {
  if (initialized) return;

  const serviceAccount = loadServiceAccountFromEnv();
  const projectId = resolveProjectId(serviceAccount);

  if (serviceAccount) {
    admin.initializeApp({
      credential: admin.credential.cert(serviceAccount),
      projectId: projectId || undefined,
    });
  } else {
    // Try to initialize without service account (uses Application Default Credentials)
    console.warn(
      'Firebase Admin: no service account found. Admin actions (creating ' +
        'users, changing roles) will fail outside Google Cloud. Set ' +
        'FIREBASE_SERVICE_ACCOUNT_JSON in backend/.env, or put the key from ' +
        'Firebase console > Project settings > Service accounts > Generate ' +
        'new private key in the project root.',
    );
    admin.initializeApp({
      projectId: projectId || 'holyparish',
    });
  }

  initialized = true;
}

function getAdmin() {
  try {
    // Check if Firebase Admin is already initialized
    init();
    return admin;
  } catch (error) {
    console.error('Failed to initialize Firebase Admin:', error);
    throw error;
  }
}

module.exports = {
  getAdmin,
};
