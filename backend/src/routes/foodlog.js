const express = require('express');
const { foodsDb, appDb, firestoreSync } = require('../db');
const { requireAuth } = require('../middleware/auth');
const {
  MEAL_TYPES,
  MICRO_RDA_TARGETS,
  calculateFoodNutrition,
  getPFCFRatioBalance,
  resolveMealType,
  round2,
} = require('../services/nutrition');

const router = express.Router();

function todayIsoDate() {
  return new Date().toISOString().slice(0, 10);
}

function lookupFoodAndMeasure({ userId, foodId, isCustomFood, measureId, measureWeightOverride, measureNameOverride }) {
  if (isCustomFood) {
    const cf = appDb
      .prepare('SELECT * FROM custom_foods WHERE id = ? AND user_id = ?')
      .get(Number(foodId), userId);
    if (!cf) return null;
    const weight = measureWeightOverride ? Number(measureWeightOverride) : Number(cf.measure_weight || 100);
    const mName = measureNameOverride || cf.measure_name || 'serve';
    return {
      foodRow: cf,
      foodName: cf.food_name,
      measureId: null,
      measureName: mName,
      measureWeight: weight,
    };
  }

  if (Number(foodId) < 0) {
    const gf = appDb
      .prepare('SELECT * FROM global_foods_cache WHERE fdc_id = ?')
      .get(Math.abs(Number(foodId)));
    if (!gf) return null;
    const weight = measureWeightOverride ? Number(measureWeightOverride) : Number(gf.measure_weight || 100);
    const mName = measureNameOverride || gf.measure_name || 'serve';
    return {
      foodRow: gf,
      foodName: gf.food_name,
      measureId: null,
      measureName: mName,
      measureWeight: weight,
    };
  }

  const foodRow = foodsDb
    .prepare(
      `SELECT fn.food_id, fn.food_name, f.food_category, f.calories, f.protein, f.fats, f.carbs, f.fibre
       FROM foods f
       JOIN foodnames_v2 fn ON fn.food_id = f._id
       WHERE f._id = ?
       LIMIT 1`
    )
    .get(Number(foodId));
  if (!foodRow) return null;

  let measure = null;
  if (measureId != null) {
    measure = foodsDb
      .prepare('SELECT * FROM foodmeasuretoweightmaps WHERE _id = ? AND food_id = ?')
      .get(Number(measureId), Number(foodId));
  }
  if (!measure) {
    measure = foodsDb
      .prepare('SELECT * FROM foodmeasuretoweightmaps WHERE food_id = ? ORDER BY measure_rank ASC LIMIT 1')
      .get(Number(foodId));
  }

  const weight = measureWeightOverride
    ? Number(measureWeightOverride)
    : measure
      ? Number(measure.measure_weight)
      : 100;
  const mName = measureNameOverride || (measure ? measure.measure_name : 'grams');

  return {
    foodRow,
    foodName: foodRow.food_name,
    measureId: measure ? measure._id : null,
    measureName: mName,
    measureWeight: weight,
  };
}

router.get('/daily', requireAuth, (req, res) => {
  const date = String(req.query.date || todayIsoDate()).slice(0, 10);
  const user = appDb.prepare('SELECT * FROM users WHERE id = ?').get(req.user.id);
  if (!user) return res.status(404).json({ error: 'User not found' });

  const mealPrefs = appDb
    .prepare('SELECT * FROM user_meal_preferences WHERE user_id = ? ORDER BY meal_type_int ASC')
    .all(req.user.id);

  const prefMap = Object.fromEntries(mealPrefs.map((p) => [p.meal_type, p]));

  const logs = appDb
    .prepare(
      `SELECT * FROM food_logs
       WHERE user_id = ? AND diary_date = ?
       ORDER BY meal_type_int ASC, id ASC`
    )
    .all(req.user.id, date);

  const workoutBurnRow = appDb
    .prepare('SELECT COALESCE(SUM(calories_burned), 0) AS burned FROM workout_logs WHERE user_id = ? AND diary_date = ?')
    .get(req.user.id, date);
  const stepsBurnRow = appDb
    .prepare('SELECT COALESCE(calories_burned, 0) AS burned FROM steps_logs WHERE user_id = ? AND diary_date = ?')
    .get(req.user.id, date);

  const workoutCaloriesBurned = round2(workoutBurnRow?.burned || 0);
  const stepsCaloriesBurned = round2(stepsBurnRow?.burned || 0);
  const totalCaloriesBurned = round2(workoutCaloriesBurned + stepsCaloriesBurned);

  const totals = { calories: 0, protein: 0, fats: 0, carbs: 0, fibre: 0 };
  const microTotals = {
    sugar: 0,
    saturated_fats: 0,
    cholesterol: 0,
    sodium: 0,
    calcium: 0,
    iron: 0,
    vitamin_c: 0,
    vitamin_a: 0,
    magnesium: 0,
    zinc: 0,
  };

  for (const item of logs) {
    for (const k of Object.keys(microTotals)) {
      microTotals[k] += Number(item[k] || 0);
    }
  }
  for (const k of Object.keys(microTotals)) {
    microTotals[k] = round2(microTotals[k]);
  }

  const meals = MEAL_TYPES.map((mt) => {
    const pref = prefMap[mt.mealType];
    const items = logs.filter((l) => l.meal_type === mt.mealType);
    const mealTotals = items.reduce(
      (acc, item) => {
        acc.calories += item.calories;
        acc.protein += item.protein;
        acc.fats += item.fats;
        acc.carbs += item.carbs;
        acc.fibre += item.fibre;
        return acc;
      },
      { calories: 0, protein: 0, fats: 0, carbs: 0, fibre: 0 }
    );

    totals.calories += mealTotals.calories;
    totals.protein += mealTotals.protein;
    totals.fats += mealTotals.fats;
    totals.carbs += mealTotals.carbs;
    totals.fibre += mealTotals.fibre;

    return {
      meal_type: mt.mealType,
      meal_type_int: mt.mealTypeInt,
      display_name: mt.displayName,
      calorie_budget: pref ? pref.calories : Math.round(user.daily_calorie_budget * mt.defaultPercent),
      calories_consumed: round2(mealTotals.calories),
      protein: round2(mealTotals.protein),
      fats: round2(mealTotals.fats),
      carbs: round2(mealTotals.carbs),
      fibre: round2(mealTotals.fibre),
      entries: items,
    };
  });

  const roundedTotals = {
    calories: round2(totals.calories),
    protein: round2(totals.protein),
    fats: round2(totals.fats),
    carbs: round2(totals.carbs),
    fibre: round2(totals.fibre),
  };

  const netCalories = round2(roundedTotals.calories - totalCaloriesBurned);

  return res.json({
    date,
    budget: {
      calories: user.daily_calorie_budget,
      protein_g: user.protein_budget_g,
      carbs_g: user.carbs_budget_g,
      fats_g: user.fats_budget_g,
      fibre_g: user.fibre_budget_g,
    },
    consumed: roundedTotals,
    consumed_micros: microTotals,
    micro_targets: MICRO_RDA_TARGETS,
    burned: {
      workout_calories: workoutCaloriesBurned,
      steps_calories: stepsCaloriesBurned,
      total_calories: totalCaloriesBurned,
    },
    net_calories: netCalories,
    remaining_calories: round2(user.daily_calorie_budget - netCalories),
    pfcf: getPFCFRatioBalance(roundedTotals),
    meals,
  });
});

router.get('/history', requireAuth, (req, res) => {
  const days = Math.min(Math.max(Number(req.query.days || 7), 1), 30);
  const rows = appDb
    .prepare(
      `SELECT diary_date,
              ROUND(SUM(calories), 2) AS calories,
              ROUND(SUM(protein), 2) AS protein,
              ROUND(SUM(fats), 2) AS fats,
              ROUND(SUM(carbs), 2) AS carbs,
              ROUND(SUM(fibre), 2) AS fibre,
              COUNT(*) AS entry_count
       FROM food_logs
       WHERE user_id = ?
       GROUP BY diary_date
       ORDER BY diary_date DESC
       LIMIT ?`
    )
    .all(req.user.id, days);

  return res.json({ days, history: rows });
});

router.post('/', requireAuth, async (req, res) => {
  const {
    diary_date = todayIsoDate(),
    meal_type = 'B',
    food_id,
    is_custom_food = false,
    measure_id = null,
    measure_weight = null,
    measure_name = null,
    quantity = 1,
  } = req.body || {};

  if (food_id == null || Number(quantity) <= 0) {
    return res.status(400).json({ error: 'food_id and positive quantity are required' });
  }

  const resolved = lookupFoodAndMeasure({
    userId: req.user.id,
    foodId: food_id,
    isCustomFood: Boolean(is_custom_food),
    measureId: measure_id,
    measureWeightOverride: measure_weight,
    measureNameOverride: measure_name,
  });
  if (!resolved) return res.status(404).json({ error: 'Food not found' });

  const mt = resolveMealType(meal_type);
  const nutrition = calculateFoodNutrition(resolved.foodRow, Number(quantity), resolved.measureWeight);
  const m = nutrition.micros;

  const info = appDb
    .prepare(
      `INSERT INTO food_logs (
        user_id, diary_date, meal_type, meal_type_int, food_id, is_custom_food,
        food_name, measure_id, measure_name, measure_weight, quantity,
        calories, protein, fats, carbs, fibre,
        sugar, saturated_fats, cholesterol, sodium, calcium, iron, vitamin_c, vitamin_a, magnesium, zinc
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`
    )
    .run(
      req.user.id,
      String(diary_date).slice(0, 10),
      mt.mealType,
      mt.mealTypeInt,
      Number(food_id),
      is_custom_food ? 1 : 0,
      resolved.foodName,
      resolved.measureId,
      resolved.measureName,
      resolved.measureWeight,
      Number(quantity),
      nutrition.calories,
      nutrition.protein,
      nutrition.fats,
      nutrition.carbs,
      nutrition.fibre,
      m.sugar,
      m.saturated_fats,
      m.cholesterol,
      m.sodium,
      m.calcium,
      m.iron,
      m.vitamin_c,
      m.vitamin_a,
      m.magnesium,
      m.zinc
    );

  const entry = appDb.prepare('SELECT * FROM food_logs WHERE id = ?').get(Number(info.lastInsertRowid));
  await firestoreSync.upsertDoc('food_logs', entry);
  return res.status(201).json({ entry });
});

router.patch('/:id', requireAuth, async (req, res) => {
  const existing = appDb
    .prepare('SELECT * FROM food_logs WHERE id = ? AND user_id = ?')
    .get(Number(req.params.id), req.user.id);
  if (!existing) return res.status(404).json({ error: 'Food log entry not found' });

  const quantity = req.body?.quantity != null ? Number(req.body.quantity) : existing.quantity;
  if (quantity <= 0) return res.status(400).json({ error: 'quantity must be > 0' });

  const mt = req.body?.meal_type != null ? resolveMealType(req.body.meal_type) : resolveMealType(existing.meal_type);
  const resolved = lookupFoodAndMeasure({
    userId: req.user.id,
    foodId: existing.food_id,
    isCustomFood: Boolean(existing.is_custom_food),
    measureId: req.body?.measure_id !== undefined ? req.body.measure_id : existing.measure_id,
    measureWeightOverride: req.body?.measure_weight ?? existing.measure_weight,
    measureNameOverride: req.body?.measure_name ?? existing.measure_name,
  });

  if (!resolved) return res.status(404).json({ error: 'Referenced food no longer exists' });

  const nutrition = calculateFoodNutrition(resolved.foodRow, quantity, resolved.measureWeight);
  const m = nutrition.micros;

  appDb
    .prepare(
      `UPDATE food_logs SET
        meal_type = ?, meal_type_int = ?, measure_id = ?, measure_name = ?,
        measure_weight = ?, quantity = ?, calories = ?, protein = ?, fats = ?,
        carbs = ?, fibre = ?, sugar = ?, saturated_fats = ?, cholesterol = ?,
        sodium = ?, calcium = ?, iron = ?, vitamin_c = ?, vitamin_a = ?,
        magnesium = ?, zinc = ?
       WHERE id = ? AND user_id = ?`
    )
    .run(
      mt.mealType,
      mt.mealTypeInt,
      resolved.measureId,
      resolved.measureName,
      resolved.measureWeight,
      quantity,
      nutrition.calories,
      nutrition.protein,
      nutrition.fats,
      nutrition.carbs,
      nutrition.fibre,
      m.sugar,
      m.saturated_fats,
      m.cholesterol,
      m.sodium,
      m.calcium,
      m.iron,
      m.vitamin_c,
      m.vitamin_a,
      m.magnesium,
      m.zinc,
      existing.id,
      req.user.id
    );

  const updated = appDb.prepare('SELECT * FROM food_logs WHERE id = ?').get(existing.id);
  await firestoreSync.upsertDoc('food_logs', updated);
  return res.json({ entry: updated });
});

router.delete('/:id', requireAuth, async (req, res) => {
  const info = appDb
    .prepare('DELETE FROM food_logs WHERE id = ? AND user_id = ?')
    .run(Number(req.params.id), req.user.id);
  if (info.changes === 0) return res.status(404).json({ error: 'Food log entry not found' });
  await firestoreSync.deleteDoc('food_logs', req.params.id);
  return res.json({ ok: true });
});

module.exports = router;
