const crypto = require('node:crypto');
const fs = require('node:fs');
const config = require('./config');

const TABLES_IN_ORDER = [
  { table: 'users', docKey: (r) => String(r.id) },
  { table: 'user_meal_preferences', docKey: (r) => `${r.user_id}_${r.meal_type_int}` },
  { table: 'refresh_tokens', docKey: (r) => String(r.id) },
  { table: 'custom_foods', docKey: (r) => String(r.id) },
  { table: 'food_logs', docKey: (r) => String(r.id) },
  { table: 'my_meals', docKey: (r) => String(r.id) },
  { table: 'workout_logs', docKey: (r) => String(r.id) },
  { table: 'water_logs', docKey: (r) => `${r.user_id}_${r.diary_date}` },
  { table: 'weight_logs', docKey: (r) => `${r.user_id}_${r.diary_date}` },
  { table: 'sleep_logs', docKey: (r) => `${r.user_id}_${r.diary_date}` },
  { table: 'steps_logs', docKey: (r) => `${r.user_id}_${r.diary_date}` },
  { table: 'fasting_sessions', docKey: (r) => String(r.id) },
  { table: 'progress_photos', docKey: (r) => String(r.id) },
  { table: 'global_foods_cache', docKey: (r) => String(r.fdc_id) },
  { table: 'food_requests', docKey: (r) => String(r.id) },
];

const TABLE_MAP = new Map(TABLES_IN_ORDER.map((t) => [t.table, t]));

function parseServiceAccount() {
  const raw = String(config.firebaseServiceAccountJson || '').trim();
  const filePath = String(process.env.GOOGLE_APPLICATION_CREDENTIALS || '').trim();
  let jsonStr = '';

  if (raw) {
    if (raw.startsWith('{')) {
      jsonStr = raw;
    } else {
      try {
        jsonStr = Buffer.from(raw, 'base64').toString('utf8');
      } catch (_) {
        jsonStr = raw;
      }
    }
  } else if (filePath && fs.existsSync(filePath)) {
    jsonStr = fs.readFileSync(filePath, 'utf8');
  }

  if (!jsonStr) return null;
  try {
    const parsed = JSON.parse(jsonStr);
    if (!parsed.project_id || !parsed.client_email || !parsed.private_key) {
      return null;
    }
    return {
      ...parsed,
      private_key: String(parsed.private_key).replace(/\\n/g, '\n'),
    };
  } catch (err) {
    console.warn('[firestoreSync] Invalid service account JSON:', err.message);
    return null;
  }
}

function base64Url(input) {
  return Buffer.from(input)
    .toString('base64')
    .replace(/=/g, '')
    .replace(/\+/g, '-')
    .replace(/\//g, '_');
}

function toFsValue(val) {
  if (val === null || val === undefined) return { nullValue: null };
  if (typeof val === 'boolean') return { booleanValue: val };
  if (typeof val === 'number') {
    if (!Number.isFinite(val)) return { nullValue: null };
    return Number.isInteger(val) ? { integerValue: String(val) } : { doubleValue: val };
  }
  if (typeof val === 'bigint') return { integerValue: val.toString() };
  if (Array.isArray(val)) return { arrayValue: { values: val.map(toFsValue) } };
  if (typeof val === 'object') {
    const fields = {};
    for (const [k, v] of Object.entries(val)) {
      fields[k] = toFsValue(v);
    }
    return { mapValue: { fields } };
  }
  return { stringValue: String(val) };
}

function fromFsValue(v) {
  if (!v || typeof v !== 'object') return null;
  if ('nullValue' in v) return null;
  if ('booleanValue' in v) return Boolean(v.booleanValue);
  if ('integerValue' in v) return Number(v.integerValue);
  if ('doubleValue' in v) return Number(v.doubleValue);
  if ('stringValue' in v) return String(v.stringValue);
  if ('timestampValue' in v) return String(v.timestampValue);
  if ('arrayValue' in v) return (v.arrayValue?.values || []).map(fromFsValue);
  if ('mapValue' in v) {
    const out = {};
    for (const [k, val] of Object.entries(v.mapValue?.fields || {})) {
      out[k] = fromFsValue(val);
    }
    return out;
  }
  return null;
}

function rowToFsFields(row) {
  const fields = {};
  for (const [k, v] of Object.entries(row || {})) {
    fields[k] = toFsValue(v);
  }
  return fields;
}

function fsDocToRow(doc) {
  const row = {};
  for (const [k, v] of Object.entries(doc?.fields || {})) {
    row[k] = fromFsValue(v);
  }
  return row;
}

function createFirestoreSync({
  appDb,
  credentials = parseServiceAccount(),
  fetchImpl = globalThis.fetch,
  collectionPrefix = config.firestorePrefix,
  databaseId = config.firebaseDatabaseId,
} = {}) {
  let creds = credentials;
  let cachedToken = null;
  let cachedTokenExpMs = 0;
  let hydrated = false;
  let hydratingPromise = null;
  let lastSyncError = null;
  let lastHydratedAt = null;
  let hydratedCounts = {};

  function isEnabled() {
    return Boolean(creds && creds.project_id && creds.client_email && creds.private_key);
  }

  function reloadCredentialsFromConfig() {
    creds = parseServiceAccount();
    cachedToken = null;
    cachedTokenExpMs = 0;
  }

  function getDocBaseUrl() {
    const db = encodeURIComponent(databaseId || '(default)');
    return `https://firestore.googleapis.com/v1/projects/${encodeURIComponent(creds.project_id)}/databases/${db}/documents`;
  }

  async function getAccessToken() {
    if (!isEnabled()) return null;
    if (cachedToken && Date.now() < cachedTokenExpMs - 60_000) {
      return cachedToken;
    }

    const now = Math.floor(Date.now() / 1000);
    const header = base64Url(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
    const payload = base64Url(
      JSON.stringify({
        iss: creds.client_email,
        scope: 'https://www.googleapis.com/auth/datastore',
        aud: 'https://oauth2.googleapis.com/token',
        iat: now,
        exp: now + 3600,
      })
    );
    const unsigned = `${header}.${payload}`;
    const signer = crypto.createSign('RSA-SHA256');
    signer.update(unsigned);
    signer.end();
    const signature = signer
      .sign(creds.private_key, 'base64')
      .replace(/=/g, '')
      .replace(/\+/g, '-')
      .replace(/\//g, '_');

    const res = await fetchImpl('https://oauth2.googleapis.com/token', {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: `grant_type=${encodeURIComponent('urn:ietf:params:oauth:grant-type:jwt-bearer')}&assertion=${encodeURIComponent(`${unsigned}.${signature}`)}`,
    });

    const data = await res.json().catch(() => ({}));
    if (!res.ok || !data.access_token) {
      throw new Error(`OAuth token error (${res.status}): ${data.error_description || data.error || 'unknown'}`);
    }
    cachedToken = data.access_token;
    cachedTokenExpMs = Date.now() + Number(data.expires_in || 3600) * 1000;
    return cachedToken;
  }

  async function listCollectionDocs(collectionName) {
    const token = await getAccessToken();
    const docs = [];
    let pageToken = '';
    while (true) {
      const qs = new URLSearchParams({ pageSize: '300' });
      if (pageToken) qs.set('pageToken', pageToken);
      const url = `${getDocBaseUrl()}/${encodeURIComponent(collectionName)}?${qs.toString()}`;
      const res = await fetchImpl(url, {
        headers: { Authorization: `Bearer ${token}` },
      });
      if (res.status === 404) break;
      const body = await res.json().catch(() => ({}));
      if (!res.ok) {
        throw new Error(`Firestore list ${collectionName} failed (${res.status}): ${body?.error?.message || res.statusText}`);
      }
      if (Array.isArray(body.documents)) {
        docs.push(...body.documents);
      }
      if (!body.nextPageToken) break;
      pageToken = body.nextPageToken;
    }
    return docs;
  }

  async function upsertDoc(table, row) {
    if (!isEnabled() || !row) return false;
    const spec = TABLE_MAP.get(table);
    if (!spec) return false;
    const docId = spec.docKey(row);
    const collectionName = `${collectionPrefix}${table}`;
    const fields = rowToFsFields(row);
    const payloadStr = JSON.stringify({ fields });
    if (Buffer.byteLength(payloadStr, 'utf8') > 950_000) {
      lastSyncError = `Skipped ${collectionName}/${docId}: document exceeds 950KB Firestore safety limit`;
      console.warn('[firestoreSync]', lastSyncError);
      return false;
    }

    try {
      const token = await getAccessToken();
      const url = `${getDocBaseUrl()}/${encodeURIComponent(collectionName)}/${encodeURIComponent(docId)}`;
      const res = await fetchImpl(url, {
        method: 'PATCH',
        headers: {
          Authorization: `Bearer ${token}`,
          'Content-Type': 'application/json',
        },
        body: payloadStr,
      });
      if (!res.ok) {
        const errBody = await res.text().catch(() => '');
        throw new Error(`PATCH ${collectionName}/${docId} failed (${res.status}): ${errBody}`);
      }
      lastSyncError = null;
      return true;
    } catch (err) {
      lastSyncError = err.message;
      console.warn('[firestoreSync]', err.message);
      return false;
    }
  }

  async function deleteDoc(table, docId) {
    if (!isEnabled() || docId == null) return false;
    const collectionName = `${collectionPrefix}${table}`;
    try {
      const token = await getAccessToken();
      const url = `${getDocBaseUrl()}/${encodeURIComponent(collectionName)}/${encodeURIComponent(String(docId))}`;
      const res = await fetchImpl(url, {
        method: 'DELETE',
        headers: { Authorization: `Bearer ${token}` },
      });
      if (!res.ok && res.status !== 404) {
        const errBody = await res.text().catch(() => '');
        throw new Error(`DELETE ${collectionName}/${docId} failed (${res.status}): ${errBody}`);
      }
      lastSyncError = null;
      return true;
    } catch (err) {
      lastSyncError = err.message;
      console.warn('[firestoreSync]', err.message);
      return false;
    }
  }

  async function hydrateFromFirestore() {
    if (!isEnabled() || !appDb) {
      hydrated = true;
      return { enabled: false, hydrated: true, counts: {} };
    }

    const counts = {};
    appDb.exec('PRAGMA foreign_keys = OFF;');
    try {
      for (const { table } of TABLES_IN_ORDER) {
        const collectionName = `${collectionPrefix}${table}`;
        const docs = await listCollectionDocs(collectionName);
        counts[table] = docs.length;
        if (docs.length === 0) continue;

        const validCols = appDb
          .prepare(`PRAGMA table_info(${table})`)
          .all()
          .map((c) => c.name);
        if (validCols.length === 0) continue;

        const validColSet = new Set(validCols);
        for (const doc of docs) {
          const rawRow = fsDocToRow(doc);
          const cols = Object.keys(rawRow).filter((k) => validColSet.has(k));
          if (cols.length === 0) continue;
          const placeholders = cols.map(() => '?').join(', ');
          const sql = `INSERT OR REPLACE INTO ${table} (${cols.join(', ')}) VALUES (${placeholders})`;
          appDb.prepare(sql).run(...cols.map((c) => rawRow[c]));
        }
      }
      hydrated = true;
      lastHydratedAt = new Date().toISOString();
      hydratedCounts = counts;
      lastSyncError = null;
      return { enabled: true, hydrated: true, counts };
    } catch (err) {
      lastSyncError = err.message;
      console.error('[firestoreSync] Hydration failed:', err.message);
      hydrated = true;
      return { enabled: true, hydrated: false, error: err.message, counts };
    } finally {
      appDb.exec('PRAGMA foreign_keys = ON;');
    }
  }

  async function ensureHydrated() {
    if (hydrated) return;
    if (!hydratingPromise) {
      hydratingPromise = hydrateFromFirestore().finally(() => {
        hydratingPromise = null;
      });
    }
    await hydratingPromise;
  }

  async function backfillAllToFirestore() {
    if (!isEnabled() || !appDb) return { enabled: false, uploaded: {} };
    const uploaded = {};
    for (const { table } of TABLES_IN_ORDER) {
      const rows = appDb.prepare(`SELECT * FROM ${table}`).all();
      let okCount = 0;
      for (const row of rows) {
        if (await upsertDoc(table, row)) okCount += 1;
      }
      uploaded[table] = okCount;
    }
    return { enabled: true, uploaded };
  }

  function getStatus() {
    return {
      enabled: isEnabled(),
      project_id: creds?.project_id || null,
      database_id: databaseId || '(default)',
      collection_prefix: collectionPrefix,
      hydrated,
      last_hydrated_at: lastHydratedAt,
      hydrated_counts: hydratedCounts,
      last_error: lastSyncError,
    };
  }

  return {
    isEnabled,
    reloadCredentialsFromConfig,
    ensureHydrated,
    hydrateFromFirestore,
    upsertDoc,
    deleteDoc,
    backfillAllToFirestore,
    getStatus,
    // exported helpers for tests
    _internals: { toFsValue, fromFsValue, rowToFsFields, fsDocToRow },
  };
}

module.exports = {
  createFirestoreSync,
  TABLES_IN_ORDER,
};
