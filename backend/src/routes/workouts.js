const fs = require('node:fs');
const path = require('node:path');
const express = require('express');
const { foodsDb, appDb, firestoreSync } = require('../db');
const { requireAuth } = require('../middleware/auth');
const { calculateWorkoutCaloriesBurned, round2 } = require('../services/nutrition');

const router = express.Router();

let cachedYogaGuidelines = [];
try {
  const yogaPath = path.join(__dirname, '..', '..', 'data', 'yoga_guidelines.json');
  if (fs.existsSync(yogaPath)) {
    cachedYogaGuidelines = JSON.parse(fs.readFileSync(yogaPath, 'utf8'));
  }
} catch (_) {}

const WORKOUT_SPLITS = [
  {
    key: 'push',
    title: 'Push',
    subtitle: 'Chest, Shoulders & Triceps',
    target_muscles: ['Chest', 'Front/Side Delts', 'Triceps'],
    exercises: [
      { workout_id: 608, sets: 4, reps: 10, duration_mins: 15, note: 'Flat compound press' },
      { workout_id: 632, sets: 3, reps: 10, duration_mins: 12, note: 'Overhead shoulder strength' },
      { workout_id: 15, sets: 3, reps: 15, duration_mins: 8, note: 'Bodyweight chest finisher' },
      { workout_id: 329, sets: 3, reps: 12, duration_mins: 10, note: 'Triceps isolation' },
    ],
  },
  {
    key: 'pull',
    title: 'Pull',
    subtitle: 'Back, Biceps & Rear Delts',
    target_muscles: ['Lats', 'Mid Back', 'Biceps'],
    exercises: [
      { workout_id: 2365, sets: 4, reps: 10, duration_mins: 12, note: 'Lat width & pull control' },
      { workout_id: 117, sets: 3, reps: 8, duration_mins: 10, note: 'Bodyweight vertical pull' },
      { workout_id: 34, sets: 1, reps: 0, duration_mins: 12, note: 'Horizontal pull & cardio' },
      { workout_id: 333, sets: 3, reps: 12, duration_mins: 10, note: 'Biceps hypertrophy' },
    ],
  },
  {
    key: 'legs',
    title: 'Legs',
    subtitle: 'Quads, Hamstrings & Calves',
    target_muscles: ['Quads', 'Glutes', 'Calves'],
    exercises: [
      { workout_id: 664, sets: 4, reps: 8, duration_mins: 15, note: 'Primary lower compound' },
      { workout_id: 670, sets: 3, reps: 10, duration_mins: 10, note: 'Unilateral leg drive' },
      { workout_id: 820, sets: 3, reps: 12, duration_mins: 10, note: 'Quad hypertrophy press' },
      { workout_id: 694, sets: 4, reps: 15, duration_mins: 8, note: 'Standing calf raises' },
    ],
  },
  {
    key: 'upper',
    title: 'Upper',
    subtitle: 'Full Upper Body Strength',
    target_muscles: ['Chest', 'Back', 'Shoulders', 'Arms'],
    exercises: [
      { workout_id: 608, sets: 3, reps: 10, duration_mins: 12, note: 'Chest press' },
      { workout_id: 2365, sets: 3, reps: 10, duration_mins: 12, note: 'Lat pulldown' },
      { workout_id: 632, sets: 3, reps: 10, duration_mins: 10, note: 'Shoulder press' },
      { workout_id: 334, sets: 3, reps: 12, duration_mins: 8, note: 'Biceps superset' },
      { workout_id: 330, sets: 3, reps: 12, duration_mins: 8, note: 'Triceps superset' },
    ],
  },
  {
    key: 'down',
    title: 'Down (Lower)',
    subtitle: 'Posterior Chain, Legs & Core',
    target_muscles: ['Hamstrings', 'Glutes', 'Quads', 'Core'],
    exercises: [
      { workout_id: 628, sets: 4, reps: 6, duration_mins: 15, note: 'Posterior chain hinge' },
      { workout_id: 118, sets: 3, reps: 15, duration_mins: 10, note: 'Squat volume' },
      { workout_id: 116, sets: 3, reps: 12, duration_mins: 10, note: 'Dynamic lunges' },
      { workout_id: 774, sets: 3, reps: 15, duration_mins: 7, note: 'Dumbbell calf raises' },
      { workout_id: 278, sets: 3, reps: 15, duration_mins: 8, note: 'Core stability finisher' },
    ],
  },
];

function todayIsoDate() {
  return new Date().toISOString().slice(0, 10);
}

function lookupBurnMapPerMin(weightKg, level) {
  const w = Math.round(Number(weightKg || 70));
  const lvl = String(level || '').toLowerCase();
  const intensity = lvl.includes('vigorous')
    ? 'Vigorous'
    : lvl.includes('circuit')
      ? 'Circuit Training'
      : 'Moderate';

  const row = foodsDb
    .prepare(
      `SELECT calories FROM calorieburnmap
       WHERE intensity = ? AND ? BETWEEN weight_lower_limit AND weight_upper_limit
       LIMIT 1`
    )
    .get(intensity, w);
  return row ? Number(row.calories) : null;
}

router.get('/yoga-guidelines', requireAuth, (_req, res) => {
  return res.json({ items: cachedYogaGuidelines });
});

router.get('/splits', requireAuth, (req, res) => {
  const user = appDb.prepare('SELECT * FROM users WHERE id = ?').get(req.user.id);
  const allIds = [...new Set(WORKOUT_SPLITS.flatMap((s) => s.exercises.map((e) => e.workout_id)))];
  const placeholders = allIds.map(() => '?').join(',');
  const rows = foodsDb
    .prepare(`SELECT * FROM workout_workoutdb WHERE id IN (${placeholders})`)
    .all(...allIds);
  const byId = new Map(rows.map((r) => [r.id, r]));

  const splits = WORKOUT_SPLITS.map((split) => {
    const exercises = split.exercises
      .map((item) => {
        const w = byId.get(item.workout_id);
        if (!w) return null;
        const burnMap = lookupBurnMapPerMin(user?.weight_kg, w.level);
        const calc = calculateWorkoutCaloriesBurned({
          workout: w,
          userProfile: user,
          durationMins: item.duration_mins,
          reps: item.sets * item.reps,
          calorieBurnMapPerMin: burnMap,
        });
        return {
          ...item,
          name: w.name,
          level: w.level,
          category: w.category,
          activity_group: w.activity_group,
          met: calc.met,
          estimated_calories_burned: calc.caloriesBurned,
        };
      })
      .filter(Boolean);

    const totalDuration = exercises.reduce((s, e) => s + Number(e.duration_mins || 0), 0);
    const totalCalories = round2(exercises.reduce((s, e) => s + Number(e.estimated_calories_burned || 0), 0));

    return {
      key: split.key,
      title: split.title,
      subtitle: split.subtitle,
      target_muscles: split.target_muscles,
      total_duration_mins: totalDuration,
      total_estimated_calories: totalCalories,
      exercises,
    };
  });

  return res.json({ splits });
});

router.post('/splits/:splitKey/log', requireAuth, async (req, res) => {
  const key = String(req.params.splitKey || '').toLowerCase();
  const split = WORKOUT_SPLITS.find((s) => s.key === key);
  if (!split) return res.status(404).json({ error: 'Workout split not found' });

  const date = String(req.body?.diary_date || todayIsoDate()).slice(0, 10);
  const user = appDb.prepare('SELECT * FROM users WHERE id = ?').get(req.user.id);
  const insert = appDb.prepare(
    `INSERT INTO workout_logs (
      user_id, diary_date, workout_id, workout_name, level, category,
      duration_mins, distance_km, reps, met, calories_burned
    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`
  );

  const created = [];
  for (const ex of split.exercises) {
    const w = foodsDb.prepare('SELECT * FROM workout_workoutdb WHERE id = ?').get(ex.workout_id);
    if (!w) continue;
    const burnMap = lookupBurnMapPerMin(user?.weight_kg, w.level);
    const totalReps = ex.sets * ex.reps;
    const calc = calculateWorkoutCaloriesBurned({
      workout: w,
      userProfile: user,
      durationMins: ex.duration_mins,
      reps: totalReps,
      calorieBurnMapPerMin: burnMap,
    });
    const info = insert.run(
      req.user.id,
      date,
      w.id,
      `${w.name} (${split.title})`,
      w.level || '',
      w.category || '',
      calc.durationMins,
      0,
      totalReps,
      calc.met,
      calc.caloriesBurned
    );
    created.push(appDb.prepare('SELECT * FROM workout_logs WHERE id = ?').get(Number(info.lastInsertRowid)));
  }
  await Promise.all(created.map((row) => firestoreSync.upsertDoc('workout_logs', row)));

  return res.status(201).json({ ok: true, split: split.key, logged_count: created.length, logs: created });
});

router.get('/search', requireAuth, (req, res) => {
  const q = String(req.query.q || '').trim();
  const category = req.query.category ? String(req.query.category).trim() : '';
  const limit = Math.min(Math.max(Number(req.query.limit || 30), 1), 60);
  const offset = Math.max(Number(req.query.offset || 0), 0);

  let where = '1=1';
  const params = [];
  if (q) {
    where += ' AND (name LIKE ? OR activity_group LIKE ? OR level LIKE ?)';
    params.push(`%${q}%`, `%${q}%`, `%${q}%`);
  }
  if (category) {
    where += ' AND lower(category) = lower(?)';
    params.push(category);
  }

  const orderClause = q
    ? `CASE WHEN lower(name) = lower(?) THEN 0 WHEN lower(name) LIKE lower(?) THEN 1 ELSE 2 END ASC, met DESC`
    : `CASE WHEN id <= 60 THEN 0 ELSE 1 END ASC, met DESC`;
  const orderParams = q ? [q, `${q}%`] : [];

  const items = foodsDb
    .prepare(
      `SELECT id, name, level, category, met, activity_code, description, activity_group,
              distance_flag, reps_flag, time_per_rep, linear_coeff, constant, square_coeff, cubic_coeff
       FROM workout_workoutdb
       WHERE ${where}
       ORDER BY ${orderClause}
       LIMIT ? OFFSET ?`
    )
    .all(...params, ...orderParams, limit, offset);

  return res.json({ query: q, count: items.length, items });
});

router.post('/calculate', requireAuth, (req, res) => {
  const { workout_id, duration_mins = 30, distance_km = 0, reps = 0 } = req.body || {};
  if (!workout_id) return res.status(400).json({ error: 'workout_id is required' });

  const workout = foodsDb.prepare('SELECT * FROM workout_workoutdb WHERE id = ?').get(Number(workout_id));
  if (!workout) return res.status(404).json({ error: 'Workout not found' });

  const user = appDb.prepare('SELECT * FROM users WHERE id = ?').get(req.user.id);
  const burnMap = lookupBurnMapPerMin(user?.weight_kg, workout.level);
  const result = calculateWorkoutCaloriesBurned({
    workout,
    userProfile: user,
    durationMins: Number(duration_mins),
    distanceKm: Number(distance_km),
    reps: Number(reps),
    calorieBurnMapPerMin: burnMap,
  });

  return res.json({
    workout_id: workout.id,
    name: workout.name,
    level: workout.level,
    category: workout.category,
    duration_mins: result.durationMins,
    met: result.met,
    calories_burned: result.caloriesBurned,
  });
});

router.get('/logs', requireAuth, (req, res) => {
  const date = String(req.query.date || todayIsoDate()).slice(0, 10);
  const logs = appDb
    .prepare('SELECT * FROM workout_logs WHERE user_id = ? AND diary_date = ? ORDER BY id DESC')
    .all(req.user.id, date);
  const totalBurned = logs.reduce((s, r) => s + Number(r.calories_burned || 0), 0);
  return res.json({ date, total_calories_burned: round2(totalBurned), logs });
});

router.post('/logs', requireAuth, async (req, res) => {
  const {
    diary_date = todayIsoDate(),
    workout_id,
    duration_mins = 30,
    distance_km = 0,
    reps = 0,
  } = req.body || {};
  if (!workout_id) return res.status(400).json({ error: 'workout_id is required' });

  const workout = foodsDb.prepare('SELECT * FROM workout_workoutdb WHERE id = ?').get(Number(workout_id));
  if (!workout) return res.status(404).json({ error: 'Workout not found' });

  const user = appDb.prepare('SELECT * FROM users WHERE id = ?').get(req.user.id);
  const burnMap = lookupBurnMapPerMin(user?.weight_kg, workout.level);
  const calc = calculateWorkoutCaloriesBurned({
    workout,
    userProfile: user,
    durationMins: Number(duration_mins),
    distanceKm: Number(distance_km),
    reps: Number(reps),
    calorieBurnMapPerMin: burnMap,
  });

  const info = appDb
    .prepare(
      `INSERT INTO workout_logs (
        user_id, diary_date, workout_id, workout_name, level, category,
        duration_mins, distance_km, reps, met, calories_burned
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`
    )
    .run(
      req.user.id,
      String(diary_date).slice(0, 10),
      workout.id,
      workout.name,
      workout.level || '',
      workout.category || '',
      calc.durationMins,
      Number(distance_km || 0),
      Number(reps || 0),
      calc.met,
      calc.caloriesBurned
    );

  const entry = appDb.prepare('SELECT * FROM workout_logs WHERE id = ?').get(Number(info.lastInsertRowid));
  await firestoreSync.upsertDoc('workout_logs', entry);
  return res.status(201).json({ entry });
});

router.delete('/logs/:id', requireAuth, async (req, res) => {
  const info = appDb
    .prepare('DELETE FROM workout_logs WHERE id = ? AND user_id = ?')
    .run(Number(req.params.id), req.user.id);
  if (info.changes === 0) return res.status(404).json({ error: 'Workout log not found' });
  await firestoreSync.deleteDoc('workout_logs', req.params.id);
  return res.json({ ok: true });
});

module.exports = router;
