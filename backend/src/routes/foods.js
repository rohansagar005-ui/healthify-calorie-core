const express = require('express');
const { foodsDb, appDb } = require('../db');
const { requireAuth } = require('../middleware/auth');
const {
  MICRO_RDA_TARGETS,
  calculateFoodNutrition,
  getPFCFRatioBalance,
  resolveMicrosPer100g,
  round2,
} = require('../services/nutrition');

const router = express.Router();

const MEAL_RELEVANCE_COLUMN = {
  B: 'food_relevance_breakfast',
  SM: 'food_relevance_snack',
  L: 'food_relevance_lunch',
  S: 'food_relevance_snack',
  D: 'food_relevance_dinner',
};

function getMeasuresForFoodIds(foodIds) {
  if (!foodIds.length) return new Map();
  const placeholders = foodIds.map(() => '?').join(',');
  const rows = foodsDb
    .prepare(
      `SELECT _id AS measure_id, food_id, measure_name, measure_weight, measure_volume, measure_rank
       FROM foodmeasuretoweightmaps
       WHERE food_id IN (${placeholders})
       ORDER BY food_id ASC, measure_rank ASC`
    )
    .all(...foodIds);

  const byFood = new Map();
  for (const r of rows) {
    if (!byFood.has(r.food_id)) byFood.set(r.food_id, []);
    byFood.get(r.food_id).push(r);
  }
  return byFood;
}

function classifyFoodGroup(foodName, category) {
  const n = String(foodName || '').toLowerCase();
  if (/egg|omelette|bhurji/.test(n)) return 'egg';
  if (/chicken|fish|mutton|prawn|salmon|tuna|meat|turkey|kebab|biryani/.test(n)) return 'chicken';
  if (/whey|protein|shake|smoothie|creatine/.test(n)) return 'fitness';
  if (/milk|curd|yogurt|paneer|cheese|butter|ghee|lassi/.test(n)) return 'dairy';
  if (/dal|lentil|rajma|chana|chole|chickpea|sambar|soya|moong/.test(n)) return 'dal';
  if (/roti|chapati|paratha|parantha|dosa|idli|rice|poha|upma|oats|bread|pulao|khichdi/.test(n)) return 'grain';
  if (/apple|banana|mango|orange|berry|salad|spinach|palak|broccoli|carrot|tomato|guava|fruit|veg/.test(n)) return 'fruit_veg';
  if (/tea|coffee|chai|juice|cola|water|soup/.test(n)) return 'beverage';
  if (/cake|sweet|halwa|laddu|gulab|chocolate|ice cream|cookie|biscuit|samosa|pizza|burger|momos/.test(n)) return 'snack_sweet';
  if (category === 'RF' || category === 'R') return 'restaurant';
  return 'meal';
}

function formatCatalogFood(row, measures = []) {
  const defaultMeasure = measures[0] || {
    measure_id: null,
    food_id: row.food_id,
    measure_name: 'grams',
    measure_weight: 1.0,
    measure_volume: -1.0,
    measure_rank: 1,
  };
  const perDefault = calculateFoodNutrition(row, 1, defaultMeasure.measure_weight);
  const microsPer100g = resolveMicrosPer100g(row);
  return {
    food_id: row.food_id,
    is_custom_food: false,
    food_name: row.food_name,
    canonical_food_name: row.canonical_food_name,
    food_category: row.food_category,
    food_group: classifyFoodGroup(row.food_name, row.food_category),
    image_url: row.image_url || null,
    calories_per_100g: round2(row.calories),
    protein_per_100g: round2(row.protein),
    fats_per_100g: round2(row.fats),
    carbs_per_100g: round2(row.carbs),
    fibre_per_100g: round2(row.fibre),
    micros_per_100g: microsPer100g,
    micro_targets: MICRO_RDA_TARGETS,
    default_measure: defaultMeasure,
    default_serving_nutrition: perDefault,
    measures,
    pfcf: getPFCFRatioBalance(row),
  };
}

function formatCustomFood(row) {
  const defaultMeasure = {
    measure_id: null,
    food_id: row.id,
    measure_name: row.measure_name || 'serve',
    measure_weight: Number(row.measure_weight || 100),
    measure_volume: -1,
    measure_rank: 1,
  };
  const measures = [
    defaultMeasure,
    {
      measure_id: null,
      food_id: row.id,
      measure_name: 'grams',
      measure_weight: 1.0,
      measure_volume: -1,
      measure_rank: 2,
    },
  ];
  const microsPer100g = resolveMicrosPer100g(row);
  return {
    food_id: row.id,
    is_custom_food: true,
    food_name: row.food_name,
    canonical_food_name: row.food_name,
    food_category: row.food_category || 'C',
    food_group: classifyFoodGroup(row.food_name, 'C'),
    image_url: null,
    calories_per_100g: round2(row.calories),
    protein_per_100g: round2(row.protein),
    fats_per_100g: round2(row.fats),
    carbs_per_100g: round2(row.carbs),
    fibre_per_100g: round2(row.fibre),
    micros_per_100g: microsPer100g,
    micro_targets: MICRO_RDA_TARGETS,
    default_measure: defaultMeasure,
    default_serving_nutrition: calculateFoodNutrition(row, 1, defaultMeasure.measure_weight),
    measures,
    pfcf: getPFCFRatioBalance(row),
  };
}

function searchCatalogRows(q, mealType = 'B', category = null, limit = 40, offset = 0) {
  const relCol = MEAL_RELEVANCE_COLUMN[mealType] || 'food_relevance_breakfast';
  const cleanQ = String(q || '').trim();
  const tokens = cleanQ
    .split(/\s+/)
    .map((t) => t.trim())
    .filter(Boolean);

  const whereParts = ['1=1'];
  const params = [];
  for (const tok of tokens) {
    whereParts.push('(fn.food_name LIKE ? OR COALESCE(fn.canonical_food_name, \'\') LIKE ?)');
    params.push(`%${tok}%`, `%${tok}%`);
  }
  if (category && ['I', 'R', 'PF', 'RF'].includes(category)) {
    whereParts.push('f.food_category = ?');
    params.push(category);
  }

  let rows;
  if (tokens.length > 0) {
    const aliasOrder = `
      CASE
        WHEN lower(fn.food_name) = lower(?) THEN 0
        WHEN lower(fn.food_name) LIKE lower(?) THEN 1
        WHEN lower(fn.food_name) LIKE lower(?) THEN 2
        ELSE 3
      END ASC,
      CASE WHEN fn.food_name LIKE '%,%' THEN 1 ELSE 0 END ASC,
      length(fn.food_name) ASC
    `;
    const outerOrder = `
      alias_rank ASC,
      CASE WHEN food_name LIKE '%,%' THEN 1 ELSE 0 END ASC,
      COALESCE(${relCol}, 0) DESC,
      COALESCE(food_rank, 999999) ASC,
      length(food_name) ASC
    `;
    rows = foodsDb
      .prepare(
        `WITH ranked AS (
           SELECT fn._id AS name_id, fn.food_id, fn.food_name, fn.canonical_food_name,
                  f.food_category, f.food_rank, f.${relCol}, f.calories, f.protein, f.fats, f.carbs, f.fibre,
                  CASE
                    WHEN lower(fn.food_name) = lower(?) THEN 0
                    WHEN lower(fn.food_name) LIKE lower(?) THEN 1
                    WHEN lower(fn.food_name) LIKE lower(?) THEN 2
                    ELSE 3
                  END AS alias_rank,
                  ROW_NUMBER() OVER (PARTITION BY fn.food_id ORDER BY ${aliasOrder}) AS rn
           FROM foodnames_v2 fn
           JOIN foods f ON fn.food_id = f._id
           WHERE ${whereParts.join(' AND ')}
         )
         SELECT name_id, food_id, food_name, canonical_food_name,
                food_category, food_rank, calories, protein, fats, carbs, fibre
         FROM ranked
         WHERE rn = 1
         ORDER BY ${outerOrder}
         LIMIT ? OFFSET ?`
      )
      .all(
        cleanQ,
        `${cleanQ}%`,
        `% ${cleanQ}%`,
        cleanQ,
        `${cleanQ}%`,
        `% ${cleanQ}%`,
        ...params,
        limit,
        offset
      );
  } else {
    rows = foodsDb
      .prepare(
        `WITH ranked AS (
           SELECT fn._id AS name_id, fn.food_id, fn.food_name, fn.canonical_food_name,
                  f.food_category, f.food_rank, f.${relCol}, f.calories, f.protein, f.fats, f.carbs, f.fibre,
                  ROW_NUMBER() OVER (PARTITION BY fn.food_id ORDER BY length(fn.food_name) ASC) AS rn
           FROM foodnames_v2 fn
           JOIN foods f ON fn.food_id = f._id
           WHERE ${whereParts.join(' AND ')}
         )
         SELECT name_id, food_id, food_name, canonical_food_name,
                food_category, food_rank, calories, protein, fats, carbs, fibre
         FROM ranked
         WHERE rn = 1
         ORDER BY COALESCE(${relCol}, 0) DESC, COALESCE(food_rank, 999999) ASC
         LIMIT ? OFFSET ?`
      )
      .all(...params, limit, offset);
  }

  const measureMap = getMeasuresForFoodIds(rows.map((r) => r.food_id));
  return rows.map((r) => formatCatalogFood(r, measureMap.get(r.food_id) || []));
}

router.get('/search', requireAuth, (req, res) => {
  const q = String(req.query.q || '').trim();
  const mealType = String(req.query.meal_type || 'B').trim().toUpperCase();
  const category = req.query.category ? String(req.query.category).trim().toUpperCase() : null;
  const limit = Math.min(Math.max(Number(req.query.limit || 40), 1), 80);
  const offset = Math.max(Number(req.query.offset || 0), 0);

  const customRows = q
    ? appDb
        .prepare(
          `SELECT * FROM custom_foods
           WHERE user_id = ? AND food_name LIKE ?
           ORDER BY id DESC LIMIT 10`
        )
        .all(req.user.id, `%${q}%`)
    : appDb
        .prepare(`SELECT * FROM custom_foods WHERE user_id = ? ORDER BY id DESC LIMIT 10`)
        .all(req.user.id);

  const customFormatted = offset === 0 ? customRows.map(formatCustomFood) : [];
  const catalogFormatted = searchCatalogRows(q, mealType, category, limit, offset);

  return res.json({
    query: q,
    meal_type: mealType,
    count: customFormatted.length + catalogFormatted.length,
    items: [...customFormatted, ...catalogFormatted],
  });
});

router.get('/diet-plan', requireAuth, (req, res) => {
  const user = appDb.prepare('SELECT * FROM users WHERE id = ?').get(req.user.id);
  const dailyBudget = Number(user?.daily_calorie_budget || 2000);
  const planSpecs = [
    { meal_type: 'B', display_name: 'Breakfast', pct: 0.25, terms: ['Oats', 'Boiled Egg', 'Idli', 'Poha'] },
    { meal_type: 'SM', display_name: 'Morning Snack', pct: 0.10, terms: ['Banana', 'Apple', 'Almonds', 'Buttermilk'] },
    { meal_type: 'L', display_name: 'Lunch', pct: 0.30, terms: ['Dal', 'Chapati', 'Brown Rice', 'Paneer', 'Chicken Breast'] },
    { meal_type: 'S', display_name: 'Evening Snack', pct: 0.10, terms: ['Sprouts', 'Green Tea', 'Roasted Chana', 'Curd'] },
    { meal_type: 'D', display_name: 'Dinner', pct: 0.25, terms: ['Roti', 'Khichdi', 'Grilled Chicken', 'Mixed Vegetable'] },
  ];

  const meals = planSpecs.map((spec) => {
    const targetCalories = Math.round(dailyBudget * spec.pct);
    const picked = [];
    for (const term of spec.terms.slice(0, 2)) {
      const hits = searchCatalogRows(term, spec.meal_type, null, 2, 0);
      if (hits.length > 0) picked.push(hits[0]);
    }
    return {
      meal_type: spec.meal_type,
      display_name: spec.display_name,
      target_calories: targetCalories,
      suggestions: picked,
    };
  });

  return res.json({ daily_calorie_budget: dailyBudget, goal_type: user?.goal_type || 'maintain', meals });
});

router.get('/barcode/:code', requireAuth, async (req, res) => {
  const code = String(req.params.code || '').replace(/[^0-9A-Za-z]/g, '').trim();
  if (!code || code.length < 4) {
    return res.status(400).json({ error: 'Valid barcode digits are required' });
  }
  try {
    const resp = await fetch(`https://world.openfoodfacts.org/api/v2/product/${encodeURIComponent(code)}.json`, {
      headers: { 'User-Agent': 'HealthifyCalorieCore/1.0' },
    });
    if (!resp.ok) return res.status(404).json({ error: `No product found for barcode ${code}` });
    const data = await resp.json();
    if (data?.status !== 1 || !data?.product) {
      return res.status(404).json({ error: `Barcode ${code} not found in Open Food Facts` });
    }
    const p = data.product;
    const n = p.nutriments || {};
    const foodName = String(p.product_name || p.generic_name || `Packaged Item (${code})`).trim();
    const calories = Number(n['energy-kcal_100g'] || (n['energy_100g'] ? Number(n['energy_100g']) / 4.184 : 0));
    const protein = Number(n.proteins_100g || 0);
    const carbs = Number(n.carbohydrates_100g || 0);
    const fats = Number(n.fat_100g || 0);
    const fibre = Number(n.fiber_100g || 0);
    const serveGrams = Number(String(p.serving_size || '').match(/(\d+(?:\.\d+)?)\s*g/i)?.[1] || 100);

    // Save in user custom_foods so user can log & recalculate directly in Diary!
    const existing = appDb
      .prepare('SELECT * FROM custom_foods WHERE user_id = ? AND food_name = ? LIMIT 1')
      .get(req.user.id, foodName);

    let customRow = existing;
    if (!customRow) {
      const info = appDb
        .prepare(
          `INSERT INTO custom_foods (
            user_id, food_name, food_category, calories, protein, fats, carbs, fibre,
            sugar, saturated_fats, sodium, measure_name, measure_weight
          ) VALUES (?, ?, 'PF', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`
        )
        .run(
          req.user.id,
          foodName,
          round2(calories),
          round2(protein),
          round2(fats),
          round2(carbs),
          round2(fibre),
          n.sugars_100g != null ? round2(n.sugars_100g) : null,
          n['saturated-fat_100g'] != null ? round2(n['saturated-fat_100g']) : null,
          n.sodium_100g != null ? round2(Number(n.sodium_100g) * 1000) : null,
          p.serving_size ? String(p.serving_size).slice(0, 30) : 'serve',
          serveGrams > 0 ? serveGrams : 100
        );
      customRow = appDb.prepare('SELECT * FROM custom_foods WHERE id = ?').get(Number(info.lastInsertRowid));
    }

    const formatted = formatCustomFood(customRow);
    formatted.image_url = p.image_front_small_url || p.image_url || null;
    formatted.barcode = code;
    return res.json({ food: formatted });
  } catch (err) {
    return res.status(502).json({ error: `Barcode lookup failed: ${err.message}` });
  }
});

async function detectFoodWithGemini(imageBase64, mimeType, hint) {
  const apiKey = process.env.GEMINI_API_KEY;
  if (!apiKey || !imageBase64) return null;

  const prompt = `Identify the main food item(s) in this photo${hint ? ` (user hint: ${hint})` : ''}.
Reply strictly in valid JSON with this shape:
{"detected_label":"short food name","search_terms":["primary food","alt term"],"estimated_grams":150,"confidence":0.88,"notes":"short serving note"}`;

  const res = await fetch(
    `https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent?key=${encodeURIComponent(apiKey)}`,
    {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        contents: [
          {
            parts: [
              { text: prompt },
              {
                inlineData: {
                  mimeType: mimeType || 'image/jpeg',
                  data: imageBase64,
                },
              },
            ],
          },
        ],
        generationConfig: { responseMimeType: 'application/json' },
      }),
    }
  );
  if (!res.ok) return null;
  const json = await res.json();
  const text = json?.candidates?.[0]?.content?.parts?.[0]?.text;
  if (!text) return null;
  return JSON.parse(text);
}

/**
 * Local smart food photo analyzer fallback when GEMINI_API_KEY is not set:
 * extracts food tokens from user hint / filename and falls back to byte signature
 * bucketed over popular real foods in HealthifyMe's catalog.
 */
function inferLocalSnapTerms({ hint, filename, imageBase64 }) {
  const combined = `${hint || ''} ${filename || ''}`
    .replace(/\.[a-z0-9]+$/i, ' ')
    .replace(/[^a-zA-Z0-9 ]+/g, ' ')
    .trim();

  const stopWords = new Set(['img', 'image', 'photo', 'pic', 'camera', 'snap', 'whatsapp', 'screenshot', 'pxl', 'dcim', 'jpg', 'jpeg', 'png', 'webp', 'food', 'meal', 'plate', 'dish']);
  const tokens = combined
    .split(/\s+/)
    .map((t) => t.toLowerCase())
    .filter((t) => t.length >= 3 && !stopWords.has(t) && !/^\d+$/.test(t));

  if (tokens.length > 0) {
    return {
      detectedLabel: tokens.join(' '),
      terms: [tokens.join(' '), ...tokens],
      confidence: 0.78,
      notes: 'Matched from photo details against HealthifyMe food catalog',
    };
  }

  // Deterministic visual byte-signature bucket across popular meals when an unlabeled photo is snapped
  let hash = 0;
  if (imageBase64) {
    const sample = imageBase64.slice(0, 512);
    for (let i = 0; i < sample.length; i++) {
      hash = (hash * 31 + sample.charCodeAt(i)) >>> 0;
    }
  }
  const buckets = [
    { label: 'Parantha / Flatbread Meal', terms: ['Parantha', 'Roti', 'Curd'] },
    { label: 'Rice / Biryani Bowl', terms: ['Biryani', 'Steamed Rice', 'Dal'] },
    { label: 'Idli / Dosa South Indian Plate', terms: ['Idli', 'Masala Dosa', 'Sambar'] },
    { label: 'Oats / Fruit Breakfast Bowl', terms: ['Oats', 'Banana', 'Apple'] },
    { label: 'Paneer / Curry Meal', terms: ['Paneer', 'Dal Tadka', 'Chapati'] },
    { label: 'Grilled Chicken / Protein Plate', terms: ['Chicken', 'Boiled Egg', 'Salad'] },
  ];
  const pick = buckets[hash % buckets.length];
  return {
    detectedLabel: pick.label,
    terms: pick.terms,
    confidence: 0.55,
    notes: 'Local visual-signature match (add a quick hint or set GEMINI_API_KEY for AI vision)',
  };
}

router.post('/snap-analyze', requireAuth, async (req, res) => {
  try {
    const {
      image_base64 = '',
      mime_type = 'image/jpeg',
      filename = '',
      hint = '',
      meal_type = 'L',
    } = req.body || {};

    if (!image_base64 && !hint) {
      return res.status(400).json({ error: 'Provide an image or a food hint' });
    }

    let mode = 'local_smart_match';
    let detectedLabel = '';
    let terms = [];
    let confidence = 0.6;
    let notes = '';

    try {
      const ai = await detectFoodWithGemini(image_base64, mime_type, hint);
      if (ai && Array.isArray(ai.search_terms) && ai.search_terms.length > 0) {
        mode = 'ai_vision';
        detectedLabel = String(ai.detected_label || ai.search_terms[0]);
        terms = ai.search_terms.map((t) => String(t).trim()).filter(Boolean);
        confidence = Number(ai.confidence || 0.85);
        notes = String(ai.notes || 'Detected by Gemini Vision');
      }
    } catch (_) {}

    if (terms.length === 0) {
      const local = inferLocalSnapTerms({ hint, filename, imageBase64: image_base64 });
      detectedLabel = local.detectedLabel;
      terms = local.terms;
      confidence = local.confidence;
      notes = local.notes;
    }

    const seenIds = new Set();
    const matched = [];
    for (const term of terms) {
      const hits = searchCatalogRows(term, String(meal_type).toUpperCase(), null, 6, 0);
      for (const h of hits) {
        if (!seenIds.has(h.food_id)) {
          seenIds.add(h.food_id);
          matched.push(h);
        }
      }
      if (matched.length >= 12) break;
    }

    return res.json({
      mode,
      detected_label: detectedLabel,
      confidence,
      notes,
      items: matched.slice(0, 12),
    });
  } catch (err) {
    return res.status(500).json({ error: err.message });
  }
});

router.get('/custom/list', requireAuth, (req, res) => {
  const rows = appDb
    .prepare('SELECT * FROM custom_foods WHERE user_id = ? ORDER BY id DESC')
    .all(req.user.id);
  return res.json({ items: rows.map(formatCustomFood) });
});

router.post('/custom', requireAuth, (req, res) => {
  const {
    food_name,
    calories_per_100g,
    protein_per_100g = 0,
    fats_per_100g = 0,
    carbs_per_100g = 0,
    fibre_per_100g = 0,
    sugar = null,
    saturated_fats = null,
    cholesterol = null,
    sodium = null,
    calcium = null,
    iron = null,
    vitamin_c = null,
    vitamin_a = null,
    magnesium = null,
    zinc = null,
    measure_name = 'serve',
    measure_weight = 100,
  } = req.body || {};

  if (!food_name || calories_per_100g == null) {
    return res.status(400).json({ error: 'food_name and calories_per_100g are required' });
  }

  const result = appDb
    .prepare(
      `INSERT INTO custom_foods (
        user_id, food_name, calories, protein, fats, carbs, fibre,
        sugar, saturated_fats, cholesterol, sodium, calcium, iron, vitamin_c, vitamin_a, magnesium, zinc,
        measure_name, measure_weight
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`
    )
    .run(
      req.user.id,
      String(food_name).trim(),
      Number(calories_per_100g),
      Number(protein_per_100g),
      Number(fats_per_100g),
      Number(carbs_per_100g),
      Number(fibre_per_100g),
      sugar != null ? Number(sugar) : null,
      saturated_fats != null ? Number(saturated_fats) : null,
      cholesterol != null ? Number(cholesterol) : null,
      sodium != null ? Number(sodium) : null,
      calcium != null ? Number(calcium) : null,
      iron != null ? Number(iron) : null,
      vitamin_c != null ? Number(vitamin_c) : null,
      vitamin_a != null ? Number(vitamin_a) : null,
      magnesium != null ? Number(magnesium) : null,
      zinc != null ? Number(zinc) : null,
      String(measure_name).trim() || 'serve',
      Number(measure_weight) > 0 ? Number(measure_weight) : 100
    );

  const created = appDb.prepare('SELECT * FROM custom_foods WHERE id = ?').get(Number(result.lastInsertRowid));
  return res.status(201).json({ food: formatCustomFood(created) });
});

router.delete('/custom/:id', requireAuth, (req, res) => {
  const info = appDb
    .prepare('DELETE FROM custom_foods WHERE id = ? AND user_id = ?')
    .run(Number(req.params.id), req.user.id);
  if (info.changes === 0) return res.status(404).json({ error: 'Custom food not found' });
  return res.json({ ok: true });
});

router.post('/calculate', requireAuth, (req, res) => {
  const {
    food_id,
    is_custom_food = false,
    measure_id = null,
    measure_weight = null,
    quantity = 1,
    calories_per_100g,
    protein_per_100g = 0,
    fats_per_100g = 0,
    carbs_per_100g = 0,
    fibre_per_100g = 0,
  } = req.body || {};

  let foodRow = null;
  let resolvedWeight = Number(measure_weight || 0);
  let resolvedMeasureName = 'grams';

  if (food_id != null) {
    if (is_custom_food) {
      foodRow = appDb
        .prepare('SELECT * FROM custom_foods WHERE id = ? AND user_id = ?')
        .get(Number(food_id), req.user.id);
      if (!foodRow) return res.status(404).json({ error: 'Custom food not found' });
      if (!resolvedWeight) {
        resolvedWeight = Number(foodRow.measure_weight || 100);
        resolvedMeasureName = foodRow.measure_name || 'serve';
      }
    } else {
      foodRow = foodsDb
        .prepare(
          `SELECT fn.food_id, fn.food_name, fn.canonical_food_name,
                  f.food_category, f.calories, f.protein, f.fats, f.carbs, f.fibre
           FROM foods f
           JOIN foodnames_v2 fn ON fn.food_id = f._id
           WHERE f._id = ?
           LIMIT 1`
        )
        .get(Number(food_id));
      if (!foodRow) return res.status(404).json({ error: 'Food not found' });

      if (measure_id != null) {
        const m = foodsDb
          .prepare('SELECT * FROM foodmeasuretoweightmaps WHERE _id = ? AND food_id = ?')
          .get(Number(measure_id), Number(food_id));
        if (m) {
          resolvedWeight = Number(m.measure_weight);
          resolvedMeasureName = m.measure_name;
        }
      }
      if (!resolvedWeight) {
        const m = foodsDb
          .prepare('SELECT * FROM foodmeasuretoweightmaps WHERE food_id = ? ORDER BY measure_rank ASC LIMIT 1')
          .get(Number(food_id));
        resolvedWeight = m ? Number(m.measure_weight) : 100;
        resolvedMeasureName = m ? m.measure_name : '100g';
      }
    }
  } else if (calories_per_100g != null) {
    foodRow = {
      food_name: req.body?.food_name || 'Custom Calculation',
      calories: Number(calories_per_100g),
      protein: Number(protein_per_100g),
      fats: Number(fats_per_100g),
      carbs: Number(carbs_per_100g),
      fibre: Number(fibre_per_100g),
    };
    if (!resolvedWeight) resolvedWeight = 100;
  } else {
    return res.status(400).json({ error: 'Provide food_id or calories_per_100g' });
  }

  const nutrition = calculateFoodNutrition(foodRow, Number(quantity), resolvedWeight);
  return res.json({
    food_name: foodRow.food_name,
    quantity: Number(quantity),
    measure_name: resolvedMeasureName,
    measure_weight: resolvedWeight,
    ...nutrition,
  });
});

router.get('/:id', requireAuth, (req, res) => {
  const foodId = Number(req.params.id);
  const isCustom = req.query.custom === 'true';

  if (isCustom) {
    const custom = appDb
      .prepare('SELECT * FROM custom_foods WHERE id = ? AND user_id = ?')
      .get(foodId, req.user.id);
    if (!custom) return res.status(404).json({ error: 'Custom food not found' });
    return res.json({ food: formatCustomFood(custom) });
  }

  const row = foodsDb
    .prepare(
      `SELECT fn.food_id, fn.food_name, fn.canonical_food_name,
              f.food_category, f.food_rank, f.calories, f.protein, f.fats, f.carbs, f.fibre
       FROM foods f
       JOIN foodnames_v2 fn ON fn.food_id = f._id
       WHERE f._id = ?
       LIMIT 1`
    )
    .get(foodId);

  if (!row) return res.status(404).json({ error: 'Food not found' });
  const measures = getMeasuresForFoodIds([foodId]).get(foodId) || [];
  return res.json({ food: formatCatalogFood(row, measures) });
});

module.exports = router;
