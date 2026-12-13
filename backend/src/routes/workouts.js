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

const WORKOUT_GUIDES = {
  bench_press: {
    image_url: '/assets/workouts/bench_press.jpg',
    steps: [
      'Lie flat on bench with eyes under bar, feet planted, and shoulder blades pinched back.',
      'Grip bar just outside shoulder width and lower smoothly to mid-chest with elbows tucked ~45 deg.',
      'Drive bar upward to lockout while keeping glutes and upper back tight on bench.',
    ],
  },
  shoulder_press: {
    image_url: '/assets/workouts/shoulder_press.jpg',
    steps: [
      'Hold barbell at upper chest just outside shoulders with wrists stacked straight and core braced.',
      'Press bar vertically past chin and overhead, locking hips and ribs steady.',
      'Finish directly overhead over midfoot, then lower smoothly under control to start.',
    ],
  },
  push_ups: {
    image_url: '/assets/workouts/push_ups.jpg',
    steps: [
      'Set hands slightly wider than shoulders in a straight high plank with core and glutes engaged.',
      'Lower chest toward the floor keeping elbows angled back ~45 deg.',
      'Push the floor away cleanly back to full arm extension without sagging hips.',
    ],
  },
  triceps: {
    image_url: '/assets/workouts/triceps.jpg',
    steps: [
      'Stand or sit tall holding dumbbell overhead with both hands and elbows tucked forward.',
      'Bend at the elbows to lower weight cleanly behind head while keeping upper arms fixed.',
      'Extend arms overhead squeezing triceps at the top before repeating.',
    ],
  },
  lat_pulldown: {
    image_url: '/assets/workouts/lat_pulldown.jpg',
    steps: [
      'Lock thighs under pad, grip wide bar outside shoulders, and sit tall with slight chest lift.',
      'Pull elbows down toward ribs, bringing bar smoothly to upper collarbone.',
      'Control bar back upward to full lat stretch without swinging torso.',
    ],
  },
  pull_ups: {
    image_url: '/assets/workouts/pull_ups.jpg',
    steps: [
      'Start in a full dead hang gripping bar slightly wider than shoulders and engage lats.',
      'Drive elbows down and pull chest upward toward bar without kicking legs.',
      'Clear chin over bar cleanly, pause briefly, and lower smoothly under control.',
    ],
  },
  rowing: {
    image_url: '/assets/workouts/rowing.jpg',
    steps: [
      'Sit upright with knees slightly bent and grip handle with arms extended and flat spine.',
      'Pull handle toward lower ribs while squeezing shoulder blades cleanly together.',
      'Extend arms slowly back to start feeling full mid-back stretch.',
    ],
  },
  bicep_curl: {
    image_url: '/assets/workouts/bicep_curl.jpg',
    steps: [
      'Stand tall holding weights at sides with elbows pinned near ribs and palms forward.',
      'Curl weights smoothly upward without swinging shoulders or torso.',
      'Squeeze biceps at the top, then lower slowly for 2 seconds to full extension.',
    ],
  },
  squats: {
    image_url: '/assets/workouts/squats.jpg',
    steps: [
      'Set feet shoulder-width apart with toes slightly turned out and brace core tight.',
      'Sit hips back and bend knees cleanly until thighs are at least parallel to floor.',
      'Drive firmly through midfoot and heels back to tall standing lockout.',
    ],
  },
  lunges: {
    image_url: '/assets/workouts/lunges.jpg',
    steps: [
      'Stand tall in a split or balanced stance with chest up and core braced.',
      'Step and bend both knees cleanly to ~90 deg until back knee hovers near floor.',
      'Push firmly through front foot to return cleanly to standing start.',
    ],
  },
  leg_press: {
    image_url: '/assets/workouts/leg_press.jpg',
    steps: [
      'Place feet shoulder-width apart on sled with lower back and hips pressed flat into seat.',
      'Unlock safeties and lower sled cleanly until knees bend around ~90 degrees.',
      'Press platform smoothly through heels back up without snapping or locking knees.',
    ],
  },
  calf_raise: {
    image_url: '/assets/workouts/calf_raise.jpg',
    steps: [
      'Stand tall with balls of feet on edge of step or flat floor and legs straight.',
      'Lower heels slowly below parallel to get a full stretch along calves.',
      'Press explosively up onto toes, pause 1 second at top, and repeat smoothly.',
    ],
  },
  deadlifts: {
    image_url: '/assets/workouts/deadlifts.jpg',
    steps: [
      'Stand with midfoot under bar, hinge hips back, keep flat back and grip bar over shins.',
      'Brace core, pull slack out of bar, and drive floor away keeping bar close to legs.',
      'Stand tall squeezing glutes at lockout, then hinge hips smoothly back to lower.',
    ],
  },
  plank_tucks: {
    image_url: '/assets/workouts/plank_tucks.jpg',
    steps: [
      'Begin in a solid high plank with wrists stacked under shoulders and abs tight.',
      'Draw both knees smoothly toward chest while keeping hips low and controlled.',
      'Extend legs cleanly back to high plank without letting lower back dip.',
    ],
  },
  cardio_running: {
    image_url: '/assets/workouts/cardio_running.jpg',
    steps: [
      'Maintain tall posture with relaxed shoulders and slight forward lean from ankles.',
      'Land softly on midfoot beneath hips and drive elbows rhythmically back.',
      'Breathe steadily in an even cadence matching your target pace.',
    ],
  },
  yoga_flow: {
    image_url: '/assets/workouts/yoga_flow.jpg',
    steps: [
      'Ground feet firmly on mat, lengthen spine, and take 3 slow belly breaths.',
      'Inhale sweeping arms cleanly overhead without shrugging shoulders toward ears.',
      'Exhale hinging smoothly from hips into stretch/hold with relaxed neck.',
    ],
  },
};

const WORKOUT_ID_TO_GUIDE = {
  608: 'bench_press',
  632: 'shoulder_press',
  15: 'push_ups',
  329: 'triceps',
  330: 'triceps',
  2365: 'lat_pulldown',
  117: 'pull_ups',
  34: 'rowing',
  333: 'bicep_curl',
  334: 'bicep_curl',
  664: 'squats',
  118: 'squats',
  670: 'lunges',
  116: 'lunges',
  820: 'leg_press',
  694: 'calf_raise',
  774: 'calf_raise',
  628: 'deadlifts',
  278: 'plank_tucks',
  271: 'plank_tucks',
  280: 'plank_tucks',
  14: 'plank_tucks',
  120: 'triceps',
  123: 'push_ups',
  36: 'cardio_running',
  57: 'cardio_running',
  133: 'cardio_running',
  49: 'yoga_flow',
  50: 'yoga_flow',
  52: 'yoga_flow',
};

function resolveWorkoutVisual(workout) {
  const byId = WORKOUT_ID_TO_GUIDE[Number(workout?.id)];
  if (byId && WORKOUT_GUIDES[byId]) return WORKOUT_GUIDES[byId];

  const text = `${workout?.name || ''} ${workout?.activity_group || ''} ${workout?.category || ''}`.toLowerCase();
  if (text.includes('bench press') || text.includes('chest press') || text.includes('fly')) return WORKOUT_GUIDES.bench_press;
  if (text.includes('shoulder press') || text.includes('overhead press') || text.includes('military')) return WORKOUT_GUIDES.shoulder_press;
  if (text.includes('push up') || text.includes('push-up') || text.includes('pushup')) return WORKOUT_GUIDES.push_ups;
  if (text.includes('tricep') || text.includes('dip')) return WORKOUT_GUIDES.triceps;
  if (text.includes('lat pulldown') || text.includes('pulldown')) return WORKOUT_GUIDES.lat_pulldown;
  if (text.includes('pull up') || text.includes('pull-up') || text.includes('chin up')) return WORKOUT_GUIDES.pull_ups;
  if (text.includes('row')) return WORKOUT_GUIDES.rowing;
  if (text.includes('bicep') || text.includes('curl')) return WORKOUT_GUIDES.bicep_curl;
  if (text.includes('deadlift') || text.includes('rdl') || text.includes('hip thrust')) return WORKOUT_GUIDES.deadlifts;
  if (text.includes('leg press')) return WORKOUT_GUIDES.leg_press;
  if (text.includes('calf')) return WORKOUT_GUIDES.calf_raise;
  if (text.includes('lunge') || text.includes('step up')) return WORKOUT_GUIDES.lunges;
  if (text.includes('squat')) return WORKOUT_GUIDES.squats;
  if (text.includes('plank') || text.includes('crunch') || text.includes('ab ') || text.includes('core')) return WORKOUT_GUIDES.plank_tucks;
  if (text.includes('yoga') || text.includes('stretch') || text.includes('isometric') || text.includes('asana')) return WORKOUT_GUIDES.yoga_flow;
  return WORKOUT_GUIDES.cardio_running;
}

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
  {
    key: 'full_body',
    title: 'Full Body',
    subtitle: 'Balanced Compound Strength & Core',
    target_muscles: ['Legs', 'Chest', 'Back', 'Shoulders', 'Core'],
    exercises: [
      { workout_id: 664, sets: 3, reps: 8, duration_mins: 12, note: 'Lower body compound' },
      { workout_id: 608, sets: 3, reps: 10, duration_mins: 12, note: 'Horizontal chest push' },
      { workout_id: 2365, sets: 3, reps: 10, duration_mins: 10, note: 'Vertical back pull' },
      { workout_id: 632, sets: 3, reps: 10, duration_mins: 10, note: 'Overhead shoulder press' },
      { workout_id: 278, sets: 3, reps: 15, duration_mins: 6, note: 'Core finisher' },
    ],
  },
  {
    key: 'arms_core',
    title: 'Arms & Core',
    subtitle: 'Biceps, Triceps, Dips & Abs',
    target_muscles: ['Biceps', 'Triceps', 'Abs', 'Obliques'],
    exercises: [
      { workout_id: 333, sets: 4, reps: 12, duration_mins: 10, note: 'Barbell/Dumbbell curls' },
      { workout_id: 329, sets: 4, reps: 12, duration_mins: 10, note: 'Overhead triceps extension' },
      { workout_id: 120, sets: 3, reps: 10, duration_mins: 8, note: 'Bodyweight dips' },
      { workout_id: 14, sets: 3, reps: 20, duration_mins: 8, note: 'Controlled crunches' },
      { workout_id: 271, sets: 3, reps: 12, duration_mins: 8, note: 'Oblique side plank hold' },
    ],
  },
  {
    key: 'hiit_burn',
    title: 'HIIT & Fat Burn',
    subtitle: 'High-Output Conditioning & Cardio',
    target_muscles: ['Cardio', 'Full Body', 'Core'],
    exercises: [
      { workout_id: 57, sets: 4, reps: 0, duration_mins: 10, note: 'High-tempo rope skipping' },
      { workout_id: 123, sets: 4, reps: 15, duration_mins: 12, note: 'Calisthenics circuit' },
      { workout_id: 36, sets: 1, reps: 0, duration_mins: 15, note: 'Steady aerobic run' },
      { workout_id: 278, sets: 3, reps: 15, duration_mins: 8, note: 'Plank tucks finisher' },
    ],
  },
  {
    key: 'yoga_mobility',
    title: 'Yoga & Mobility',
    subtitle: 'Flexibility, Breath & Core Balance',
    target_muscles: ['Mobility', 'Spine', 'Core', 'Recovery'],
    exercises: [
      { workout_id: 52, sets: 3, reps: 6, duration_mins: 12, note: 'Surya Namaskar flow' },
      { workout_id: 50, sets: 1, reps: 0, duration_mins: 15, note: 'Dynamic Power Yoga' },
      { workout_id: 49, sets: 1, reps: 0, duration_mins: 12, note: 'Restorative Hatha Yoga' },
      { workout_id: 271, sets: 2, reps: 10, duration_mins: 6, note: 'Side plank balance' },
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
        const visual = resolveWorkoutVisual(w);
        return {
          ...item,
          name: w.name,
          level: w.level,
          category: w.category,
          activity_group: w.activity_group,
          met: calc.met,
          estimated_calories_burned: calc.caloriesBurned,
          image_url: visual.image_url,
          steps: visual.steps,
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

  let recentItems = [];
  if (!q && offset === 0) {
    const recentIds = appDb
      .prepare(
        `SELECT workout_id, MAX(id) AS last_id
         FROM workout_logs
         WHERE user_id = ?
         GROUP BY workout_id
         ORDER BY last_id DESC
         LIMIT 10`
      )
      .all(req.user.id)
      .map((r) => Number(r.workout_id));
    if (recentIds.length) {
      const placeholders = recentIds.map(() => '?').join(',');
      const rows = foodsDb
        .prepare(
          `SELECT id, name, level, category, met, activity_code, description, activity_group,
                  distance_flag, reps_flag, time_per_rep, linear_coeff, constant, square_coeff, cubic_coeff
           FROM workout_workoutdb
           WHERE id IN (${placeholders})`
        )
        .all(...recentIds);
      const byId = new Map(rows.map((r) => [Number(r.id), r]));
      recentItems = recentIds
        .map((id) => byId.get(id))
        .filter((r) => r && (!category || String(r.category || '').toLowerCase() === category.toLowerCase()))
        .map((item) => {
          const visual = resolveWorkoutVisual(item);
          return { ...item, image_url: visual.image_url, steps: visual.steps };
        });
    }
  }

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

  const catalogItems = foodsDb
    .prepare(
      `SELECT id, name, level, category, met, activity_code, description, activity_group,
              distance_flag, reps_flag, time_per_rep, linear_coeff, constant, square_coeff, cubic_coeff
       FROM workout_workoutdb
       WHERE ${where}
       ORDER BY ${orderClause}
       LIMIT ? OFFSET ?`
    )
    .all(...params, ...orderParams, limit, offset)
    .map((item) => {
      const visual = resolveWorkoutVisual(item);
      return {
        ...item,
        image_url: visual.image_url,
        steps: visual.steps,
      };
    });

  const seen = new Set();
  const items = [];
  for (const item of [...recentItems, ...catalogItems]) {
    if (seen.has(item.id)) continue;
    seen.add(item.id);
    items.push(item);
  }

  return res.json({ query: q, recent_count: recentItems.length, count: items.length, items });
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
