const express = require('express');
const { appDb, firestoreSync } = require('../db');
const { requireAuth } = require('../middleware/auth');
const { calculateBmi, calculateStepsMetrics } = require('../services/nutrition');

const router = express.Router();

function todayIsoDate() {
  return new Date().toISOString().slice(0, 10);
}

router.get('/daily', requireAuth, (req, res) => {
  const date = String(req.query.date || todayIsoDate()).slice(0, 10);
  const user = appDb.prepare('SELECT * FROM users WHERE id = ?').get(req.user.id);
  if (!user) return res.status(404).json({ error: 'User not found' });

  const water = appDb
    .prepare('SELECT * FROM water_logs WHERE user_id = ? AND diary_date = ?')
    .get(req.user.id, date);

  const sleep = appDb
    .prepare('SELECT * FROM sleep_logs WHERE user_id = ? AND diary_date = ?')
    .get(req.user.id, date);

  const steps = appDb
    .prepare('SELECT * FROM steps_logs WHERE user_id = ? AND diary_date = ?')
    .get(req.user.id, date);

  const latestWeight = appDb
    .prepare('SELECT * FROM weight_logs WHERE user_id = ? ORDER BY diary_date DESC LIMIT 1')
    .get(req.user.id);

  const weightHistory = appDb
    .prepare('SELECT * FROM weight_logs WHERE user_id = ? ORDER BY diary_date DESC LIMIT 14')
    .all(req.user.id);

  const activeFasting = appDb
    .prepare('SELECT * FROM fasting_sessions WHERE user_id = ? AND is_active = 1 ORDER BY id DESC LIMIT 1')
    .get(req.user.id);

  const fastingHistory = appDb
    .prepare('SELECT * FROM fasting_sessions WHERE user_id = ? AND is_active = 0 ORDER BY id DESC LIMIT 10')
    .all(req.user.id);

  return res.json({
    date,
    water: {
      amount_ml: water ? water.amount_ml : 0,
      goal_ml: water ? water.goal_ml : user.water_goal_ml,
    },
    sleep: {
      duration_hours: sleep ? sleep.duration_hours : 0,
      goal_hours: user.sleep_goal_hours,
      bed_time: sleep ? sleep.bed_time : '23:00',
      wake_time: sleep ? sleep.wake_time : '07:00',
      quality: sleep ? sleep.quality : 'Good',
    },
    steps: {
      steps: steps ? steps.steps : 0,
      goal_steps: steps ? steps.goal_steps : user.steps_goal,
      distance_km: steps ? steps.distance_km : 0,
      calories_burned: steps ? steps.calories_burned : 0,
    },
    weight: {
      current_kg: latestWeight ? latestWeight.weight_kg : user.weight_kg,
      target_kg: user.target_weight_kg,
      bmi: latestWeight ? latestWeight.bmi : calculateBmi(user.weight_kg, user.height_cm),
      history: weightHistory,
    },
    fasting: {
      active: activeFasting || null,
      history: fastingHistory,
    },
  });
});

router.post('/water', requireAuth, async (req, res) => {
  const date = String(req.body?.diary_date || todayIsoDate()).slice(0, 10);
  const user = appDb.prepare('SELECT water_goal_ml FROM users WHERE id = ?').get(req.user.id);
  const existing = appDb
    .prepare('SELECT * FROM water_logs WHERE user_id = ? AND diary_date = ?')
    .get(req.user.id, date);

  let nextMl = 0;
  if (req.body?.delta_ml != null) {
    nextMl = Math.max(0, (existing ? existing.amount_ml : 0) + Number(req.body.delta_ml));
  } else if (req.body?.amount_ml != null) {
    nextMl = Math.max(0, Number(req.body.amount_ml));
  } else {
    return res.status(400).json({ error: 'Provide delta_ml or amount_ml' });
  }

  const goalMl = req.body?.goal_ml != null ? Math.max(500, Number(req.body.goal_ml)) : user.water_goal_ml;

  appDb
    .prepare(
      `INSERT INTO water_logs (user_id, diary_date, amount_ml, goal_ml, updated_at)
       VALUES (?, ?, ?, ?, datetime('now'))
       ON CONFLICT(user_id, diary_date) DO UPDATE SET
         amount_ml = excluded.amount_ml,
         goal_ml = excluded.goal_ml,
         updated_at = datetime('now')`
    )
    .run(req.user.id, date, Math.round(nextMl), Math.round(goalMl));

  const row = appDb
    .prepare('SELECT * FROM water_logs WHERE user_id = ? AND diary_date = ?')
    .get(req.user.id, date);
  await firestoreSync.upsertDoc('water_logs', row);
  return res.json({ water: row });
});

router.post('/weight', requireAuth, async (req, res) => {
  const date = String(req.body?.diary_date || todayIsoDate()).slice(0, 10);
  const weightKg = Number(req.body?.weight_kg);
  if (!weightKg || weightKg <= 0) return res.status(400).json({ error: 'Valid weight_kg is required' });

  const user = appDb.prepare('SELECT height_cm, target_weight_kg FROM users WHERE id = ?').get(req.user.id);
  const targetKg = req.body?.target_weight_kg != null ? Number(req.body.target_weight_kg) : user.target_weight_kg;
  const bmi = calculateBmi(weightKg, user.height_cm);
  const note = String(req.body?.note || '');

  appDb
    .prepare(
      `INSERT INTO weight_logs (user_id, diary_date, weight_kg, bmi, note)
       VALUES (?, ?, ?, ?, ?)
       ON CONFLICT(user_id, diary_date) DO UPDATE SET
         weight_kg = excluded.weight_kg,
         bmi = excluded.bmi,
         note = excluded.note`
    )
    .run(req.user.id, date, weightKg, bmi, note);

  appDb
    .prepare(`UPDATE users SET weight_kg = ?, target_weight_kg = ?, updated_at = datetime('now') WHERE id = ?`)
    .run(weightKg, targetKg, req.user.id);

  const savedWeight = appDb
    .prepare('SELECT * FROM weight_logs WHERE user_id = ? AND diary_date = ?')
    .get(req.user.id, date);
  const updatedUser = appDb.prepare('SELECT * FROM users WHERE id = ?').get(req.user.id);
  await Promise.all([
    firestoreSync.upsertDoc('weight_logs', savedWeight),
    firestoreSync.upsertDoc('users', updatedUser),
  ]);

  const history = appDb
    .prepare('SELECT * FROM weight_logs WHERE user_id = ? ORDER BY diary_date DESC LIMIT 14')
    .all(req.user.id);
  return res.json({ current_kg: weightKg, target_kg: targetKg, bmi, history });
});

router.post('/sleep', requireAuth, async (req, res) => {
  const date = String(req.body?.diary_date || todayIsoDate()).slice(0, 10);
  const durationHours = Number(req.body?.duration_hours);
  if (Number.isNaN(durationHours) || durationHours < 0 || durationHours > 24) {
    return res.status(400).json({ error: 'duration_hours must be between 0 and 24' });
  }
  const bedTime = String(req.body?.bed_time || '23:00');
  const wakeTime = String(req.body?.wake_time || '07:00');
  const quality = String(req.body?.quality || 'Good');

  appDb
    .prepare(
      `INSERT INTO sleep_logs (user_id, diary_date, duration_hours, bed_time, wake_time, quality, updated_at)
       VALUES (?, ?, ?, ?, ?, ?, datetime('now'))
       ON CONFLICT(user_id, diary_date) DO UPDATE SET
         duration_hours = excluded.duration_hours,
         bed_time = excluded.bed_time,
         wake_time = excluded.wake_time,
         quality = excluded.quality,
         updated_at = datetime('now')`
    )
    .run(req.user.id, date, durationHours, bedTime, wakeTime, quality);

  const row = appDb
    .prepare('SELECT * FROM sleep_logs WHERE user_id = ? AND diary_date = ?')
    .get(req.user.id, date);
  await firestoreSync.upsertDoc('sleep_logs', row);
  return res.json({ sleep: row });
});

router.post('/steps', requireAuth, async (req, res) => {
  const date = String(req.body?.diary_date || todayIsoDate()).slice(0, 10);
  const user = appDb.prepare('SELECT weight_kg, height_cm, steps_goal FROM users WHERE id = ?').get(req.user.id);
  const existing = appDb
    .prepare('SELECT * FROM steps_logs WHERE user_id = ? AND diary_date = ?')
    .get(req.user.id, date);

  let nextSteps = 0;
  if (req.body?.delta_steps != null) {
    nextSteps = Math.max(0, (existing ? existing.steps : 0) + Number(req.body.delta_steps));
  } else if (req.body?.steps != null) {
    nextSteps = Math.max(0, Number(req.body.steps));
  } else {
    return res.status(400).json({ error: 'Provide delta_steps or steps' });
  }

  const metrics = calculateStepsMetrics(nextSteps, user.weight_kg, user.height_cm);
  const goalSteps = req.body?.goal_steps != null ? Number(req.body.goal_steps) : user.steps_goal;

  appDb
    .prepare(
      `INSERT INTO steps_logs (user_id, diary_date, steps, goal_steps, distance_km, calories_burned, updated_at)
       VALUES (?, ?, ?, ?, ?, ?, datetime('now'))
       ON CONFLICT(user_id, diary_date) DO UPDATE SET
         steps = excluded.steps,
         goal_steps = excluded.goal_steps,
         distance_km = excluded.distance_km,
         calories_burned = excluded.calories_burned,
         updated_at = datetime('now')`
    )
    .run(req.user.id, date, metrics.steps, goalSteps, metrics.distanceKm, metrics.caloriesBurned);

  const row = appDb
    .prepare('SELECT * FROM steps_logs WHERE user_id = ? AND diary_date = ?')
    .get(req.user.id, date);
  await firestoreSync.upsertDoc('steps_logs', row);
  return res.json({ steps: row });
});

router.post('/fasting/start', requireAuth, async (req, res) => {
  const fastingHours = Number(req.body?.fasting_hours || 16);
  const eatingHours = 24 - fastingHours;
  const planName = String(req.body?.plan_name || `${fastingHours}:${eatingHours}`);
  const startedAt = req.body?.started_at ? new Date(req.body.started_at) : new Date();
  const targetEndAt = new Date(startedAt.getTime() + fastingHours * 3600 * 1000);

  const oldActive = appDb
    .prepare('SELECT id FROM fasting_sessions WHERE user_id = ? AND is_active = 1')
    .all(req.user.id);

  appDb.prepare('UPDATE fasting_sessions SET is_active = 0, ended_at = ? WHERE user_id = ? AND is_active = 1').run(
    new Date().toISOString(),
    req.user.id
  );

  const info = appDb
    .prepare(
      `INSERT INTO fasting_sessions (
        user_id, plan_name, fasting_hours, eating_hours, started_at, target_end_at, is_active
      ) VALUES (?, ?, ?, ?, ?, ?, 1)`
    )
    .run(
      req.user.id,
      planName,
      fastingHours,
      eatingHours,
      startedAt.toISOString(),
      targetEndAt.toISOString()
    );

  const session = appDb.prepare('SELECT * FROM fasting_sessions WHERE id = ?').get(Number(info.lastInsertRowid));
  if (firestoreSync.isEnabled()) {
    const syncList = [session];
    for (const prev of oldActive) {
      const r = appDb.prepare('SELECT * FROM fasting_sessions WHERE id = ?').get(prev.id);
      if (r) syncList.push(r);
    }
    await Promise.all(syncList.map((s) => firestoreSync.upsertDoc('fasting_sessions', s)));
  }
  return res.status(201).json({ session });
});

router.post('/fasting/end', requireAuth, async (req, res) => {
  const active = appDb
    .prepare('SELECT * FROM fasting_sessions WHERE user_id = ? AND is_active = 1 ORDER BY id DESC LIMIT 1')
    .get(req.user.id);
  if (!active) return res.status(404).json({ error: 'No active fasting session' });

  const now = new Date();
  const goalMet = now.getTime() >= new Date(active.target_end_at).getTime() ? 1 : 0;

  appDb
    .prepare('UPDATE fasting_sessions SET is_active = 0, ended_at = ?, is_goal_met = ? WHERE id = ?')
    .run(now.toISOString(), goalMet, active.id);

  const ended = appDb.prepare('SELECT * FROM fasting_sessions WHERE id = ?').get(active.id);
  await firestoreSync.upsertDoc('fasting_sessions', ended);
  return res.json({ session: ended });
});

// --- Daily Progress Photos ---
router.get('/progress-photos', requireAuth, (req, res) => {
  const photos = appDb
    .prepare(
      `SELECT id, user_id, diary_date, image_base64, weight_kg, note, created_at
       FROM progress_photos
       WHERE user_id = ?
       ORDER BY diary_date DESC, id DESC
       LIMIT 60`
    )
    .all(req.user.id);
  return res.json({ photos });
});

router.post('/progress-photos', requireAuth, async (req, res) => {
  const { image_base64, diary_date = todayIsoDate(), weight_kg = null, note = '' } = req.body || {};
  if (!image_base64 || String(image_base64).trim().length < 16) {
    return res.status(400).json({ error: 'Valid image_base64 photo is required' });
  }
  const date = String(diary_date).slice(0, 10);
  const info = appDb
    .prepare(
      `INSERT INTO progress_photos (user_id, diary_date, image_base64, weight_kg, note)
       VALUES (?, ?, ?, ?, ?)`
    )
    .run(req.user.id, date, String(image_base64), weight_kg != null ? Number(weight_kg) : null, String(note || '').trim());

  const photo = appDb.prepare('SELECT * FROM progress_photos WHERE id = ?').get(Number(info.lastInsertRowid));
  await firestoreSync.upsertDoc('progress_photos', photo);
  return res.status(201).json({ photo });
});

router.delete('/progress-photos/:id', requireAuth, async (req, res) => {
  const info = appDb
    .prepare('DELETE FROM progress_photos WHERE id = ? AND user_id = ?')
    .run(Number(req.params.id), req.user.id);
  if (info.changes === 0) return res.status(404).json({ error: 'Progress photo not found' });
  await firestoreSync.deleteDoc('progress_photos', req.params.id);
  return res.json({ ok: true });
});

// --- Streaks & Habit Badges (from APK gratification triggers) ---
router.get('/streaks', requireAuth, (req, res) => {
  const foodDaysRows = appDb
    .prepare('SELECT DISTINCT diary_date FROM food_logs WHERE user_id = ? ORDER BY diary_date DESC')
    .all(req.user.id);
  const foodDates = new Set(foodDaysRows.map((r) => r.diary_date));

  let currentStreak = 0;
  const cursor = new Date();
  for (let i = 0; i < 60; i++) {
    const iso = cursor.toISOString().slice(0, 10);
    if (foodDates.has(iso)) {
      currentStreak += 1;
    } else if (i > 0) {
      break;
    }
    cursor.setUTCDate(cursor.getUTCDate() - 1);
  }

  const waterDays = appDb
    .prepare('SELECT COUNT(*) AS cnt FROM water_logs WHERE user_id = ? AND amount_ml >= goal_ml')
    .get(req.user.id)?.cnt || 0;
  const workoutCount = appDb
    .prepare('SELECT COUNT(*) AS cnt FROM workout_logs WHERE user_id = ?')
    .get(req.user.id)?.cnt || 0;
  const photoCount = appDb
    .prepare('SELECT COUNT(*) AS cnt FROM progress_photos WHERE user_id = ?')
    .get(req.user.id)?.cnt || 0;

  const badges = [
    { key: 'first_bite', title: 'First Bite', unlocked: foodDates.size >= 1 },
    { key: 'streak_7', title: '7-Day Streak', unlocked: currentStreak >= 7 },
    { key: 'hydration_hero', title: 'Hydration Hero', unlocked: waterDays >= 1 },
    { key: 'workout_warrior', title: 'Iron Consistency', unlocked: workoutCount >= 3 },
    { key: 'transformation', title: 'Progress Snap', unlocked: photoCount >= 1 },
  ];

  return res.json({
    current_streak_days: currentStreak,
    total_logged_days: foodDates.size,
    water_goal_days: waterDays,
    workouts_completed: workoutCount,
    progress_photos_count: photoCount,
    badges,
  });
});

module.exports = router;
