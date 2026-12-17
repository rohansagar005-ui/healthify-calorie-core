const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const http = require('node:http');

const tmpDb = path.join(os.tmpdir(), `healthify_test_${Date.now()}.db`);
process.env.APP_DB_PATH = tmpDb;
process.env.NODE_ENV = 'test';

const app = require('../src/app');

let server;
let baseUrl;
let accessToken;
let refreshToken;

async function req(method, urlPath, body, token = null) {
  const headers = { 'Content-Type': 'application/json' };
  if (token) headers.Authorization = `Bearer ${token}`;
  const res = await fetch(`${baseUrl}${urlPath}`, {
    method,
    headers,
    body: body ? JSON.stringify(body) : undefined,
  });
  const data = await res.json();
  return { status: res.status, data };
}

test.before(async () => {
  server = http.createServer(app);
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const addr = server.address();
  baseUrl = `http://127.0.0.1:${addr.port}`;
});

test.after(async () => {
  await new Promise((resolve) => server.close(resolve));
  for (const ext of ['', '-wal', '-shm']) {
    if (fs.existsSync(`${tmpDb}${ext}`)) {
      try { fs.unlinkSync(`${tmpDb}${ext}`); } catch (_) {}
    }
  }
});

test('health endpoint works', async () => {
  const res = await req('GET', '/health');
  assert.equal(res.status, 200);
  assert.equal(res.data.ok, true);
});

test('signup, login, profile update, OTP, and token refresh', async () => {
  const signup = await req('POST', '/api/v1/auth/signup', {
    name: 'Aarav Test',
    email: 'aarav@example.com',
    password: 'password123',
    gender: 'male',
    age: 26,
    height_cm: 175,
    weight_kg: 72,
    activity_level: 'moderate',
    goal_type: 'lose',
  });
  assert.equal(signup.status, 201);
  assert.ok(signup.data.access_token);
  assert.ok(signup.data.refresh_token);
  assert.equal(signup.data.user.email, 'aarav@example.com');
  assert.equal(signup.data.user.onboarding_completed, false);
  assert.equal(signup.data.user.meal_budgets.length, 5);

  const login = await req('POST', '/api/v1/auth/login', {
    identifier: 'aarav@example.com',
    password: 'password123',
  });
  assert.equal(login.status, 200);
  accessToken = login.data.access_token;
  refreshToken = login.data.refresh_token;

  const onboardRes = await req(
    'PUT',
    '/api/v1/auth/profile',
    {
      name: 'Aarav Test',
      gender: 'male',
      age: 26,
      height_cm: 175,
      weight_kg: 72,
      target_weight_kg: 66,
      activity_level: 'moderate',
      goal_type: 'lose',
    },
    accessToken
  );
  assert.equal(onboardRes.status, 200);
  assert.equal(onboardRes.data.user.onboarding_completed, true);
  assert.equal(onboardRes.data.user.target_weight_kg, 66);

  const refreshed = await req('POST', '/api/v1/auth/refresh', {
    refresh_token: refreshToken,
  });
  assert.equal(refreshed.status, 200);
  assert.ok(refreshed.data.access_token);
  accessToken = refreshed.data.access_token;

  const otpSend = await req('POST', '/api/v1/auth/otp/send', {
    identifier: 'otpuser@example.com',
  });
  assert.equal(otpSend.status, 200);
  assert.ok(otpSend.data.dev_otp);

  const otpVerify = await req('POST', '/api/v1/auth/otp/verify', {
    identifier: 'otpuser@example.com',
    code: otpSend.data.dev_otp,
    name: 'OTP User',
  });
  assert.equal(otpVerify.status, 200);
  assert.equal(otpVerify.data.user.email, 'otpuser@example.com');
});

test('food search and HealthifyMe calorie/macro calculation', async () => {
  const search = await req('GET', '/api/v1/foods/search?q=Parantha&meal_type=B', null, accessToken);
  assert.equal(search.status, 200);
  assert.ok(search.data.items.length > 0);
  const parantha = search.data.items.find((f) => f.food_id === 21);
  assert.ok(parantha);
  assert.ok(parantha.measures.length > 0);

  // Parantha (food_id=21): 277.4 kcal/100g, paratha measure = 50g -> 2 parathas = 277.4 kcal
  const parathaMeasure = parantha.measures.find((m) => m.measure_name === 'paratha');
  assert.ok(parathaMeasure);
  const calc = await req(
    'POST',
    '/api/v1/foods/calculate',
    {
      food_id: 21,
      measure_id: parathaMeasure.measure_id,
      quantity: 2,
    },
    accessToken
  );
  assert.equal(calc.status, 200);
  assert.equal(calc.data.calories, 277.4);
  assert.equal(calc.data.totalGrams, 100);
  assert.ok(calc.data.pfcf.balance.carbs);
  assert.ok(calc.data.micros);
  assert.ok(calc.data.micros.iron > 0);
  assert.ok(calc.data.micro_targets.calcium === 1000);

  const snapRes = await req(
    'POST',
    '/api/v1/foods/snap-analyze',
    {
      filename: 'parantha_plate.jpg',
      hint: 'Parantha',
      image_base64: Buffer.from('fake-jpeg-data').toString('base64'),
    },
    accessToken
  );
  assert.equal(snapRes.status, 200);
  assert.equal(snapRes.data.mode, 'local_smart_match');
  assert.ok(snapRes.data.items.some((i) => i.food_id === 21));
});

test('custom food, daily food log CRUD, and history', async () => {
  const custom = await req(
    'POST',
    '/api/v1/foods/custom',
    {
      food_name: 'Homemade Protein Shake',
      calories_per_100g: 120,
      protein_per_100g: 20,
      carbs_per_100g: 6,
      fats_per_100g: 1.5,
      fibre_per_100g: 1,
      measure_name: 'scoop_ml',
      measure_weight: 250,
    },
    accessToken
  );
  assert.equal(custom.status, 201);
  const customId = custom.data.food.food_id;

  const today = new Date().toISOString().slice(0, 10);
  const logRes = await req(
    'POST',
    '/api/v1/foodlog',
    {
      diary_date: today,
      meal_type: 'B',
      food_id: customId,
      is_custom_food: true,
      quantity: 1,
    },
    accessToken
  );
  assert.equal(logRes.status, 201);
  assert.equal(logRes.data.entry.calories, 300); // 120 * 250 / 100

  const daily = await req('GET', `/api/v1/foodlog/daily?date=${today}`, null, accessToken);
  assert.equal(daily.status, 200);
  assert.equal(daily.data.consumed.calories, 300);
  assert.equal(daily.data.meals[0].entries.length, 1);

  // Empty search prioritizes recently logged foods first
  const recentSearch = await req('GET', '/api/v1/foods/search?q=', null, accessToken);
  assert.equal(recentSearch.status, 200);
  assert.ok(recentSearch.data.recent_count >= 1);
  assert.equal(recentSearch.data.items[0].food_id, customId);
  assert.equal(recentSearch.data.items[0].is_custom_food, true);

  const updated = await req(
    'PATCH',
    `/api/v1/foodlog/${logRes.data.entry.id}`,
    { quantity: 1.5 },
    accessToken
  );
  assert.equal(updated.status, 200);
  assert.equal(updated.data.entry.calories, 450);

  const del = await req('DELETE', `/api/v1/foodlog/${logRes.data.entry.id}`, null, accessToken);
  assert.equal(del.status, 200);
});

test('workouts, saved meals, water, weight, sleep, steps, and fasting trackers', async () => {
  const today = new Date().toISOString().slice(0, 10);

  // Workouts search & calculate & log
  const wSearch = await req('GET', '/api/v1/workouts/search?q=Jogging', null, accessToken);
  assert.equal(wSearch.status, 200);
  assert.ok(wSearch.data.items.length > 0);
  const jog = wSearch.data.items[0];

  const wCalc = await req(
    'POST',
    '/api/v1/workouts/calculate',
    { workout_id: jog.id, duration_mins: 30, distance_km: 4.5 },
    accessToken
  );
  assert.equal(wCalc.status, 200);
  assert.ok(wCalc.data.calories_burned > 50);

  const wLog = await req(
    'POST',
    '/api/v1/workouts/logs',
    { diary_date: today, workout_id: jog.id, duration_mins: 30, distance_km: 4.5 },
    accessToken
  );
  assert.equal(wLog.status, 201);

  const yoga = await req('GET', '/api/v1/workouts/yoga-guidelines', null, accessToken);
  assert.equal(yoga.status, 200);
  assert.ok(yoga.data.items.length > 0);

  // Workout Splits (Push, Pull, Legs, Upper, Down, Full Body, Arms & Core, HIIT, Yoga)
  const splitsRes = await req('GET', '/api/v1/workouts/splits', null, accessToken);
  assert.equal(splitsRes.status, 200);
  assert.deepEqual(
    splitsRes.data.splits.map((s) => s.key),
    ['push', 'pull', 'legs', 'upper', 'down', 'full_body', 'arms_core', 'hiit_burn', 'yoga_mobility']
  );
  for (const s of splitsRes.data.splits) {
    assert.ok(s.exercises.length >= 4);
    assert.ok(s.total_estimated_calories > 50);
  }
  const splitLogRes = await req('POST', '/api/v1/workouts/splits/push/log', { diary_date: today }, accessToken);
  assert.equal(splitLogRes.status, 201);
  assert.equal(splitLogRes.data.logged_count, 4);

  // Saved Meals (my_meals)
  const mealCreate = await req(
    'POST',
    '/api/v1/meals',
    {
      name: 'Parantha Breakfast Combo',
      meal_type: 'B',
      items: [{ food_id: 21, quantity: 2 }],
    },
    accessToken
  );
  assert.equal(mealCreate.status, 201);
  assert.equal(mealCreate.data.meal.total_calories, 277.4);

  const mealLog = await req(
    'POST',
    `/api/v1/meals/${mealCreate.data.meal.id}/log`,
    { diary_date: today, meal_type: 'B' },
    accessToken
  );
  assert.equal(mealLog.status, 201);

  // Water, Weight, Sleep, Steps, Fasting
  const waterRes = await req('POST', '/api/v1/trackers/water', { diary_date: today, delta_ml: 500 }, accessToken);
  assert.equal(waterRes.status, 200);
  assert.equal(waterRes.data.water.amount_ml, 500);

  const weightRes = await req('POST', '/api/v1/trackers/weight', { diary_date: today, weight_kg: 71.2 }, accessToken);
  assert.equal(weightRes.status, 200);
  assert.equal(weightRes.data.current_kg, 71.2);

  const sleepRes = await req('POST', '/api/v1/trackers/sleep', { diary_date: today, duration_hours: 7.5 }, accessToken);
  assert.equal(sleepRes.status, 200);
  assert.equal(sleepRes.data.sleep.duration_hours, 7.5);

  const stepsRes = await req('POST', '/api/v1/trackers/steps', { diary_date: today, steps: 6000 }, accessToken);
  assert.equal(stepsRes.status, 200);
  assert.ok(stepsRes.data.steps.calories_burned > 100);

  const fastStart = await req('POST', '/api/v1/trackers/fasting/start', { plan_name: '16:8', fasting_hours: 16 }, accessToken);
  assert.equal(fastStart.status, 201);
  assert.equal(fastStart.data.session.is_active, 1);

  const fastEnd = await req('POST', '/api/v1/trackers/fasting/end', {}, accessToken);
  assert.equal(fastEnd.status, 200);
  assert.equal(fastEnd.data.session.is_active, 0);

  const trackersDaily = await req('GET', `/api/v1/trackers/daily?date=${today}`, null, accessToken);
  assert.equal(trackersDaily.status, 200);
  assert.equal(trackersDaily.data.water.amount_ml, 500);
  assert.equal(trackersDaily.data.steps.steps, 6000);

  // Daily foodlog reflects burned calories (workout + steps) & net calories
  const dailySummary = await req('GET', `/api/v1/foodlog/daily?date=${today}`, null, accessToken);
  assert.equal(dailySummary.status, 200);
  assert.ok(dailySummary.data.burned.total_calories > 150);
  assert.equal(
    dailySummary.data.net_calories,
    Math.round((dailySummary.data.consumed.calories - dailySummary.data.burned.total_calories) * 100) / 100
  );

  // Tokenized multi-word search ("egg boiled" matches Boiled Egg) + diet plan + progress photos + streaks
  const eggSearch = await req('GET', '/api/v1/foods/search?q=egg%20boiled', null, accessToken);
  assert.equal(eggSearch.status, 200);
  assert.ok(eggSearch.data.items.length > 0);
  assert.ok(eggSearch.data.items.some((f) => /boiled/i.test(f.food_name) && /egg/i.test(f.food_name)));
  assert.ok(eggSearch.data.items[0].food_group);

  const dietPlan = await req('GET', '/api/v1/foods/diet-plan', null, accessToken);
  assert.equal(dietPlan.status, 200);
  assert.equal(dietPlan.data.meals.length, 5);

  const photoRes = await req(
    'POST',
    '/api/v1/trackers/progress-photos',
    {
      diary_date: today,
      image_base64: 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
      weight_kg: 71.2,
      note: 'Day 1 check-in',
    },
    accessToken
  );
  assert.equal(photoRes.status, 201);
  assert.ok(photoRes.data.photo.id);

  const photosList = await req('GET', '/api/v1/trackers/progress-photos', null, accessToken);
  assert.equal(photosList.status, 200);
  assert.equal(photosList.data.photos.length, 1);

  const delPhoto = await req('DELETE', `/api/v1/trackers/progress-photos/${photoRes.data.photo.id}`, null, accessToken);
  assert.equal(delPhoto.status, 200);

  const snapMl = await req(
    'POST',
    '/api/v1/foods/snap-analyze',
    {
      detected_labels: ['Banana', 'Fruit'],
      meal_type: 'B',
    },
    accessToken
  );
  assert.equal(snapMl.status, 200);
  assert.equal(snapMl.data.mode, 'ml_kit_vision');
  assert.ok(snapMl.data.items.some((f) => /banana/i.test(f.food_name)));

  const brandSearch = await req('GET', '/api/v1/foods/search?q=True%20Elements&include_global=true', null, accessToken);
  assert.equal(brandSearch.status, 200);
  assert.ok(brandSearch.data.items.some((f) => /True Elements Rolled Oats/i.test(f.food_name)));
  assert.ok(brandSearch.data.items.some((f) => /True Elements.*Muesli/i.test(f.food_name)));

  // Auto-register a newly introduced packaged barcode food and retrieve it by barcode & search
  const regBarcode = await req(
    'POST',
    '/api/v1/foods/barcode/register',
    {
      barcode: '8909998887771',
      food_name: 'Whole Truth Choco Hazelnut Bar',
      calories_per_100g: 425,
      protein_per_100g: 24,
      carbs_per_100g: 36,
      fats_per_100g: 19,
      fibre_per_100g: 7.5,
      measure_name: 'bar (50g)',
      measure_weight: 50,
    },
    accessToken
  );
  assert.equal(regBarcode.status, 201);
  assert.equal(regBarcode.data.food.barcode, '8909998887771');
  assert.equal(regBarcode.data.food.calories_per_100g, 425);

  const bcLookup = await req('GET', '/api/v1/foods/barcode/8909998887771', null, accessToken);
  assert.equal(bcLookup.status, 200);
  assert.equal(bcLookup.data.needs_nutrition_enrichment, false);
  assert.equal(bcLookup.data.food.food_name, 'Whole Truth Choco Hazelnut Bar');

  const bcSearch = await req('GET', '/api/v1/foods/search?q=Hazelnut%20Bar&include_global=true', null, accessToken);
  assert.equal(bcSearch.status, 200);
  assert.ok(bcSearch.data.items.some((f) => f.food_name === 'Whole Truth Choco Hazelnut Bar'));

  const streaksRes = await req('GET', '/api/v1/trackers/streaks', null, accessToken);
  assert.equal(streaksRes.status, 200);
  assert.ok(Array.isArray(streaksRes.data.badges));
  assert.ok(streaksRes.data.badges.length >= 4);
});

test('admin users inspection endpoint respects ADMIN_SECRET and hides sensitive fields', async () => {
  const prevSecret = process.env.ADMIN_SECRET;
  delete process.env.ADMIN_SECRET;

  const noCfg = await req('GET', '/api/v1/auth/admin/users');
  assert.equal(noCfg.status, 503);

  process.env.ADMIN_SECRET = 'super_secret_admin_test_key';
  const missingHeader = await req('GET', '/api/v1/auth/admin/users');
  assert.equal(missingHeader.status, 401);

  const wrongRes = await fetch(`${baseUrl}/api/v1/auth/admin/users`, {
    headers: { 'x-admin-secret': 'wrong_key' },
  });
  assert.equal(wrongRes.status, 403);

  const okRes = await fetch(`${baseUrl}/api/v1/auth/admin/users`, {
    headers: { 'x-admin-secret': 'super_secret_admin_test_key' },
  });
  assert.equal(okRes.status, 200);
  const listData = await okRes.json();
  assert.ok(listData.count >= 2);
  const aarav = listData.users.find((u) => u.email === 'aarav@example.com');
  assert.ok(aarav);
  assert.equal(aarav.password_hash, undefined);
  assert.ok(aarav.stats.workout_logs_count >= 5);

  const detailRes = await fetch(`${baseUrl}/api/v1/auth/admin/users/${aarav.id}`, {
    headers: { 'x-admin-secret': 'super_secret_admin_test_key' },
  });
  assert.equal(detailRes.status, 200);
  const detailData = await detailRes.json();
  assert.equal(detailData.user.id, aarav.id);
  assert.ok(Array.isArray(detailData.recent.workout_logs));

  if (prevSecret === undefined) delete process.env.ADMIN_SECRET;
  else process.env.ADMIN_SECRET = prevSecret;
});

test('firestoreSync persists mutations and hydrates fresh SQLite database', async () => {
  const crypto = require('node:crypto');
  const { DatabaseSync } = require('node:sqlite');
  const { createFirestoreSync } = require('../src/firestoreSync');

  const { privateKey } = crypto.generateKeyPairSync('rsa', {
    modulusLength: 2048,
    privateKeyEncoding: { type: 'pkcs8', format: 'pem' },
    publicKeyEncoding: { type: 'spki', format: 'pem' },
  });

  const store = new Map(); // collection -> Map<docId, docObj>
  const mockFetch = async (url, opts = {}) => {
    const u = new URL(url);
    if (u.hostname === 'oauth2.googleapis.com') {
      return new Response(JSON.stringify({ access_token: 'mock_token_123', expires_in: 3600 }), {
        status: 200,
        headers: { 'Content-Type': 'application/json' },
      });
    }
    const parts = u.pathname.split('/documents/')[1]?.split('/').map(decodeURIComponent) || [];
    const col = parts[0];
    const docId = parts[1];
    const method = (opts.method || 'GET').toUpperCase();

    if (method === 'PATCH' && col && docId) {
      const body = JSON.parse(opts.body);
      if (!store.has(col)) store.set(col, new Map());
      const doc = { name: `${col}/${docId}`, fields: body.fields };
      store.get(col).set(docId, doc);
      return new Response(JSON.stringify(doc), { status: 200, headers: { 'Content-Type': 'application/json' } });
    }
    if (method === 'GET' && col && !docId) {
      const docs = store.has(col) ? Array.from(store.get(col).values()) : [];
      return new Response(JSON.stringify({ documents: docs }), { status: 200, headers: { 'Content-Type': 'application/json' } });
    }
    if (method === 'DELETE' && col && docId) {
      store.get(col)?.delete(docId);
      return new Response('{}', { status: 200, headers: { 'Content-Type': 'application/json' } });
    }
    return new Response('{}', { status: 404 });
  };

  const creds = {
    project_id: 'demo-proj',
    client_email: 'sa@demo-proj.iam.gserviceaccount.com',
    private_key: privateKey,
  };

  const makeMemDb = () => {
    const db = new DatabaseSync(':memory:');
    db.exec(`
      CREATE TABLE users (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        email TEXT UNIQUE,
        daily_calorie_budget INTEGER NOT NULL DEFAULT 2000
      );
      CREATE TABLE water_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id INTEGER NOT NULL,
        diary_date TEXT NOT NULL,
        amount_ml INTEGER NOT NULL DEFAULT 0,
        goal_ml INTEGER NOT NULL DEFAULT 2500,
        UNIQUE(user_id, diary_date)
      );
    `);
    return db;
  };

  const sourceDb = makeMemDb();
  const fsWriter = createFirestoreSync({
    appDb: sourceDb,
    credentials: creds,
    fetchImpl: mockFetch,
    collectionPrefix: 'test_',
  });
  assert.equal(fsWriter.isEnabled(), true);

  sourceDb.prepare('INSERT INTO users (id, name, email, daily_calorie_budget) VALUES (5, ?, ?, ?)').run(
    'Persisted User',
    'persisted@example.com',
    2150
  );
  sourceDb.prepare('INSERT INTO water_logs (id, user_id, diary_date, amount_ml, goal_ml) VALUES (1, 5, ?, 1250, 2500)').run(
    '2026-12-03'
  );

  assert.equal(await fsWriter.upsertDoc('users', sourceDb.prepare('SELECT * FROM users WHERE id = 5').get()), true);
  assert.equal(
    await fsWriter.upsertDoc('water_logs', sourceDb.prepare('SELECT * FROM water_logs WHERE user_id = 5').get()),
    true
  );

  // Oversized doc safety guard (>950KB)
  assert.equal(
    await fsWriter.upsertDoc('users', { id: 99, name: 'x'.repeat(980_000) }),
    false
  );

  // Hydrate into a brand new empty SQLite DB (simulating Render restart)
  const freshDb = makeMemDb();
  const fsReader = createFirestoreSync({
    appDb: freshDb,
    credentials: creds,
    fetchImpl: mockFetch,
    collectionPrefix: 'test_',
  });
  const res = await fsReader.hydrateFromFirestore();
  assert.equal(res.hydrated, true);
  assert.equal(res.counts.users, 1);

  const restored = freshDb.prepare('SELECT * FROM users WHERE email = ?').get('persisted@example.com');
  assert.equal(restored.id, 5);
  assert.equal(restored.daily_calorie_budget, 2150);

  // Verify autoincrement continues past max restored ID (5 -> >=6)
  const nextInsert = freshDb.prepare('INSERT INTO users (name, email) VALUES (?, ?)').run('Next User', 'next@example.com');
  assert.ok(Number(nextInsert.lastInsertRowid) > 5);

  // Verify deleteDoc removes from Firestore store
  assert.equal(await fsWriter.deleteDoc('water_logs', '5_2026-12-03'), true);
  assert.equal(store.get('test_water_logs').size, 0);
});

test('nutrition label OCR parser extracts FSSAI two-column & US single-column labels', () => {
  const { parseNutritionLabelText } = require('../src/services/nutritionLabelOcr');

  const fssai = parseNutritionLabelText(`
    NUTRITION INFORMATION
    Serving Size: 1 bowl (30g)
    Nutrient            Per 100g    Per Serve    %RDA
    Energy (kcal)       420         126          6.3%
    Protein (g)         12.5        3.8          7%
    Carbohydrate (g)    65.0        19.5
    Total Sugars (g)    14.2        4.3          8%
    Dietary Fibre (g)   8.4         2.5
    Total Fat (g)       11.0        3.3          5%
    Saturated Fat (g)   2.1         0.6          3%
    Sodium (mg)         180         54           2%
  `);
  assert.equal(fssai.basis, 'per_100g');
  assert.equal(fssai.serve_grams, 30);
  assert.equal(fssai.calories, 420);
  assert.equal(fssai.protein, 12.5);
  assert.equal(fssai.carbs, 65);
  assert.equal(fssai.fats, 11);
  assert.equal(fssai.saturated_fats, 2.1);
  assert.equal(fssai.fibre, 8.4);
  assert.equal(fssai.sugar, 14.2);
  assert.equal(fssai.sodium, 180);

  const us = parseNutritionLabelText(`
    Nutrition Facts
    Serving size 1 bar (40g)
    Amount per serving
    Calories 180
    Total Fat 7g
    Saturated Fat 2g
    Total Carbohydrate 22g
    Dietary Fiber 4g
    Total Sugars 6g
    Protein 10g
  `);
  assert.equal(us.basis, 'per_serving');
  assert.equal(us.serve_grams, 40);
  assert.equal(us.serving_name, 'bar');
  assert.equal(us.calories, 180);
  assert.equal(us.fats, 7);
  assert.equal(us.saturated_fats, 2);
  assert.equal(us.carbs, 22);
  assert.equal(us.fibre, 4);
  assert.equal(us.sugar, 6);
  assert.equal(us.protein, 10);
});

test('POST /api/v1/foods/barcode/ocr-label decodes PNG image bytes with Tesseract OCR (no AI)', async () => {
  const zlib = require('zlib');

  // Validation check
  const badRes = await req('POST', '/api/v1/foods/barcode/ocr-label', {}, accessToken);
  assert.equal(badRes.status, 400);

  // Build a valid 160x48 grayscale PNG bitmap and verify endpoint runs Tesseract cleanly
  const w = 160;
  const h = 48;
  const raw = Buffer.alloc((w + 1) * h, 255);
  for (let y = 0; y < h; y++) raw[y * (w + 1)] = 0;
  const crcTable = new Uint32Array(256).map((_, n) => {
    let c = n;
    for (let k = 0; k < 8; k++) c = (c & 1) ? (0xedb88320 ^ (c >>> 1)) : (c >>> 1);
    return c >>> 0;
  });
  const crc32 = (buf) => {
    let c = 0xffffffff;
    for (const b of buf) c = crcTable[(c ^ b) & 0xff] ^ (c >>> 8);
    return (c ^ 0xffffffff) >>> 0;
  };
  const chunk = (type, data) => {
    const len = Buffer.alloc(4);
    len.writeUInt32BE(data.length, 0);
    const t = Buffer.from(type, 'ascii');
    const crcBuf = Buffer.alloc(4);
    crcBuf.writeUInt32BE(crc32(Buffer.concat([t, data])), 0);
    return Buffer.concat([len, t, data, crcBuf]);
  };
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(w, 0);
  ihdr.writeUInt32BE(h, 4);
  ihdr[8] = 8; // bit depth
  ihdr[9] = 0; // grayscale
  const png = Buffer.concat([
    Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]),
    chunk('IHDR', ihdr),
    chunk('IDAT', zlib.deflateSync(raw)),
    chunk('IEND', Buffer.alloc(0)),
  ]);

  const okRes = await req(
    'POST',
    '/api/v1/foods/barcode/ocr-label',
    { image_base64: png.toString('base64') },
    accessToken
  );
  assert.equal(okRes.status, 200);
  assert.ok(okRes.data.nutrition && typeof okRes.data.nutrition === 'object');
  assert.ok(typeof okRes.data.nutrition.matched_fields === 'number');
});

test('Haldiram, namkeen, chips catalog searches & static workout step images work', async () => {
  const haldiram = await req('GET', '/api/v1/foods/search?q=Haldiram&include_global=true', null, accessToken);
  assert.equal(haldiram.status, 200);
  assert.ok(haldiram.data.items.some((f) => /haldiram/i.test(f.food_name)));

  const lays = await req('GET', '/api/v1/foods/search?q=Lays%20Magic%20Masala&include_global=true', null, accessToken);
  assert.equal(lays.status, 200);
  assert.ok(lays.data.count >= 0);

  const kurkure = await req('GET', '/api/v1/foods/search?q=Kurkure&include_global=true', null, accessToken);
  assert.equal(kurkure.status, 200);
  assert.ok(kurkure.data.items.some((f) => /kurkure/i.test(f.food_name)));

  const splits = await req('GET', '/api/v1/workouts/splits', null, accessToken);
  assert.equal(splits.status, 200);
  const bench = splits.data.splits.find((s) => s.key === 'push')?.exercises?.[0];
  assert.ok(bench && bench.image_url && bench.image_url.startsWith('/assets/workouts/'));
  assert.ok(Array.isArray(bench.steps) && bench.steps.length >= 3);

  const imgRes = await fetch(`${baseUrl}${bench.image_url}`);
  assert.equal(imgRes.status, 200);
});

test('POST /api/v1/foods/request records missing food requirement and exposes admin listing', async () => {
  const reqRes = await req(
    'POST',
    '/api/v1/foods/request',
    {
      food_name: 'Haldiram Tasty Mini',
      brand: 'Haldiram',
      barcode: '8904004400123',
      pack_size: '50g',
      notes: 'Spicy salted peanuts',
    },
    accessToken
  );
  assert.equal(reqRes.status, 201);
  assert.equal(reqRes.data.ok, true);
  assert.equal(reqRes.data.owner_email, 'rohansagar005@gmail.com');
  assert.equal(reqRes.data.request.food_name, 'Haldiram Tasty Mini');

  const prevSecret = process.env.ADMIN_SECRET;
  process.env.ADMIN_SECRET = 'super_secret_admin_test_key';
  try {
    const adminRes = await fetch(`${baseUrl}/api/v1/auth/admin/food-requests`, {
      headers: { 'x-admin-secret': 'super_secret_admin_test_key' },
    });
    assert.equal(adminRes.status, 200);
    const adminJson = await adminRes.json();
    assert.ok(adminJson.requests.some((r) => r.food_name === 'Haldiram Tasty Mini'));
  } finally {
    if (prevSecret === undefined) delete process.env.ADMIN_SECRET;
    else process.env.ADMIN_SECRET = prevSecret;
  }
});

test('GET /privacy, /account-deletion, and DELETE /api/v1/auth/account erase account & data', async () => {
  const privacyRes = await fetch(`${baseUrl}/privacy`);
  assert.equal(privacyRes.status, 200);
  const privacyHtml = await privacyRes.text();
  assert.match(privacyHtml, /Health Fuel Privacy Policy/);

  const delPageRes = await fetch(`${baseUrl}/account-deletion`);
  assert.equal(delPageRes.status, 200);
  const delHtml = await delPageRes.text();
  assert.match(delHtml, /Delete Your Health Fuel Account/);

  const signup = await req('POST', '/api/v1/auth/signup', {
    name: 'Delete Me',
    email: 'deleteme@example.com',
    password: 'password123',
  });
  assert.equal(signup.status, 201);
  const tempToken = signup.data.access_token;

  const delRes = await req('DELETE', '/api/v1/auth/account', null, tempToken);
  assert.equal(delRes.status, 200);
  assert.equal(delRes.data.ok, true);

  const meAfter = await req('GET', '/api/v1/auth/me', null, tempToken);
  assert.equal(meAfter.status, 404);
});

test('admin overview, foods, workouts, activity, request status, and user delete work', async () => {
  const prevSecret = process.env.ADMIN_SECRET;
  process.env.ADMIN_SECRET = 'admin_console_secret_123';
  try {
    const hdrs = { 'x-admin-secret': 'admin_console_secret_123', 'Content-Type': 'application/json' };

    const overviewRes = await fetch(`${baseUrl}/api/v1/auth/admin/overview`, { headers: hdrs });
    assert.equal(overviewRes.status, 200);
    const overview = await overviewRes.json();
    assert.ok(overview.counts.base_foods > 10000);
    assert.ok(overview.counts.base_workouts > 1000);
    assert.ok(Array.isArray(overview.recent.users));

    const foodsRes = await fetch(`${baseUrl}/api/v1/auth/admin/foods?source=base&q=Parantha`, { headers: hdrs });
    assert.equal(foodsRes.status, 200);
    const foods = await foodsRes.json();
    assert.ok(foods.items.length > 0);

    const globalRes = await fetch(`${baseUrl}/api/v1/auth/admin/foods?source=global`, { headers: hdrs });
    assert.equal(globalRes.status, 200);
    const globalJson = await globalRes.json();
    assert.ok(globalJson.summary.base_count > 10000);

    const workoutsRes = await fetch(`${baseUrl}/api/v1/auth/admin/workouts?q=Running`, { headers: hdrs });
    assert.equal(workoutsRes.status, 200);
    const workouts = await workoutsRes.json();
    assert.ok(workouts.items.length > 0);

    const activityRes = await fetch(`${baseUrl}/api/v1/auth/admin/activity`, { headers: hdrs });
    assert.equal(activityRes.status, 200);
    const activity = await activityRes.json();
    assert.ok(Array.isArray(activity.food_logs));

    const reqListRes = await fetch(`${baseUrl}/api/v1/auth/admin/food-requests`, { headers: hdrs });
    const reqList = await reqListRes.json();
    const firstReqId = reqList.requests?.[0]?.id;
    if (firstReqId) {
      const patchRes = await fetch(`${baseUrl}/api/v1/auth/admin/food-requests/${firstReqId}`, {
        method: 'PATCH',
        headers: hdrs,
        body: JSON.stringify({ status: 'added' }),
      });
      assert.equal(patchRes.status, 200);
      const patched = await patchRes.json();
      assert.equal(patched.request.status, 'added');
    }

    const extraUser = await req('POST', '/api/v1/auth/signup', {
      name: 'Admin Remove',
      email: 'adminremove@example.com',
      password: 'password123',
    });
    assert.equal(extraUser.status, 201);

    // Manual admin food add (global with per_serving -> per_100g conversion), search visibility, edit, and delete
    const addGlobalFoodRes = await fetch(`${baseUrl}/api/v1/auth/admin/foods`, {
      method: 'POST',
      headers: hdrs,
      body: JSON.stringify({
        source: 'global',
        food_name: 'Admin Special Paneer Wrap',
        food_category: 'R',
        barcode: '8901234500099',
        measure_name: '1 wrap (200g)',
        measure_weight: 200,
        input_mode: 'per_serving',
        calories: 500,
        protein: 30,
        carbs: 50,
        fats: 18,
        fibre: 6,
      }),
    });
    assert.equal(addGlobalFoodRes.status, 201);
    const addedGlobal = await addGlobalFoodRes.json();
    assert.equal(addedGlobal.item.calories, 250);
    assert.equal(addedGlobal.item.protein, 15);
    assert.equal(addedGlobal.item.barcode, '8901234500099');

    const userSearchWrap = await req(
      'GET',
      '/api/v1/foods/search?q=Admin%20Special%20Paneer%20Wrap',
      null,
      extraUser.data.access_token
    );
    assert.equal(userSearchWrap.status, 200);
    assert.ok(userSearchWrap.data.items.some((f) => f.food_name === 'Admin Special Paneer Wrap'));

    const editGlobalFoodRes = await fetch(`${baseUrl}/api/v1/auth/admin/foods/global/${addedGlobal.item.fdc_id}`, {
      method: 'PUT',
      headers: hdrs,
      body: JSON.stringify({
        food_name: 'Admin Special Paneer Wrap v2',
        food_category: 'PF',
        barcode: '8901234500099',
        measure_name: '1 wrap',
        measure_weight: 200,
        input_mode: 'per_100g',
        calories: 265,
        protein: 16,
        carbs: 26,
        fats: 9,
        fibre: 3,
      }),
    });
    assert.equal(editGlobalFoodRes.status, 200);
    const editedGlobal = await editGlobalFoodRes.json();
    assert.equal(editedGlobal.item.food_name, 'Admin Special Paneer Wrap v2');
    assert.equal(editedGlobal.item.calories, 265);

    const addCustomFoodRes = await fetch(`${baseUrl}/api/v1/auth/admin/foods`, {
      method: 'POST',
      headers: hdrs,
      body: JSON.stringify({
        source: 'custom',
        user_id: extraUser.data.user.id,
        food_name: 'Admin Custom Mix',
        calories: 320,
        protein: 20,
        carbs: 40,
        fats: 8,
        fibre: 5,
      }),
    });
    assert.equal(addCustomFoodRes.status, 201);
    const addedCustom = await addCustomFoodRes.json();

    const delBaseRes = await fetch(`${baseUrl}/api/v1/auth/admin/foods/base/1`, {
      method: 'DELETE',
      headers: hdrs,
    });
    assert.equal(delBaseRes.status, 400);

    const delCustomRes = await fetch(`${baseUrl}/api/v1/auth/admin/foods/custom/${addedCustom.item.id}`, {
      method: 'DELETE',
      headers: hdrs,
    });
    assert.equal(delCustomRes.status, 200);

    const delGlobalRes = await fetch(`${baseUrl}/api/v1/auth/admin/foods/global/${addedGlobal.item.fdc_id}`, {
      method: 'DELETE',
      headers: hdrs,
    });
    assert.equal(delGlobalRes.status, 200);

    const userSearchAfterDel = await req(
      'GET',
      '/api/v1/foods/search?q=Admin%20Special%20Paneer%20Wrap',
      null,
      extraUser.data.access_token
    );
    assert.equal(userSearchAfterDel.status, 200);
    assert.ok(!userSearchAfterDel.data.items.some((f) => /Admin Special Paneer Wrap/i.test(f.food_name)));

    const delUserRes = await fetch(`${baseUrl}/api/v1/auth/admin/users/${extraUser.data.user.id}`, {
      method: 'DELETE',
      headers: hdrs,
    });
    assert.equal(delUserRes.status, 200);
  } finally {
    if (prevSecret === undefined) delete process.env.ADMIN_SECRET;
    else process.env.ADMIN_SECRET = prevSecret;
  }
});
