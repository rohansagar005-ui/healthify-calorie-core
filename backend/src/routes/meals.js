const express = require('express');
const { foodsDb, appDb, firestoreSync } = require('../db');
const { requireAuth } = require('../middleware/auth');
const { calculateFoodNutrition, resolveMealType, round2 } = require('../services/nutrition');

const router = express.Router();

function resolveItemNutrition(userId, item) {
  const quantity = Number(item.quantity || 1);
  if (item.is_custom_food) {
    const cf = appDb
      .prepare('SELECT * FROM custom_foods WHERE id = ? AND user_id = ?')
      .get(Number(item.food_id), userId);
    if (!cf) return null;
    const weight = Number(item.measure_weight || cf.measure_weight || 100);
    const nutr = calculateFoodNutrition(cf, quantity, weight);
    return {
      food_id: cf.id,
      is_custom_food: true,
      food_name: cf.food_name,
      measure_id: null,
      measure_name: item.measure_name || cf.measure_name || 'serve',
      measure_weight: weight,
      quantity,
      ...nutr,
    };
  }

  if (Number(item.food_id) < 0) {
    const gf = appDb
      .prepare('SELECT * FROM global_foods_cache WHERE fdc_id = ?')
      .get(Math.abs(Number(item.food_id)));
    if (!gf) return null;
    const weight = Number(item.measure_weight || gf.measure_weight || 100);
    const nutr = calculateFoodNutrition(gf, quantity, weight);
    return {
      food_id: Number(item.food_id),
      is_custom_food: false,
      food_name: gf.food_name,
      measure_id: null,
      measure_name: item.measure_name || gf.measure_name || 'serve',
      measure_weight: weight,
      quantity,
      ...nutr,
    };
  }

  const food = foodsDb
    .prepare(
      `SELECT fn.food_id, fn.food_name, f.calories, f.protein, f.fats, f.carbs, f.fibre
       FROM foods f JOIN foodnames_v2 fn ON fn.food_id = f._id
       WHERE f._id = ? LIMIT 1`
    )
    .get(Number(item.food_id));
  if (!food) return null;

  let measure = null;
  if (item.measure_id != null) {
    measure = foodsDb
      .prepare('SELECT * FROM foodmeasuretoweightmaps WHERE _id = ? AND food_id = ?')
      .get(Number(item.measure_id), Number(item.food_id));
  }
  if (!measure) {
    measure = foodsDb
      .prepare('SELECT * FROM foodmeasuretoweightmaps WHERE food_id = ? ORDER BY measure_rank ASC LIMIT 1')
      .get(Number(item.food_id));
  }
  const weight = Number(item.measure_weight || (measure ? measure.measure_weight : 100));
  const measureName = item.measure_name || (measure ? measure.measure_name : 'grams');
  const nutr = calculateFoodNutrition(food, quantity, weight);

  return {
    food_id: food.food_id,
    is_custom_food: false,
    food_name: food.food_name,
    measure_id: measure ? measure._id : null,
    measure_name: measureName,
    measure_weight: weight,
    quantity,
    ...nutr,
  };
}

router.get('/', requireAuth, (req, res) => {
  const rows = appDb
    .prepare('SELECT * FROM my_meals WHERE user_id = ? ORDER BY id DESC')
    .all(req.user.id);
  const meals = rows.map((r) => ({
    ...r,
    items: JSON.parse(r.items_json || '[]'),
  }));
  return res.json({ meals });
});

router.post('/', requireAuth, async (req, res) => {
  const { name, meal_type = 'L', items = [] } = req.body || {};
  if (!name || !Array.isArray(items) || items.length === 0) {
    return res.status(400).json({ error: 'name and non-empty items array are required' });
  }

  const resolvedItems = [];
  for (const raw of items) {
    const item = resolveItemNutrition(req.user.id, raw);
    if (!item) return res.status(404).json({ error: `Food ${raw.food_id} not found` });
    resolvedItems.push(item);
  }

  const totals = resolvedItems.reduce(
    (acc, it) => {
      acc.calories += it.calories;
      acc.protein += it.protein;
      acc.fats += it.fats;
      acc.carbs += it.carbs;
      acc.fibre += it.fibre;
      return acc;
    },
    { calories: 0, protein: 0, fats: 0, carbs: 0, fibre: 0 }
  );

  const mt = resolveMealType(meal_type);
  const info = appDb
    .prepare(
      `INSERT INTO my_meals (
        user_id, name, meal_type, items_json,
        total_calories, total_protein, total_fats, total_carbs, total_fibre
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`
    )
    .run(
      req.user.id,
      String(name).trim(),
      mt.mealType,
      JSON.stringify(resolvedItems),
      round2(totals.calories),
      round2(totals.protein),
      round2(totals.fats),
      round2(totals.carbs),
      round2(totals.fibre)
    );

  const created = appDb.prepare('SELECT * FROM my_meals WHERE id = ?').get(Number(info.lastInsertRowid));
  await firestoreSync.upsertDoc('my_meals', created);
  return res.status(201).json({ meal: { ...created, items: resolvedItems } });
});

router.post('/:id/log', requireAuth, async (req, res) => {
  const meal = appDb
    .prepare('SELECT * FROM my_meals WHERE id = ? AND user_id = ?')
    .get(Number(req.params.id), req.user.id);
  if (!meal) return res.status(404).json({ error: 'Saved meal not found' });

  const diaryDate = String(req.body?.diary_date || new Date().toISOString().slice(0, 10)).slice(0, 10);
  const mt = resolveMealType(req.body?.meal_type || meal.meal_type);
  const items = JSON.parse(meal.items_json || '[]');

  const insert = appDb.prepare(
    `INSERT INTO food_logs (
      user_id, diary_date, meal_type, meal_type_int, food_id, is_custom_food,
      food_name, measure_id, measure_name, measure_weight, quantity,
      calories, protein, fats, carbs, fibre
    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`
  );

  const insertedRows = [];
  for (const it of items) {
    const info = insert.run(
      req.user.id,
      diaryDate,
      mt.mealType,
      mt.mealTypeInt,
      it.food_id,
      it.is_custom_food ? 1 : 0,
      it.food_name,
      it.measure_id ?? null,
      it.measure_name,
      it.measure_weight,
      it.quantity,
      it.calories,
      it.protein,
      it.fats,
      it.carbs,
      it.fibre
    );
    const row = appDb.prepare('SELECT * FROM food_logs WHERE id = ?').get(Number(info.lastInsertRowid));
    if (row) insertedRows.push(row);
  }
  await Promise.all(insertedRows.map((r) => firestoreSync.upsertDoc('food_logs', r)));

  return res.status(201).json({ ok: true, logged_count: items.length, meal_type: mt.mealType });
});

router.delete('/:id', requireAuth, async (req, res) => {
  const info = appDb
    .prepare('DELETE FROM my_meals WHERE id = ? AND user_id = ?')
    .run(Number(req.params.id), req.user.id);
  if (info.changes === 0) return res.status(404).json({ error: 'Saved meal not found' });
  await firestoreSync.deleteDoc('my_meals', req.params.id);
  return res.json({ ok: true });
});

module.exports = router;
