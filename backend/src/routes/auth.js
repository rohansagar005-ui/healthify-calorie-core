const crypto = require('node:crypto');
const express = require('express');
const bcrypt = require('bcryptjs');
const jwt = require('jsonwebtoken');
const { appDb, firestoreSync } = require('../db');
const config = require('../config');
const { requireAuth } = require('../middleware/auth');
const { calculateBmrAndBudget } = require('../services/nutrition');
const { hasEmailProvider, deliverEmail } = require('../services/mailer');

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

router.delete('/account', requireAuth, async (req, res) => {
  try {
    const userId = req.user.id;
    const current = appDb.prepare('SELECT * FROM users WHERE id = ?').get(userId);
    if (!current) return res.status(404).json({ error: 'User not found' });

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

    return res.json({ ok: true, deleted_user_id: userId });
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

module.exports = router;
module.exports.sanitizeUser = sanitizeUser;
