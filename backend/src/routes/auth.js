const crypto = require('node:crypto');
const express = require('express');
const bcrypt = require('bcryptjs');
const jwt = require('jsonwebtoken');
const { appDb, foodsDb, firestoreSync } = require('../db');
const config = require('../config');
const { requireAuth } = require('../middleware/auth');
const { calculateBmrAndBudget, round2 } = require('../services/nutrition');
const { hasEmailProvider, deliverEmail } = require('../services/mailer');
const { upsertGlobalBarcodeFood } = require('./foods');

const router = express.Router();

function hashToken(token) {
  return crypto.createHash('sha256').update(token).digest('hex');
}

function sanitizeUser(row) {
  if (!row) return null;
  const mealPrefs = appDb
    .prepare(
      `SELECT meal_type, meal_type_int, display_name, calories, calories_percent,
              protein_budget, carbs_budget, fats_budget, fibre_budget
       FROM user_meal_preferences WHERE user_id = ? ORDER BY meal_type_int ASC`
    )
    .all(row.id);

  return {
    id: row.id,
    name: row.name,
    email: row.email,
    phone: row.phone,
    gender: row.gender,
    age: row.age,
    height_cm: row.height_cm,
    weight_kg: row.weight_kg,
    target_weight_kg: row.target_weight_kg ?? 65,
    activity_level: row.activity_level,
    goal_type: row.goal_type,
    bmr: row.bmr,
    tdee: row.tdee,
    daily_calorie_budget: row.daily_calorie_budget,
    protein_budget_g: row.protein_budget_g,
    carbs_budget_g: row.carbs_budget_g,
    fats_budget_g: row.fats_budget_g,
    fibre_budget_g: row.fibre_budget_g,
    water_goal_ml: row.water_goal_ml ?? 2500,
    steps_goal: row.steps_goal ?? 8000,
    sleep_goal_hours: row.sleep_goal_hours ?? 8.0,
    onboarding_completed: row.onboarding_completed !== 0,
    meal_budgets: mealPrefs,
    created_at: row.created_at,
  };
}

async function upsertMealBudgets(userId, mealBudgets) {
  const stmt = appDb.prepare(`
    INSERT INTO user_meal_preferences (
      user_id, meal_type, meal_type_int, display_name,
      calories, calories_percent, protein_budget, carbs_budget, fats_budget, fibre_budget
    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    ON CONFLICT(user_id, meal_type_int) DO UPDATE SET
      meal_type = excluded.meal_type,
      display_name = excluded.display_name,
      calories = excluded.calories,
      calories_percent = excluded.calories_percent,
      protein_budget = excluded.protein_budget,
      carbs_budget = excluded.carbs_budget,
      fats_budget = excluded.fats_budget,
      fibre_budget = excluded.fibre_budget
  `);

  for (const m of mealBudgets) {
    stmt.run(
      userId,
      m.mealType,
      m.mealTypeInt,
      m.displayName,
      m.calories,
      m.caloriesPercent,
      m.proteinBudget,
      m.carbsBudget,
      m.fatsBudget,
      m.fibreBudget
    );
  }
  if (firestoreSync.isEnabled()) {
    const rows = appDb
      .prepare('SELECT * FROM user_meal_preferences WHERE user_id = ?')
      .all(userId);
    await Promise.all(rows.map((r) => firestoreSync.upsertDoc('user_meal_preferences', r)));
  }
}

async function issueAuthTokens(user) {
  const accessToken = jwt.sign(
    { sub: String(user.id), email: user.email || null },
    config.jwtSecret,
    { expiresIn: config.accessTokenTtl }
  );

  const rawRefresh = crypto.randomBytes(32).toString('hex');
  const refreshJwt = jwt.sign(
    { sub: String(user.id), jti: rawRefresh },
    config.jwtRefreshSecret,
    { expiresIn: `${config.refreshTokenDays}d` }
  );

  const expiresAt = new Date(Date.now() + config.refreshTokenDays * 86400 * 1000).toISOString();
  const info = appDb
    .prepare('INSERT INTO refresh_tokens (user_id, token_hash, expires_at) VALUES (?, ?, ?)')
    .run(user.id, hashToken(refreshJwt), expiresAt);

  if (firestoreSync.isEnabled()) {
    const tokenRow = appDb
      .prepare('SELECT * FROM refresh_tokens WHERE id = ?')
      .get(Number(info.lastInsertRowid));
    await firestoreSync.upsertDoc('refresh_tokens', tokenRow);
  }

  return { access_token: accessToken, refresh_token: refreshJwt, token_type: 'Bearer' };
}

router.post('/signup', async (req, res) => {
  try {
    const {
      name,
      email,
      phone,
      password,
      gender = 'male',
      age = 28,
      height_cm = 170,
      weight_kg = 70,
      activity_level = 'moderate',
      goal_type = 'maintain',
      daily_calorie_budget = null,
    } = req.body || {};

    if (!name || (!email && !phone) || !password) {
      return res.status(400).json({ error: 'name, password, and email or phone are required' });
    }
    if (String(password).length < 6) {
      return res.status(400).json({ error: 'password must be at least 6 characters' });
    }

    const cleanEmail = email ? String(email).trim().toLowerCase() : null;
    const cleanPhone = phone ? String(phone).trim() : null;

    if (cleanEmail) {
      const existing = appDb.prepare('SELECT id FROM users WHERE email = ?').get(cleanEmail);
      if (existing) return res.status(409).json({ error: 'Email already registered' });
    }
    if (cleanPhone) {
      const existing = appDb.prepare('SELECT id FROM users WHERE phone = ?').get(cleanPhone);
      if (existing) return res.status(409).json({ error: 'Phone already registered' });
    }

    const passwordHash = await bcrypt.hash(String(password), 10);
    const budget = calculateBmrAndBudget({
      gender,
      age,
      heightCm: height_cm,
      weightKg: weight_kg,
      activityLevel: activity_level,
      goalType: goal_type,
      customCalorieBudget: daily_calorie_budget,
    });

    const onboardingDone = req.body?.onboarding_completed === true ? 1 : 0;
    const result = appDb
      .prepare(
        `INSERT INTO users (
          name, email, phone, password_hash, gender, age, height_cm, weight_kg,
          activity_level, goal_type, bmr, tdee, daily_calorie_budget,
          protein_budget_g, carbs_budget_g, fats_budget_g, fibre_budget_g,
          onboarding_completed
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`
      )
      .run(
        String(name).trim(),
        cleanEmail,
        cleanPhone,
        passwordHash,
        gender,
        Number(age),
        Number(height_cm),
        Number(weight_kg),
        activity_level,
        goal_type,
        budget.bmr,
        budget.tdee,
        budget.dailyCalorieBudget,
        budget.proteinBudgetG,
        budget.carbsBudgetG,
        budget.fatsBudgetG,
        budget.fibreBudgetG,
        onboardingDone
      );

    const userId = Number(result.lastInsertRowid);
    await upsertMealBudgets(userId, budget.mealBudgets);

    const user = appDb.prepare('SELECT * FROM users WHERE id = ?').get(userId);
    await firestoreSync.upsertDoc('users', user);
    const tokens = await issueAuthTokens(user);
    return res.status(201).json({ ...tokens, user: sanitizeUser(user) });
  } catch (err) {
    return res.status(500).json({ error: err.message });
  }
});

router.post('/login', async (req, res) => {
  try {
    const { email, phone, identifier, password } = req.body || {};
    const rawId = (identifier || email || phone || '').trim();
    if (!rawId || !password) {
      return res.status(400).json({ error: 'identifier (email/phone) and password are required' });
    }

    const user = appDb
      .prepare('SELECT * FROM users WHERE lower(email) = lower(?) OR phone = ?')
      .get(rawId, rawId);

    if (!user || !user.password_hash) {
      return res.status(401).json({ error: 'Invalid credentials' });
    }

    const ok = await bcrypt.compare(String(password), user.password_hash);
    if (!ok) {
      return res.status(401).json({ error: 'Invalid credentials' });
    }

    const tokens = await issueAuthTokens(user);
    return res.json({ ...tokens, user: sanitizeUser(user) });
  } catch (err) {
    return res.status(500).json({ error: err.message });
  }
});

async function deliverOtpEmail(toEmail, code) {
  const subject = 'Your Health Fuel Login OTP';
  const text = `Your one-time verification code is ${code}. It expires in 10 minutes.`;
  const html = `<div style="font-family:sans-serif;padding:16px"><h2>Health Fuel</h2><p>Your login verification code is:</p><div style="font-size:28px;font-weight:bold;letter-spacing:4px;margin:16px 0">${code}</div><p>This code expires in 10 minutes.</p></div>`;
  return deliverEmail({ to: toEmail, subject, text, html });
}

router.post('/otp/send', async (req, res) => {
  const identifier = String(req.body?.identifier || req.body?.email || req.body?.phone || '').trim().toLowerCase();
  if (!identifier) {
    return res.status(400).json({ error: 'identifier (email or phone) is required' });
  }

  const code = String(Math.floor(100000 + Math.random() * 900000));
  const expiresAt = new Date(Date.now() + 10 * 60 * 1000).toISOString();

  appDb.prepare('INSERT INTO otp_codes (identifier, code, expires_at) VALUES (?, ?, ?)').run(identifier, code, expiresAt);

  if (hasEmailProvider() && identifier.includes('@')) {
    try {
      const provider = await deliverOtpEmail(identifier, code);
      return res.json({
        sent: true,
        delivery: provider,
        identifier,
        expires_in_seconds: 600,
      });
    } catch (err) {
      return res.status(502).json({ error: `Failed to send OTP email: ${err.message}` });
    }
  }

  if (config.exposeDevOtp) {
    return res.json({
      sent: true,
      delivery: 'test',
      identifier,
      expires_in_seconds: 600,
      dev_otp: code,
    });
  }

  return res.status(503).json({
    error: 'Email OTP delivery is not configured on this server (set RESEND_API_KEY, BREVO_API_KEY, or SMTP credentials). Please use Password Login or Sign Up.',
  });
});

router.post('/otp/verify', async (req, res) => {
  const identifier = String(req.body?.identifier || req.body?.email || req.body?.phone || '').trim().toLowerCase();
  const code = String(req.body?.code || req.body?.otp || '').trim();
  const name = String(req.body?.name || 'Health Fuel User').trim();

  if (!identifier || !code) {
    return res.status(400).json({ error: 'identifier and code are required' });
  }

  const otpRow = appDb
    .prepare(
      `SELECT * FROM otp_codes
       WHERE identifier = ? AND code = ? AND used = 0
       ORDER BY id DESC LIMIT 1`
    )
    .get(identifier, code);

  if (!otpRow || new Date(otpRow.expires_at).getTime() < Date.now()) {
    return res.status(401).json({ error: 'Invalid or expired OTP' });
  }

  appDb.prepare('UPDATE otp_codes SET used = 1 WHERE id = ?').run(otpRow.id);

  let user = appDb
    .prepare('SELECT * FROM users WHERE lower(email) = lower(?) OR phone = ?')
    .get(identifier, identifier);

  if (!user) {
    const isEmail = identifier.includes('@');
    const budget = calculateBmrAndBudget({});
    const result = appDb
      .prepare(
        `INSERT INTO users (
          name, email, phone, bmr, tdee, daily_calorie_budget,
          protein_budget_g, carbs_budget_g, fats_budget_g, fibre_budget_g,
          onboarding_completed
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0)`
      )
      .run(
        name,
        isEmail ? identifier : null,
        isEmail ? null : identifier,
        budget.bmr,
        budget.tdee,
        budget.dailyCalorieBudget,
        budget.proteinBudgetG,
        budget.carbsBudgetG,
        budget.fatsBudgetG,
        budget.fibreBudgetG
      );
    const userId = Number(result.lastInsertRowid);
    await upsertMealBudgets(userId, budget.mealBudgets);
    user = appDb.prepare('SELECT * FROM users WHERE id = ?').get(userId);
    await firestoreSync.upsertDoc('users', user);
  }

  const tokens = await issueAuthTokens(user);
  return res.json({ ...tokens, user: sanitizeUser(user) });
});

router.post('/refresh', async (req, res) => {
  const refreshToken = req.body?.refresh_token;
  if (!refreshToken) {
    return res.status(400).json({ error: 'refresh_token is required' });
  }
  try {
    const payload = jwt.verify(refreshToken, config.jwtRefreshSecret);
    const row = appDb
      .prepare('SELECT * FROM refresh_tokens WHERE token_hash = ? AND revoked = 0')
      .get(hashToken(refreshToken));
    if (!row || new Date(row.expires_at).getTime() < Date.now()) {
      return res.status(401).json({ error: 'Refresh token expired or revoked' });
    }
    const user = appDb.prepare('SELECT * FROM users WHERE id = ?').get(Number(payload.sub));
    if (!user) return res.status(401).json({ error: 'User not found' });

    appDb.prepare('UPDATE refresh_tokens SET revoked = 1 WHERE id = ?').run(row.id);
    if (firestoreSync.isEnabled()) {
      const revokedRow = appDb.prepare('SELECT * FROM refresh_tokens WHERE id = ?').get(row.id);
      await firestoreSync.upsertDoc('refresh_tokens', revokedRow);
    }
    const tokens = await issueAuthTokens(user);
    return res.json({ ...tokens, user: sanitizeUser(user) });
  } catch (err) {
    return res.status(401).json({ error: 'Invalid refresh token' });
  }
});

router.post('/logout', async (req, res) => {
  const refreshToken = req.body?.refresh_token;
  if (refreshToken) {
    const tokenHash = hashToken(refreshToken);
    appDb.prepare('UPDATE refresh_tokens SET revoked = 1 WHERE token_hash = ?').run(tokenHash);
    if (firestoreSync.isEnabled()) {
      const rows = appDb.prepare('SELECT * FROM refresh_tokens WHERE token_hash = ?').all(tokenHash);
      await Promise.all(rows.map((r) => firestoreSync.upsertDoc('refresh_tokens', r)));
    }
  }
  return res.json({ ok: true });
});

router.get('/me', requireAuth, (req, res) => {
  const user = appDb.prepare('SELECT * FROM users WHERE id = ?').get(req.user.id);
  if (!user) return res.status(404).json({ error: 'User not found' });
  return res.json({ user: sanitizeUser(user) });
});

router.put('/profile', requireAuth, async (req, res) => {
  const current = appDb.prepare('SELECT * FROM users WHERE id = ?').get(req.user.id);
  if (!current) return res.status(404).json({ error: 'User not found' });

  const {
    name = current.name,
    gender = current.gender,
    age = current.age,
    height_cm = current.height_cm,
    weight_kg = current.weight_kg,
    target_weight_kg = current.target_weight_kg ?? 65,
    activity_level = current.activity_level,
    goal_type = current.goal_type,
    water_goal_ml = current.water_goal_ml ?? 2500,
    steps_goal = current.steps_goal ?? 8000,
    sleep_goal_hours = current.sleep_goal_hours ?? 8.0,
    daily_calorie_budget = null,
  } = req.body || {};

  const budget = calculateBmrAndBudget({
    gender,
    age,
    heightCm: height_cm,
    weightKg: weight_kg,
    activityLevel: activity_level,
    goalType: goal_type,
    customCalorieBudget: daily_calorie_budget,
  });

  appDb
    .prepare(
      `UPDATE users SET
        name = ?, gender = ?, age = ?, height_cm = ?, weight_kg = ?, target_weight_kg = ?,
        activity_level = ?, goal_type = ?, bmr = ?, tdee = ?,
        daily_calorie_budget = ?, protein_budget_g = ?, carbs_budget_g = ?,
        fats_budget_g = ?, fibre_budget_g = ?, water_goal_ml = ?, steps_goal = ?,
        sleep_goal_hours = ?, onboarding_completed = 1, updated_at = datetime('now')
       WHERE id = ?`
    )
    .run(
      String(name).trim(),
      gender,
      Number(age),
      Number(height_cm),
      Number(weight_kg),
      Number(target_weight_kg),
      activity_level,
      goal_type,
      budget.bmr,
      budget.tdee,
      budget.dailyCalorieBudget,
      budget.proteinBudgetG,
      budget.carbsBudgetG,
      budget.fatsBudgetG,
      budget.fibreBudgetG,
      Number(water_goal_ml),
      Number(steps_goal),
      Number(sleep_goal_hours),
      req.user.id
    );

  await upsertMealBudgets(req.user.id, budget.mealBudgets);
  const updated = appDb.prepare('SELECT * FROM users WHERE id = ?').get(req.user.id);
  await firestoreSync.upsertDoc('users', updated);
  return res.json({ user: sanitizeUser(updated) });
});

async function deleteUserAndSyncedData(userId) {
  const current = appDb.prepare('SELECT * FROM users WHERE id = ?').get(userId);
  if (!current) return null;

  const { TABLES_IN_ORDER } = require('../firestoreSync');
  const fsDeletes = [];
  if (firestoreSync.isEnabled()) {
    const userTables = TABLES_IN_ORDER.filter(
      (t) => !['users', 'global_foods_cache', 'food_requests'].includes(t.table)
    );
    for (const spec of userTables) {
      const rows = appDb.prepare(`SELECT * FROM ${spec.table} WHERE user_id = ?`).all(userId);
      for (const r of rows) {
        fsDeletes.push([spec.table, spec.docKey(r)]);
      }
    }
    fsDeletes.push(['users', String(userId)]);
  }

  if (current.email) {
    appDb
      .prepare('DELETE FROM otp_codes WHERE lower(identifier) = lower(?)')
      .run(current.email);
  }
  if (current.phone) {
    appDb.prepare('DELETE FROM otp_codes WHERE identifier = ?').run(current.phone);
  }
  appDb.prepare('DELETE FROM users WHERE id = ?').run(userId);

  if (fsDeletes.length > 0) {
    await Promise.allSettled(
      fsDeletes.map(([table, docId]) => firestoreSync.deleteDoc(table, docId))
    );
  }

  return current;
}

router.delete('/account', requireAuth, async (req, res) => {
  try {
    const deleted = await deleteUserAndSyncedData(req.user.id);
    if (!deleted) return res.status(404).json({ error: 'User not found' });
    return res.json({ ok: true, deleted_user_id: req.user.id });
  } catch (err) {
    return res.status(500).json({ error: err.message });
  }
});

function requireAdminSecret(req, res, next) {
  const configuredSecret = String(process.env.ADMIN_SECRET || config.adminSecret || '').trim();
  if (!configuredSecret) {
    return res.status(503).json({ error: 'ADMIN_SECRET is not configured on the server' });
  }
  const authHeader = String(req.headers.authorization || '');
  const bearerAdmin = authHeader.toLowerCase().startsWith('admin ') ? authHeader.slice(6).trim() : '';
  const provided = String(req.headers['x-admin-secret'] || bearerAdmin || req.query.secret || '').trim();
  if (!provided) {
    return res.status(401).json({ error: 'Missing admin secret' });
  }
  const expectedBuf = Buffer.from(configuredSecret, 'utf8');
  const providedBuf = Buffer.from(provided, 'utf8');
  if (expectedBuf.length !== providedBuf.length || !crypto.timingSafeEqual(expectedBuf, providedBuf)) {
    return res.status(403).json({ error: 'Invalid admin secret' });
  }
  return next();
}

function getUserStats(userId) {
  const count = (sql) => appDb.prepare(sql).get(userId)?.cnt || 0;
  return {
    food_logs_count: count('SELECT COUNT(*) AS cnt FROM food_logs WHERE user_id = ?'),
    workout_logs_count: count('SELECT COUNT(*) AS cnt FROM workout_logs WHERE user_id = ?'),
    progress_photos_count: count('SELECT COUNT(*) AS cnt FROM progress_photos WHERE user_id = ?'),
    water_days_count: count('SELECT COUNT(*) AS cnt FROM water_logs WHERE user_id = ?'),
    weight_logs_count: count('SELECT COUNT(*) AS cnt FROM weight_logs WHERE user_id = ?'),
    sleep_days_count: count('SELECT COUNT(*) AS cnt FROM sleep_logs WHERE user_id = ?'),
    steps_days_count: count('SELECT COUNT(*) AS cnt FROM steps_logs WHERE user_id = ?'),
    custom_foods_count: count('SELECT COUNT(*) AS cnt FROM custom_foods WHERE user_id = ?'),
    saved_meals_count: count('SELECT COUNT(*) AS cnt FROM my_meals WHERE user_id = ?'),
  };
}

router.get('/admin/users', requireAdminSecret, (_req, res) => {
  const rows = appDb.prepare('SELECT * FROM users ORDER BY id ASC').all();
  const fsStatus = firestoreSync.getStatus();
  const users = rows.map((row) => ({
    ...sanitizeUser(row),
    updated_at: row.updated_at,
    stats: getUserStats(row.id),
  }));
  return res.json({
    count: users.length,
    storage: {
      mode: fsStatus.enabled ? 'firestore+sqlite' : 'sqlite',
      firestore: fsStatus,
    },
    users,
  });
});

router.get('/admin/users/:id', requireAdminSecret, (req, res) => {
  const userId = Number(req.params.id);
  const row = appDb.prepare('SELECT * FROM users WHERE id = ?').get(userId);
  if (!row) return res.status(404).json({ error: 'User not found' });

  const includeImages = req.query.include_images === 'true';
  const foodLogs = appDb
    .prepare('SELECT * FROM food_logs WHERE user_id = ? ORDER BY diary_date DESC, id DESC LIMIT 30')
    .all(userId);
  const workoutLogs = appDb
    .prepare('SELECT * FROM workout_logs WHERE user_id = ? ORDER BY diary_date DESC, id DESC LIMIT 30')
    .all(userId);
  const weightLogs = appDb
    .prepare('SELECT * FROM weight_logs WHERE user_id = ? ORDER BY diary_date DESC LIMIT 30')
    .all(userId);
  const waterLogs = appDb
    .prepare('SELECT * FROM water_logs WHERE user_id = ? ORDER BY diary_date DESC LIMIT 14')
    .all(userId);
  const photos = appDb
    .prepare('SELECT id, user_id, diary_date, image_base64, weight_kg, note, created_at FROM progress_photos WHERE user_id = ? ORDER BY diary_date DESC, id DESC LIMIT 20')
    .all(userId)
    .map((p) => ({
      id: p.id,
      diary_date: p.diary_date,
      weight_kg: p.weight_kg,
      note: p.note,
      created_at: p.created_at,
      image_size_bytes: Buffer.byteLength(p.image_base64 || '', 'utf8'),
      ...(includeImages ? { image_base64: p.image_base64 } : {}),
    }));

  return res.json({
    user: {
      ...sanitizeUser(row),
      updated_at: row.updated_at,
      stats: getUserStats(row.id),
    },
    recent: {
      food_logs: foodLogs,
      workout_logs: workoutLogs,
      weight_logs: weightLogs,
      water_logs: waterLogs,
      progress_photos: photos,
    },
  });
});

router.post('/admin/sync-firestore', requireAdminSecret, async (_req, res) => {
  if (!firestoreSync.isEnabled()) {
    return res.status(400).json({ error: 'Firestore service account credentials not configured' });
  }
  const result = await firestoreSync.backfillAllToFirestore();
  return res.json({ ok: true, ...result, status: firestoreSync.getStatus() });
});

router.get('/admin/food-requests', requireAdminSecret, (_req, res) => {
  const rows = appDb
    .prepare('SELECT * FROM food_requests ORDER BY id DESC LIMIT 200')
    .all();
  return res.json({ count: rows.length, requests: rows });
});

router.patch('/admin/food-requests/:id', requireAdminSecret, async (req, res) => {
  const id = Number(req.params.id);
  const status = String(req.body?.status || '').trim().toLowerCase();
  if (!['pending', 'added', 'dismissed'].includes(status)) {
    return res.status(400).json({ error: 'status must be pending, added, or dismissed' });
  }
  const existing = appDb.prepare('SELECT * FROM food_requests WHERE id = ?').get(id);
  if (!existing) return res.status(404).json({ error: 'Request not found' });
  appDb.prepare('UPDATE food_requests SET status = ? WHERE id = ?').run(status, id);
  const updated = appDb.prepare('SELECT * FROM food_requests WHERE id = ?').get(id);
  if (firestoreSync.isEnabled()) {
    await firestoreSync.upsertDoc('food_requests', updated);
  }
  return res.json({ ok: true, request: updated });
});

router.delete('/admin/users/:id', requireAdminSecret, async (req, res) => {
  try {
    const userId = Number(req.params.id);
    const deleted = await deleteUserAndSyncedData(userId);
    if (!deleted) return res.status(404).json({ error: 'User not found' });
    return res.json({ ok: true, deleted_user_id: userId });
  } catch (err) {
    return res.status(500).json({ error: err.message });
  }
});

router.get('/admin/overview', requireAdminSecret, (_req, res) => {
  const countApp = (sql) => appDb.prepare(sql).get()?.cnt || 0;
  const countFoods = (sql) => foodsDb.prepare(sql).get()?.cnt || 0;
  const fsStatus = firestoreSync.getStatus();

  const counts = {
    users: countApp('SELECT COUNT(*) AS cnt FROM users'),
    onboarded_users: countApp('SELECT COUNT(*) AS cnt FROM users WHERE onboarding_completed = 1'),
    food_logs: countApp('SELECT COUNT(*) AS cnt FROM food_logs'),
    workout_logs: countApp('SELECT COUNT(*) AS cnt FROM workout_logs'),
    custom_foods: countApp('SELECT COUNT(*) AS cnt FROM custom_foods'),
    saved_meals: countApp('SELECT COUNT(*) AS cnt FROM my_meals'),
    progress_photos: countApp('SELECT COUNT(*) AS cnt FROM progress_photos'),
    water_logs: countApp('SELECT COUNT(*) AS cnt FROM water_logs'),
    weight_logs: countApp('SELECT COUNT(*) AS cnt FROM weight_logs'),
    sleep_logs: countApp('SELECT COUNT(*) AS cnt FROM sleep_logs'),
    steps_logs: countApp('SELECT COUNT(*) AS cnt FROM steps_logs'),
    fasting_sessions: countApp('SELECT COUNT(*) AS cnt FROM fasting_sessions'),
    global_cached_foods: countApp('SELECT COUNT(*) AS cnt FROM global_foods_cache'),
    food_requests_total: countApp('SELECT COUNT(*) AS cnt FROM food_requests'),
    food_requests_pending: countApp("SELECT COUNT(*) AS cnt FROM food_requests WHERE status = 'pending'"),
    base_foods: countFoods('SELECT COUNT(*) AS cnt FROM foods'),
    base_workouts: countFoods('SELECT COUNT(*) AS cnt FROM workout_workoutdb'),
  };

  const recentUsers = appDb
    .prepare(
      `SELECT id, name, email, phone, goal_type, daily_calorie_budget, weight_kg, target_weight_kg, onboarding_completed, created_at
       FROM users ORDER BY id DESC LIMIT 10`
    )
    .all();

  const recentFoodLogs = appDb
    .prepare(
      `SELECT fl.id, fl.user_id, u.name AS user_name, u.email AS user_email,
              fl.diary_date, fl.meal_type, fl.food_name, fl.measure_name, fl.quantity, fl.calories, fl.protein, fl.created_at
       FROM food_logs fl
       LEFT JOIN users u ON u.id = fl.user_id
       ORDER BY fl.id DESC LIMIT 15`
    )
    .all();

  const recentWorkoutLogs = appDb
    .prepare(
      `SELECT wl.id, wl.user_id, u.name AS user_name, u.email AS user_email,
              wl.diary_date, wl.workout_name, wl.category, wl.duration_mins, wl.calories_burned, wl.created_at
       FROM workout_logs wl
       LEFT JOIN users u ON u.id = wl.user_id
       ORDER BY wl.id DESC LIMIT 15`
    )
    .all();

  const recentRequests = appDb
    .prepare('SELECT * FROM food_requests ORDER BY id DESC LIMIT 10')
    .all();

  return res.json({
    counts,
    storage: {
      mode: fsStatus.enabled ? 'firestore+sqlite' : 'sqlite',
      firestore: fsStatus,
    },
    recent: {
      users: recentUsers,
      food_logs: recentFoodLogs,
      workout_logs: recentWorkoutLogs,
      food_requests: recentRequests,
    },
  });
});

router.get('/admin/foods', requireAdminSecret, (req, res) => {
  const source = String(req.query.source || 'base').toLowerCase();
  const q = String(req.query.q || '').trim();
  const category = String(req.query.category || '').trim().toUpperCase();
  const limit = Math.min(Math.max(Number(req.query.limit) || 40, 1), 100);
  const offset = Math.max(Number(req.query.offset) || 0, 0);

  const summary = {
    base_count: foodsDb.prepare('SELECT COUNT(*) AS cnt FROM foods').get()?.cnt || 0,
    global_count: appDb.prepare('SELECT COUNT(*) AS cnt FROM global_foods_cache').get()?.cnt || 0,
    custom_count: appDb.prepare('SELECT COUNT(*) AS cnt FROM custom_foods').get()?.cnt || 0,
  };

  if (source === 'custom') {
    const conds = [];
    const params = [];
    if (q) {
      conds.push('lower(cf.food_name) LIKE lower(?)');
      params.push(`%${q}%`);
    }
    if (category) {
      conds.push('upper(cf.food_category) = ?');
      params.push(category);
    }
    const where = conds.length ? `WHERE ${conds.join(' AND ')}` : '';
    const total = appDb.prepare(`SELECT COUNT(*) AS cnt FROM custom_foods cf ${where}`).get(...params)?.cnt || 0;
    const items = appDb
      .prepare(
        `SELECT cf.*, u.name AS owner_name, u.email AS owner_email
         FROM custom_foods cf
         LEFT JOIN users u ON u.id = cf.user_id
         ${where}
         ORDER BY cf.id DESC LIMIT ? OFFSET ?`
      )
      .all(...params, limit, offset);
    return res.json({ source: 'custom', total, limit, offset, summary, items });
  }

  if (source === 'global') {
    const conds = [];
    const params = [];
    if (q) {
      conds.push('(lower(food_name) LIKE lower(?) OR barcode LIKE ?)');
      params.push(`%${q}%`, `%${q}%`);
    }
    if (category) {
      conds.push('upper(food_category) = ?');
      params.push(category);
    }
    const where = conds.length ? `WHERE ${conds.join(' AND ')}` : '';
    const total = appDb.prepare(`SELECT COUNT(*) AS cnt FROM global_foods_cache ${where}`).get(...params)?.cnt || 0;
    const items = appDb
      .prepare(
        `SELECT fdc_id, food_name, food_category, barcode, calories, protein, fats, carbs, fibre,
                sugar, saturated_fats, cholesterol, sodium, image_url,
                measure_name, measure_weight, source, created_at
         FROM global_foods_cache
         ${where}
         ORDER BY CASE
           WHEN source = 'admin' THEN 0
           WHEN source = 'community' THEN 1
           ELSE 2
         END ASC, fdc_id DESC
         LIMIT ? OFFSET ?`
      )
      .all(...params, limit, offset);
    return res.json({ source: 'global', total, limit, offset, summary, items });
  }

  const conds = [];
  const params = [];
  if (q) {
    conds.push('lower(fn.food_name) LIKE lower(?)');
    params.push(`%${q}%`);
  }
  if (category) {
    conds.push('upper(f.food_category) = ?');
    params.push(category);
  }
  const where = conds.length ? `WHERE ${conds.join(' AND ')}` : '';
  const total =
    foodsDb
      .prepare(
        `SELECT COUNT(DISTINCT f._id) AS cnt
         FROM foods f
         JOIN foodnames_v2 fn ON fn.food_id = f._id
         ${where}`
      )
      .get(...params)?.cnt || 0;

  const items = foodsDb
    .prepare(
      `SELECT f._id AS food_id, MIN(fn.food_name) AS food_name, f.food_category, f.food_rank,
              f.calories, f.protein, f.fats, f.carbs, f.fibre,
              (SELECT m.measure_name FROM foodmeasuretoweightmaps m WHERE m.food_id = f._id ORDER BY m.measure_rank ASC LIMIT 1) AS measure_name,
              (SELECT m.measure_weight FROM foodmeasuretoweightmaps m WHERE m.food_id = f._id ORDER BY m.measure_rank ASC LIMIT 1) AS measure_weight
       FROM foods f
       JOIN foodnames_v2 fn ON fn.food_id = f._id
       ${where}
       GROUP BY f._id
       ORDER BY f.food_rank ASC, f._id ASC
       LIMIT ? OFFSET ?`
    )
    .all(...params, limit, offset);

  return res.json({ source: 'base', total, limit, offset, summary, items });
});

function normalizeAdminFoodInput(body = {}, defaultCategory = 'PF') {
  const foodName = String(body.food_name || '').trim();
  if (!foodName) return { error: 'food_name is required' };

  const measureWeightRaw = Number(body.measure_weight);
  const measureWeight = Number.isFinite(measureWeightRaw) && measureWeightRaw > 0 ? round2(measureWeightRaw) : 100;
  const measureName = String(body.measure_name || 'serve').trim().slice(0, 30) || 'serve';
  const inputMode = String(body.input_mode || 'per_100g').toLowerCase();
  const scale = inputMode === 'per_serving' && measureWeight > 0 ? 100 / measureWeight : 1;

  const macro = (key) => {
    const n = Number(body[key]);
    if (!Number.isFinite(n) || n < 0) return 0;
    return round2(n * scale);
  };
  const optionalMicro = (key) => {
    if (body[key] === '' || body[key] === null || body[key] === undefined) return null;
    const n = Number(body[key]);
    if (!Number.isFinite(n) || n < 0) return null;
    return round2(n * scale);
  };

  return {
    food_name: foodName.slice(0, 180),
    food_category: String(body.food_category || defaultCategory).trim().toUpperCase().slice(0, 8) || defaultCategory,
    barcode: String(body.barcode || '').replace(/[^0-9A-Za-z]/g, '').trim() || null,
    image_url: body.image_url ? String(body.image_url).trim() : null,
    measure_name: measureName,
    measure_weight: measureWeight,
    calories: macro('calories'),
    protein: macro('protein'),
    fats: macro('fats'),
    carbs: macro('carbs'),
    fibre: macro('fibre'),
    sugar: optionalMicro('sugar'),
    saturated_fats: optionalMicro('saturated_fats'),
    cholesterol: optionalMicro('cholesterol'),
    sodium: optionalMicro('sodium'),
  };
}

router.post('/admin/foods', requireAdminSecret, async (req, res) => {
  const source = String(req.body?.source || 'global').toLowerCase();
  if (!['global', 'custom'].includes(source)) {
    return res.status(400).json({ error: 'Manual foods can only be added to global or custom' });
  }
  const parsed = normalizeAdminFoodInput(req.body, source === 'custom' ? 'C' : 'PF');
  if (parsed.error) return res.status(400).json({ error: parsed.error });

  let item;
  if (source === 'custom') {
    const userId = Number(req.body?.user_id);
    const owner = Number.isInteger(userId) ? appDb.prepare('SELECT id, name, email FROM users WHERE id = ?').get(userId) : null;
    if (!owner) {
      return res.status(400).json({ error: 'Valid user_id is required when adding a user custom food' });
    }
    const info = appDb
      .prepare(
        `INSERT INTO custom_foods (
          user_id, food_name, food_category, calories, protein, fats, carbs, fibre,
          sugar, saturated_fats, cholesterol, sodium, measure_name, measure_weight
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`
      )
      .run(
        owner.id,
        parsed.food_name,
        parsed.food_category,
        parsed.calories,
        parsed.protein,
        parsed.fats,
        parsed.carbs,
        parsed.fibre,
        parsed.sugar,
        parsed.saturated_fats,
        parsed.cholesterol,
        parsed.sodium,
        parsed.measure_name,
        parsed.measure_weight
      );
    item = appDb
      .prepare(
        `SELECT cf.*, u.name AS owner_name, u.email AS owner_email
         FROM custom_foods cf LEFT JOIN users u ON u.id = cf.user_id
         WHERE cf.id = ?`
      )
      .get(info.lastInsertRowid);
    await firestoreSync.upsertDoc('custom_foods', item);
  } else {
    item = await upsertGlobalBarcodeFood({
      ...parsed,
      source: 'admin',
    });
  }

  const reqId = Number(req.body?.request_id);
  if (Number.isInteger(reqId) && reqId > 0) {
    appDb.prepare('UPDATE food_requests SET status = ? WHERE id = ?').run('added', reqId);
    const updatedReq = appDb.prepare('SELECT * FROM food_requests WHERE id = ?').get(reqId);
    if (updatedReq) await firestoreSync.upsertDoc('food_requests', updatedReq);
  }

  return res.status(201).json({ ok: true, source, item });
});

router.put('/admin/foods/:source/:id', requireAdminSecret, async (req, res) => {
  const source = String(req.params.source || '').toLowerCase();
  const idNum = Math.abs(Math.trunc(Number(req.params.id)));
  if (!Number.isInteger(idNum) || idNum <= 0) {
    return res.status(400).json({ error: 'Invalid food id' });
  }
  if (!['global', 'custom'].includes(source)) {
    return res.status(400).json({ error: 'Only global and custom foods can be edited' });
  }

  const parsed = normalizeAdminFoodInput(req.body, source === 'custom' ? 'C' : 'PF');
  if (parsed.error) return res.status(400).json({ error: parsed.error });

  if (source === 'custom') {
    const existing = appDb.prepare('SELECT * FROM custom_foods WHERE id = ?').get(idNum);
    if (!existing) return res.status(404).json({ error: 'Custom food not found' });

    appDb
      .prepare(
        `UPDATE custom_foods SET
          food_name = ?, food_category = ?, calories = ?, protein = ?, fats = ?, carbs = ?, fibre = ?,
          sugar = ?, saturated_fats = ?, cholesterol = ?, sodium = ?,
          measure_name = ?, measure_weight = ?
         WHERE id = ?`
      )
      .run(
        parsed.food_name,
        parsed.food_category,
        parsed.calories,
        parsed.protein,
        parsed.fats,
        parsed.carbs,
        parsed.fibre,
        parsed.sugar,
        parsed.saturated_fats,
        parsed.cholesterol,
        parsed.sodium,
        parsed.measure_name,
        parsed.measure_weight,
        idNum
      );
    const updated = appDb
      .prepare(
        `SELECT cf.*, u.name AS owner_name, u.email AS owner_email
         FROM custom_foods cf LEFT JOIN users u ON u.id = cf.user_id
         WHERE cf.id = ?`
      )
      .get(idNum);
    await firestoreSync.upsertDoc('custom_foods', updated);
    return res.json({ ok: true, source: 'custom', item: updated });
  }

  const existing = appDb.prepare('SELECT * FROM global_foods_cache WHERE fdc_id = ?').get(idNum);
  if (!existing) return res.status(404).json({ error: 'Global food not found' });

  const item = await upsertGlobalBarcodeFood({
    fdc_id: existing.fdc_id,
    ...parsed,
    image_url: parsed.image_url ?? existing.image_url,
    source: existing.source || 'admin',
  });
  return res.json({ ok: true, source: 'global', item });
});

router.delete('/admin/foods/:source/:id', requireAdminSecret, async (req, res) => {
  const source = String(req.params.source || '').toLowerCase();
  const idNum = Math.abs(Math.trunc(Number(req.params.id)));
  if (!Number.isInteger(idNum) || idNum <= 0) {
    return res.status(400).json({ error: 'Invalid food id' });
  }
  if (source === 'base') {
    return res.status(400).json({ error: 'Base catalog SQLite foods are read-only; add/manage overrides in Global Catalog.' });
  }
  if (!['global', 'custom'].includes(source)) {
    return res.status(400).json({ error: 'Invalid food source' });
  }

  if (source === 'custom') {
    const existing = appDb.prepare('SELECT id, food_name FROM custom_foods WHERE id = ?').get(idNum);
    if (!existing) return res.status(404).json({ error: 'Custom food not found' });
    appDb.prepare('DELETE FROM custom_foods WHERE id = ?').run(idNum);
    await firestoreSync.deleteDoc('custom_foods', String(idNum));
    return res.json({ ok: true, source: 'custom', deleted_id: idNum, food_name: existing.food_name });
  }

  const existing = appDb.prepare('SELECT fdc_id, food_name FROM global_foods_cache WHERE fdc_id = ?').get(idNum);
  if (!existing) return res.status(404).json({ error: 'Global food not found' });
  appDb.prepare('DELETE FROM global_foods_cache WHERE fdc_id = ?').run(idNum);
  await firestoreSync.deleteDoc('global_foods_cache', String(idNum));
  return res.json({ ok: true, source: 'global', deleted_id: idNum, food_name: existing.food_name });
});

router.get('/admin/workouts', requireAdminSecret, (req, res) => {
  const q = String(req.query.q || '').trim();
  const category = String(req.query.category || '').trim();
  const limit = Math.min(Math.max(Number(req.query.limit) || 40, 1), 100);
  const offset = Math.max(Number(req.query.offset) || 0, 0);

  const conds = [];
  const params = [];
  if (q) {
    conds.push('(lower(name) LIKE lower(?) OR lower(activity_group) LIKE lower(?))');
    params.push(`%${q}%`, `%${q}%`);
  }
  if (category) {
    conds.push('lower(category) = lower(?)');
    params.push(category);
  }
  const where = conds.length ? `WHERE ${conds.join(' AND ')}` : '';
  const total = foodsDb.prepare(`SELECT COUNT(*) AS cnt FROM workout_workoutdb ${where}`).get(...params)?.cnt || 0;
  const items = foodsDb
    .prepare(
      `SELECT id, name, level, category, met, activity_group, distance_flag, reps_flag, description
       FROM workout_workoutdb
       ${where}
       ORDER BY id ASC
       LIMIT ? OFFSET ?`
    )
    .all(...params, limit, offset);
  return res.json({ total, limit, offset, items });
});

router.get('/admin/activity', requireAdminSecret, (req, res) => {
  const limit = Math.min(Math.max(Number(req.query.limit) || 40, 1), 100);
  const includeImages = req.query.include_images === 'true';

  const foodLogs = appDb
    .prepare(
      `SELECT fl.*, u.name AS user_name, u.email AS user_email
       FROM food_logs fl LEFT JOIN users u ON u.id = fl.user_id
       ORDER BY fl.id DESC LIMIT ?`
    )
    .all(limit);

  const workoutLogs = appDb
    .prepare(
      `SELECT wl.*, u.name AS user_name, u.email AS user_email
       FROM workout_logs wl LEFT JOIN users u ON u.id = wl.user_id
       ORDER BY wl.id DESC LIMIT ?`
    )
    .all(limit);

  const savedMeals = appDb
    .prepare(
      `SELECT m.*, u.name AS user_name, u.email AS user_email
       FROM my_meals m LEFT JOIN users u ON u.id = m.user_id
       ORDER BY m.id DESC LIMIT ?`
    )
    .all(limit);

  const fastingSessions = appDb
    .prepare(
      `SELECT fs.*, u.name AS user_name, u.email AS user_email
       FROM fasting_sessions fs LEFT JOIN users u ON u.id = fs.user_id
       ORDER BY fs.id DESC LIMIT ?`
    )
    .all(limit);

  const progressPhotos = appDb
    .prepare(
      `SELECT pp.id, pp.user_id, pp.diary_date, pp.weight_kg, pp.note, pp.created_at, pp.image_base64,
              u.name AS user_name, u.email AS user_email
       FROM progress_photos pp LEFT JOIN users u ON u.id = pp.user_id
       ORDER BY pp.id DESC LIMIT 20`
    )
    .all()
    .map((p) => ({
      id: p.id,
      user_id: p.user_id,
      user_name: p.user_name,
      user_email: p.user_email,
      diary_date: p.diary_date,
      weight_kg: p.weight_kg,
      note: p.note,
      created_at: p.created_at,
      image_size_bytes: Buffer.byteLength(p.image_base64 || '', 'utf8'),
      ...(includeImages ? { image_base64: p.image_base64 } : {}),
    }));

  return res.json({
    food_logs: foodLogs,
    workout_logs: workoutLogs,
    saved_meals: savedMeals,
    fasting_sessions: fastingSessions,
    progress_photos: progressPhotos,
  });
});

module.exports = router;
module.exports.sanitizeUser = sanitizeUser;
