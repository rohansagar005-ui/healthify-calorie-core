const express = require('express');
const config = require('../config');
const { foodsDb, appDb, firestoreSync } = require('../db');
const { requireAuth } = require('../middleware/auth');
const {
  MICRO_RDA_TARGETS,
  calculateFoodNutrition,
  getPFCFRatioBalance,
  resolveMicrosPer100g,
  round2,
} = require('../services/nutrition');
const { recognizeImageBuffer } = require('../services/nutritionLabelOcr');
const { deliverEmail, hasEmailProvider } = require('../services/mailer');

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

function formatGlobalFood(row) {
  const fId = -Math.abs(Number(row.fdc_id));
  const defWeight = Number(row.measure_weight || 100);
  const defMeasure = {
    measure_id: null,
    food_id: fId,
    measure_name: row.measure_name || 'serve',
    measure_weight: defWeight,
    measure_volume: -1,
    measure_rank: 1,
  };
  const measures = [
    defMeasure,
    {
      measure_id: null,
      food_id: fId,
      measure_name: '100 grams',
      measure_weight: 100.0,
      measure_volume: -1,
      measure_rank: 2,
    },
    {
      measure_id: null,
      food_id: fId,
      measure_name: 'grams',
      measure_weight: 1.0,
      measure_volume: -1,
      measure_rank: 3,
    },
  ];
  const microsPer100g = resolveMicrosPer100g(row);
  return {
    food_id: fId,
    is_custom_food: false,
    food_name: row.food_name,
    canonical_food_name: row.food_name,
    food_category: row.food_category || 'PF',
    food_group: classifyFoodGroup(row.food_name, row.food_category || 'PF'),
    image_url: row.image_url || null,
    barcode: row.barcode || null,
    source: row.source || null,
    calories_per_100g: round2(row.calories),
    protein_per_100g: round2(row.protein),
    fats_per_100g: round2(row.fats),
    carbs_per_100g: round2(row.carbs),
    fibre_per_100g: round2(row.fibre),
    micros_per_100g: microsPer100g,
    micro_targets: MICRO_RDA_TARGETS,
    default_measure: defMeasure,
    default_serving_nutrition: calculateFoodNutrition(row, 1, defWeight),
    measures,
    pfcf: getPFCFRatioBalance(row),
  };
}

function numericIdFromCode(codeStr) {
  let h = 2166136261;
  for (let i = 0; i < codeStr.length; i++) {
    h ^= codeStr.charCodeAt(i);
    h = Math.imul(h, 16777619);
  }
  return 100000000 + (Math.abs(h) % 800000000);
}

async function searchGlobalUsdaFoods(q, limit = 15) {
  const cleanQ = String(q || '').trim();
  if (!cleanQ) return [];
  const tokens = cleanQ.split(/\s+/).filter(Boolean);
  const where = tokens.map(() => 'food_name LIKE ?').join(' AND ');
  const orderSql = `CASE WHEN lower(food_name) LIKE lower(?) THEN 0 ELSE 1 END ASC, fdc_id DESC`;
  const cached = appDb
    .prepare(`SELECT * FROM global_foods_cache WHERE ${where} ORDER BY ${orderSql} LIMIT ?`)
    .all(...tokens.map((t) => `%${t}%`), `${cleanQ}%`, limit);
  if (cached.length >= 6 || process.env.NODE_ENV === 'test') {
    return cached.map(formatGlobalFood);
  }

  const insert = appDb.prepare(
    `INSERT OR IGNORE INTO global_foods_cache (
      fdc_id, food_name, food_category, calories, protein, fats, carbs, fibre,
      sugar, saturated_fats, cholesterol, sodium, calcium, iron, vitamin_c, vitamin_a, magnesium, zinc,
      measure_name, measure_weight
    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`
  );

  const fetchUsda = async () => {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 4500);
    try {
      const url = `https://api.nal.usda.gov/fdc/v1/foods/search?api_key=${encodeURIComponent(config.usdaApiKey)}&query=${encodeURIComponent(cleanQ)}&pageSize=${limit}`;
      const resp = await fetch(url, { signal: controller.signal });
      if (!resp.ok) return;
      const data = await resp.json();
      const list = Array.isArray(data?.foods) ? data.foods : [];
      for (const item of list) {
        if (!item?.fdcId || !item?.description) continue;
        const nutrients = new Map((item.foodNutrients || []).map((n) => [String(n.nutrientNumber || ''), Number(n.value || 0)]));
        const kcal = nutrients.get('208') ?? 0;
        const p = nutrients.get('203') ?? 0;
        const f = nutrients.get('204') ?? 0;
        const c = nutrients.get('205') ?? 0;
        const fib = nutrients.get('291') ?? 0;
        const brand = item.brandOwner || item.brandName;
        const fullName = brand && !String(item.description).toLowerCase().includes(String(brand).toLowerCase())
          ? `${item.description} (${brand})`
          : String(item.description);
        const serveWeight = Number(item.servingSize) > 0 ? Number(item.servingSize) : 100;
        const serveName = item.servingSizeUnit ? `${serveWeight}${item.servingSizeUnit}` : '100g';

        insert.run(
          Number(item.fdcId),
          fullName,
          brand ? 'PF' : 'I',
          round2(kcal),
          round2(p),
          round2(f),
          round2(c),
          round2(fib),
          nutrients.has('269') ? round2(nutrients.get('269')) : null,
          nutrients.has('606') ? round2(nutrients.get('606')) : null,
          nutrients.has('601') ? round2(nutrients.get('601')) : null,
          nutrients.has('307') ? round2(nutrients.get('307')) : null,
          nutrients.has('301') ? round2(nutrients.get('301')) : null,
          nutrients.has('303') ? round2(nutrients.get('303')) : null,
          nutrients.has('401') ? round2(nutrients.get('401')) : null,
          nutrients.has('320') ? round2(nutrients.get('320')) : null,
          nutrients.has('304') ? round2(nutrients.get('304')) : null,
          nutrients.has('309') ? round2(nutrients.get('309')) : null,
          serveName,
          serveWeight
        );
      }
    } finally {
      clearTimeout(timer);
    }
  };

  const fetchOpenFoodFacts = async () => {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 4500);
    try {
      const url = `https://world.openfoodfacts.org/cgi/search.pl?search_terms=${encodeURIComponent(cleanQ)}&search_simple=1&action=process&json=1&page_size=${limit}&fields=code,product_name,brands,nutriments,serving_size`;
      const resp = await fetch(url, {
        signal: controller.signal,
        headers: { 'User-Agent': 'NutriPulse/1.0 (nutrition tracker)' },
      });
      if (!resp.ok) return;
      const data = await resp.json();
      const products = Array.isArray(data?.products) ? data.products : [];
      for (const p of products) {
        const pname = String(p?.product_name || '').trim();
        if (!pname) continue;
        const n = p.nutriments || {};
        const kcal = Number(n['energy-kcal_100g'] || (n.energy_100g ? Number(n.energy_100g) / 4.184 : 0));
        if (!kcal && !n.proteins_100g && !n.carbohydrates_100g) continue;
        const brand = String(p.brands || '').split(',')[0].trim();
        const fullName = brand && !pname.toLowerCase().includes(brand.toLowerCase()) ? `${brand} ${pname}` : pname;
        const serveGrams = Number(String(p.serving_size || '').match(/(\d+(?:\.\d+)?)\s*g/i)?.[1] || 100);
        const fdcId = numericIdFromCode(String(p.code || fullName));
        insert.run(
          fdcId,
          fullName,
          'PF',
          round2(kcal),
          round2(Number(n.proteins_100g || 0)),
          round2(Number(n.fat_100g || 0)),
          round2(Number(n.carbohydrates_100g || 0)),
          round2(Number(n.fiber_100g || 0)),
          n.sugars_100g != null ? round2(Number(n.sugars_100g)) : null,
          n['saturated-fat_100g'] != null ? round2(Number(n['saturated-fat_100g'])) : null,
          null,
          n.sodium_100g != null ? round2(Number(n.sodium_100g) * 1000) : null,
          null,
          null,
          null,
          null,
          null,
          null,
          p.serving_size ? String(p.serving_size).slice(0, 30) : 'serve',
          serveGrams > 0 ? serveGrams : 100
        );
      }
    } finally {
      clearTimeout(timer);
    }
  };

  try {
    await Promise.allSettled([fetchUsda(), fetchOpenFoodFacts()]);
    const updated = appDb
      .prepare(`SELECT * FROM global_foods_cache WHERE ${where} ORDER BY ${orderSql} LIMIT ?`)
      .all(...tokens.map((t) => `%${t}%`), `${cleanQ}%`, limit);
    return updated.map(formatGlobalFood);
  } catch (_) {
    return cached.map(formatGlobalFood);
  }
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

function getRecentLoggedFoods(userId, category, limit = 12) {
  const recentLogs = appDb
    .prepare(
      `SELECT food_id, is_custom_food, MAX(id) AS last_id
       FROM food_logs
       WHERE user_id = ?
       GROUP BY food_id, is_custom_food
       ORDER BY last_id DESC
       LIMIT ?`
    )
    .all(userId, limit * 2);

  if (!recentLogs.length) return [];

  const catalogIds = recentLogs
    .filter((r) => !r.is_custom_food && Number(r.food_id) > 0)
    .map((r) => Number(r.food_id));
  const measureMap = getMeasuresForFoodIds(catalogIds);

  const items = [];
  for (const row of recentLogs) {
    if (items.length >= limit) break;
    const fid = Number(row.food_id);
    if (row.is_custom_food) {
      const cf = appDb
        .prepare('SELECT * FROM custom_foods WHERE id = ? AND user_id = ?')
        .get(fid, userId);
      if (cf) {
        const formatted = formatCustomFood(cf);
        if (!category || formatted.food_category === category) items.push(formatted);
      }
    } else if (fid < 0) {
      const gf = appDb
        .prepare('SELECT * FROM global_foods_cache WHERE fdc_id = ?')
        .get(Math.abs(fid));
      if (gf) {
        const formatted = formatGlobalFood(gf);
        if (!category || formatted.food_category === category) items.push(formatted);
      }
    } else {
      const cat = foodsDb
        .prepare(
          `SELECT f._id AS food_id, fn.food_name, fn.food_name AS canonical_food_name,
                  f.food_category, f.calories, f.protein, f.fats, f.carbs, f.fibre
           FROM foods f
           JOIN foodnames_v2 fn ON fn.food_id = f._id
           WHERE f._id = ?
           LIMIT 1`
        )
        .get(fid);
      if (cat) {
        const formatted = formatCatalogFood(cat, measureMap.get(fid) || []);
        if (!category || formatted.food_category === category) items.push(formatted);
      }
    }
  }
  return items;
}

function searchLocalGlobalFoods(q, category, limit = 15) {
  const cleanQ = String(q || '').trim();
  if (!cleanQ) return [];
  const tokens = cleanQ.split(/\s+/).filter(Boolean);
  const conds = [
    `(${tokens.map(() => 'lower(food_name) LIKE lower(?)').join(' AND ')} OR barcode LIKE ?)`,
  ];
  const params = [...tokens.map((t) => `%${t}%`), `%${cleanQ}%`];
  if (category) {
    conds.push('upper(food_category) = ?');
    params.push(String(category).toUpperCase());
  }
  const rows = appDb
    .prepare(
      `SELECT * FROM global_foods_cache
       WHERE ${conds.join(' AND ')}
       ORDER BY CASE
         WHEN source = 'admin' THEN 0
         WHEN source = 'community' THEN 1
         ELSE 2
       END ASC,
       CASE WHEN lower(food_name) LIKE lower(?) THEN 0 ELSE 1 END ASC,
       fdc_id DESC
       LIMIT ?`
    )
    .all(...params, `${cleanQ}%`, limit);
  return rows.map(formatGlobalFood);
}

router.get('/search', requireAuth, async (req, res) => {
  const q = String(req.query.q || '').trim();
  const mealType = String(req.query.meal_type || 'B').trim().toUpperCase();
  const category = req.query.category ? String(req.query.category).trim().toUpperCase() : null;
  const limit = Math.min(Math.max(Number(req.query.limit || 40), 1), 80);
  const offset = Math.max(Number(req.query.offset || 0), 0);
  const includeGlobal = req.query.include_global === 'true';

  const recentFormatted = !q && offset === 0 ? getRecentLoggedFoods(req.user.id, category, 12) : [];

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

  const localGlobalFormatted = q.length >= 1 && offset === 0 ? searchLocalGlobalFoods(q, category, 15) : [];

  let globalFormatted = [];
  if (q.length >= 2 && offset === 0 && (!category || category === 'PF') && (includeGlobal || catalogFormatted.length < 10)) {
    globalFormatted = await searchGlobalUsdaFoods(q, 30);
  } else if (!q && offset === 0 && (!category || category === 'PF')) {
    const featuredBrands = appDb
      .prepare(
        `SELECT * FROM global_foods_cache
         WHERE source = 'admin' OR fdc_id IN (9000001, 9000003, 9000035, 9000037, 9000066, 9000072)
         ORDER BY CASE WHEN source = 'admin' THEN 0 ELSE 1 END ASC, fdc_id DESC
         LIMIT 12`
      )
      .all();
    globalFormatted = featuredBrands.map(formatGlobalFood);
  }

  const seen = new Set();
  const combined = [];
  for (const item of [...recentFormatted, ...customFormatted, ...localGlobalFormatted, ...catalogFormatted, ...globalFormatted]) {
    const key = `${item.is_custom_food ? 'c' : 'f'}:${item.food_id}`;
    if (seen.has(key)) continue;
    seen.add(key);
    combined.push(item);
  }

  return res.json({
    query: q,
    meal_type: mealType,
    recent_count: recentFormatted.length,
    count: combined.length,
    items: combined,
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

function extractOffNutrition(p) {
  const n = p?.nutriments || {};
  const serveGramsRaw = Number(
    p?.serving_quantity ||
      String(p?.serving_size || '').match(/(\d+(?:\.\d+)?)\s*(?:g|ml)/i)?.[1] ||
      100
  );
  const serveGrams = serveGramsRaw > 0 ? serveGramsRaw : 100;
  const factor = 100 / serveGrams;

  const num = (v) => (v != null && v !== '' && Number.isFinite(Number(v)) ? Number(v) : null);

  let calories =
    num(n['energy-kcal_100g']) ??
    num(n['energy-kcal_value']) ??
    (num(n['energy-kj_100g']) != null ? num(n['energy-kj_100g']) / 4.184 : null) ??
    (num(n['energy_100g']) != null ? num(n['energy_100g']) / 4.184 : null);

  let protein = num(n.proteins_100g) ?? num(n.proteins_value);
  let carbs = num(n.carbohydrates_100g) ?? num(n.carbohydrates_value);
  let fats = num(n.fat_100g) ?? num(n.fat_value);
  let fibre = num(n.fiber_100g) ?? num(n.fiber_value);
  let sugar = num(n.sugars_100g) ?? num(n.sugars_value);
  let saturatedFats = num(n['saturated-fat_100g']) ?? num(n['saturated-fat_value']);
  let sodiumMg =
    num(n.sodium_100g) != null
      ? num(n.sodium_100g) * 1000
      : num(n.salt_100g) != null
        ? (num(n.salt_100g) / 2.5) * 1000
        : null;

  // Fallback: if Open Food Facts only recorded "_serving" fields, normalize to 100g
  const has100g = (calories ?? 0) > 0 || (protein ?? 0) > 0 || (carbs ?? 0) > 0 || (fats ?? 0) > 0;
  if (!has100g) {
    const sCal =
      num(n['energy-kcal_serving']) ??
      (num(n['energy-kj_serving']) != null ? num(n['energy-kj_serving']) / 4.184 : null) ??
      (num(n['energy_serving']) != null ? num(n['energy_serving']) / 4.184 : null);
    const sPro = num(n.proteins_serving);
    const sCarb = num(n.carbohydrates_serving);
    const sFat = num(n.fat_serving);
    const sFib = num(n.fiber_serving);
    if ((sCal ?? 0) > 0 || (sPro ?? 0) > 0 || (sCarb ?? 0) > 0 || (sFat ?? 0) > 0) {
      if (sCal != null) calories = sCal * factor;
      if (sPro != null) protein = sPro * factor;
      if (sCarb != null) carbs = sCarb * factor;
      if (sFat != null) fats = sFat * factor;
      if (sFib != null) fibre = sFib * factor;
      if (sugar == null && num(n.sugars_serving) != null) sugar = num(n.sugars_serving) * factor;
      if (saturatedFats == null && num(n['saturated-fat_serving']) != null) {
        saturatedFats = num(n['saturated-fat_serving']) * factor;
      }
      if (sodiumMg == null && num(n.sodium_serving) != null) {
        sodiumMg = num(n.sodium_serving) * 1000 * factor;
      }
    }
  }

  protein = protein ?? 0;
  carbs = carbs ?? 0;
  fats = fats ?? 0;
  fibre = fibre ?? 0;
  if ((calories ?? 0) <= 0 && (protein > 0 || carbs > 0 || fats > 0)) {
    calories = protein * 4 + carbs * 4 + fats * 9;
  }
  calories = calories ?? 0;

  const hasNutrition = calories > 0 || protein > 0 || carbs > 0 || fats > 0;
  return {
    hasNutrition,
    serveGrams,
    measureName: p?.serving_size ? String(p.serving_size).slice(0, 30) : 'serve',
    calories: round2(calories),
    protein: round2(protein),
    fats: round2(fats),
    carbs: round2(carbs),
    fibre: round2(fibre),
    sugar: sugar != null ? round2(sugar) : null,
    saturated_fats: saturatedFats != null ? round2(saturatedFats) : null,
    cholesterol: num(n.cholesterol_100g) != null ? round2(num(n.cholesterol_100g) * 1000) : null,
    sodium: sodiumMg != null ? round2(sodiumMg) : null,
    calcium: num(n.calcium_100g) != null ? round2(num(n.calcium_100g) * 1000) : null,
    iron: num(n.iron_100g) != null ? round2(num(n.iron_100g) * 1000) : null,
    vitamin_c: num(n['vitamin-c_100g']) != null ? round2(num(n['vitamin-c_100g']) * 1000) : null,
    vitamin_a: num(n['vitamin-a_100g']) != null ? round2(num(n['vitamin-a_100g']) * 1000000) : null,
    magnesium: num(n.magnesium_100g) != null ? round2(num(n.magnesium_100g) * 1000) : null,
    zinc: num(n.zinc_100g) != null ? round2(num(n.zinc_100g) * 1000) : null,
  };
}

async function upsertGlobalBarcodeFood({
  fdc_id = null,
  barcode = null,
  food_name,
  food_category = 'PF',
  calories = 0,
  protein = 0,
  fats = 0,
  carbs = 0,
  fibre = 0,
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
  image_url = null,
  source = 'community',
}) {
  const cleanCode = String(barcode || '').replace(/[^0-9A-Za-z]/g, '').trim();
  const fdcId =
    Number(fdc_id) > 0
      ? Math.trunc(Number(fdc_id))
      : numericIdFromCode(cleanCode ? `bc_${cleanCode}` : `admin_${Date.now()}_${food_name}`);
  appDb
    .prepare(
      `INSERT INTO global_foods_cache (
        fdc_id, food_name, food_category, calories, protein, fats, carbs, fibre,
        sugar, saturated_fats, cholesterol, sodium, calcium, iron, vitamin_c, vitamin_a, magnesium, zinc,
        measure_name, measure_weight, barcode, image_url, source
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(fdc_id) DO UPDATE SET
        food_name = excluded.food_name,
        food_category = excluded.food_category,
        calories = excluded.calories,
        protein = excluded.protein,
        fats = excluded.fats,
        carbs = excluded.carbs,
        fibre = excluded.fibre,
        sugar = excluded.sugar,
        saturated_fats = excluded.saturated_fats,
        cholesterol = excluded.cholesterol,
        sodium = excluded.sodium,
        calcium = excluded.calcium,
        iron = excluded.iron,
        vitamin_c = excluded.vitamin_c,
        vitamin_a = excluded.vitamin_a,
        magnesium = excluded.magnesium,
        zinc = excluded.zinc,
        measure_name = excluded.measure_name,
        measure_weight = excluded.measure_weight,
        barcode = excluded.barcode,
        image_url = COALESCE(excluded.image_url, global_foods_cache.image_url),
        source = excluded.source`
    )
    .run(
      fdcId,
      String(food_name).trim(),
      String(food_category || 'PF'),
      round2(Number(calories || 0)),
      round2(Number(protein || 0)),
      round2(Number(fats || 0)),
      round2(Number(carbs || 0)),
      round2(Number(fibre || 0)),
      sugar != null ? round2(Number(sugar)) : null,
      saturated_fats != null ? round2(Number(saturated_fats)) : null,
      cholesterol != null ? round2(Number(cholesterol)) : null,
      sodium != null ? round2(Number(sodium)) : null,
      calcium != null ? round2(Number(calcium)) : null,
      iron != null ? round2(Number(iron)) : null,
      vitamin_c != null ? round2(Number(vitamin_c)) : null,
      vitamin_a != null ? round2(Number(vitamin_a)) : null,
      magnesium != null ? round2(Number(magnesium)) : null,
      zinc != null ? round2(Number(zinc)) : null,
      String(measure_name || 'serve').slice(0, 30),
      Number(measure_weight) > 0 ? Number(measure_weight) : 100,
      cleanCode || null,
      image_url || null,
      source || 'community'
    );

  const saved = appDb.prepare('SELECT * FROM global_foods_cache WHERE fdc_id = ?').get(fdcId);
  await firestoreSync.upsertDoc('global_foods_cache', saved);
  return saved;
}

router.get('/barcode/:code', requireAuth, async (req, res) => {
  const code = String(req.params.code || '').replace(/[^0-9A-Za-z]/g, '').trim();
  if (!code || code.length < 4) {
    return res.status(400).json({ error: 'Valid barcode digits are required' });
  }
  try {
    // 1. Check our global barcode database (persisted in SQLite + Firestore) first
    const cachedRow = appDb
      .prepare('SELECT * FROM global_foods_cache WHERE barcode = ? LIMIT 1')
      .get(code);
    if (
      cachedRow &&
      (Number(cachedRow.calories) > 0 ||
        Number(cachedRow.protein) > 0 ||
        Number(cachedRow.carbs) > 0 ||
        Number(cachedRow.fats) > 0)
    ) {
      return res.json({
        food: formatGlobalFood(cachedRow),
        needs_nutrition_enrichment: false,
      });
    }

    // 2. Query Open Food Facts & USDA FoodData Central in parallel
    const offPromise = fetch(`https://world.openfoodfacts.org/api/v2/product/${encodeURIComponent(code)}.json`, {
      headers: { 'User-Agent': 'NutriPulse/1.0 (nutrition tracker)' },
    })
      .then((r) => (r.ok ? r.json() : null))
      .catch(() => null);

    const usdaPromise = fetch(
      `https://api.nal.usda.gov/fdc/v1/foods/search?api_key=${encodeURIComponent(config.usdaApiKey)}&query=${encodeURIComponent(code)}&pageSize=5`
    )
      .then((r) => (r.ok ? r.json() : null))
      .catch(() => null);

    const [offData, usdaData] = await Promise.all([offPromise, usdaPromise]);

    // Check USDA FoodData Central barcode match first if complete
    const usdaMatch = (usdaData?.foods || []).find(
      (f) => String(f?.gtinUpc || '').replace(/^0+/, '') === code.replace(/^0+/, '')
    );
    if (usdaMatch && usdaMatch.description) {
      const nutrients = new Map((usdaMatch.foodNutrients || []).map((x) => [String(x.nutrientNumber || ''), Number(x.value || 0)]));
      const kcal = nutrients.get('208') ?? 0;
      const p = nutrients.get('203') ?? 0;
      const f = nutrients.get('204') ?? 0;
      const c = nutrients.get('205') ?? 0;
      if (kcal > 0 || p > 0 || f > 0 || c > 0) {
        const brand = usdaMatch.brandOwner || usdaMatch.brandName || '';
        const fullName = brand && !String(usdaMatch.description).toLowerCase().includes(String(brand).toLowerCase())
          ? `${brand} ${usdaMatch.description}`.trim()
          : String(usdaMatch.description).trim();
        const serveW = Number(usdaMatch.servingSize) > 0 ? Number(usdaMatch.servingSize) : 100;
        const serveN = usdaMatch.servingSizeUnit ? `${serveW}${usdaMatch.servingSizeUnit}` : '100g';
        const saved = await upsertGlobalBarcodeFood({
          barcode: code,
          food_name: fullName,
          calories: kcal,
          protein: p,
          fats: f,
          carbs: c,
          fibre: nutrients.get('291') ?? 0,
          sugar: nutrients.get('269') ?? null,
          saturated_fats: nutrients.get('606') ?? null,
          cholesterol: nutrients.get('601') ?? null,
          sodium: nutrients.get('307') ?? null,
          calcium: nutrients.get('301') ?? null,
          iron: nutrients.get('303') ?? null,
          vitamin_c: nutrients.get('401') ?? null,
          vitamin_a: nutrients.get('320') ?? null,
          magnesium: nutrients.get('304') ?? null,
          zinc: nutrients.get('309') ?? null,
          measure_name: serveN,
          measure_weight: serveW,
          source: 'usda_barcode',
        });
        return res.json({
          food: formatGlobalFood(saved),
          needs_nutrition_enrichment: false,
        });
      }
    }

    if (offData?.status === 1 && offData?.product) {
      const p = offData.product;
      const rawName = String(p.product_name || p.product_name_en || p.generic_name || '').trim();
      const brand = String(p.brands || '').split(',')[0].trim();
      const foodName = rawName
        ? brand && !rawName.toLowerCase().includes(brand.toLowerCase())
          ? `${brand} ${rawName}`
          : rawName
        : `Packaged Item (${code})`;
      const imageUrl = p.image_front_small_url || p.image_front_url || p.image_url || null;
      const nutritionImageUrl = p.image_nutrition_url || p.image_nutrition_small_url || null;

      let nutr = extractOffNutrition(p);

      // If Open Food Facts entry had product name ONLY without macros, search OFF text + local/brand catalog
      if (!nutr.hasNutrition && rawName.length >= 3) {
        const similarOff = await fetch(
          `https://world.openfoodfacts.org/cgi/search.pl?search_terms=${encodeURIComponent(foodName)}&search_simple=1&action=process&json=1&page_size=5&fields=product_name,brands,nutriments,serving_size,serving_quantity`,
          { headers: { 'User-Agent': 'NutriPulse/1.0 (nutrition tracker)' } }
        )
          .then((r) => (r.ok ? r.json() : null))
          .catch(() => null);
        for (const cand of similarOff?.products || []) {
          const candNutr = extractOffNutrition(cand);
          if (candNutr.hasNutrition) {
            nutr = candNutr;
            break;
          }
        }
      }

      if (nutr.hasNutrition) {
        const saved = await upsertGlobalBarcodeFood({
          barcode: code,
          food_name: foodName,
          calories: nutr.calories,
          protein: nutr.protein,
          fats: nutr.fats,
          carbs: nutr.carbs,
          fibre: nutr.fibre,
          sugar: nutr.sugar,
          saturated_fats: nutr.saturated_fats,
          cholesterol: nutr.cholesterol,
          sodium: nutr.sodium,
          calcium: nutr.calcium,
          iron: nutr.iron,
          vitamin_c: nutr.vitamin_c,
          vitamin_a: nutr.vitamin_a,
          magnesium: nutr.magnesium,
          zinc: nutr.zinc,
          measure_name: nutr.measureName,
          measure_weight: nutr.serveGrams,
          image_url: imageUrl,
          source: 'openfoodfacts',
        });
        return res.json({
          food: formatGlobalFood(saved),
          needs_nutrition_enrichment: false,
        });
      }

      // Product found by barcode, but nutrition profile is empty on Open Food Facts
      const previewRow = {
        fdc_id: numericIdFromCode(`bc_${code}`),
        food_name: foodName,
        food_category: 'PF',
        calories: 0,
        protein: 0,
        fats: 0,
        carbs: 0,
        fibre: 0,
        measure_name: nutr.measureName,
        measure_weight: nutr.serveGrams,
        barcode: code,
        image_url: imageUrl,
        source: 'openfoodfacts_partial',
      };
      return res.json({
        food: formatGlobalFood(previewRow),
        needs_nutrition_enrichment: true,
        barcode_context: {
          barcode: code,
          product_name: foodName,
          brands: p.brands || '',
          serving_size: p.serving_size || '',
          serve_grams: nutr.serveGrams,
          ingredients_text: p.ingredients_text || '',
          categories: p.categories || '',
          image_url: imageUrl,
          image_nutrition_url: nutritionImageUrl,
        },
      });
    }

    return res.status(404).json({ error: `Barcode ${code} not found in global databases` });
  } catch (err) {
    return res.status(502).json({ error: `Barcode lookup failed: ${err.message}` });
  }
});

router.post('/barcode/register', requireAuth, async (req, res) => {
  try {
    const {
      barcode,
      food_name,
      calories_per_100g,
      protein_per_100g = 0,
      carbs_per_100g = 0,
      fats_per_100g = 0,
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
      image_url = null,
      source = 'ai_auto_registered',
    } = req.body || {};

    const cleanCode = String(barcode || '').replace(/[^0-9A-Za-z]/g, '').trim();
    if (!cleanCode || cleanCode.length < 4 || !food_name || calories_per_100g == null) {
      return res.status(400).json({ error: 'barcode, food_name, and calories_per_100g are required' });
    }

    const saved = await upsertGlobalBarcodeFood({
      barcode: cleanCode,
      food_name,
      calories: calories_per_100g,
      protein: protein_per_100g,
      fats: fats_per_100g,
      carbs: carbs_per_100g,
      fibre: fibre_per_100g,
      sugar,
      saturated_fats,
      cholesterol,
      sodium,
      calcium,
      iron,
      vitamin_c,
      vitamin_a,
      magnesium,
      zinc,
      measure_name,
      measure_weight,
      image_url,
      source,
    });

    return res.status(201).json({ food: formatGlobalFood(saved) });
  } catch (err) {
    return res.status(500).json({ error: err.message });
  }
});

router.post('/barcode/ocr-label', requireAuth, async (req, res) => {
  try {
    const raw = String(req.body?.image_base64 || '').trim();
    if (!raw) {
      return res.status(400).json({ error: 'image_base64 is required' });
    }
    const cleanB64 = raw.replace(/^data:image\/[a-zA-Z0-9+.-]+;base64,/, '');
    const buffer = Buffer.from(cleanB64, 'base64');
    if (!buffer.length || buffer.length > 10 * 1024 * 1024) {
      return res.status(400).json({ error: 'Invalid label image size' });
    }
    const nutrition = await recognizeImageBuffer(buffer);
    return res.json({ nutrition });
  } catch (err) {
    return res.status(500).json({ error: `OCR failed: ${err.message}` });
  }
});

router.post('/request', requireAuth, async (req, res) => {
  try {
    const foodName = String(req.body?.food_name || '').trim();
    const brand = String(req.body?.brand || '').trim();
    const barcode = String(req.body?.barcode || '').replace(/[^0-9A-Za-z]/g, '').trim();
    const packSize = String(req.body?.pack_size || '').trim();
    const notes = String(req.body?.notes || '').trim();

    if (!foodName && !barcode) {
      return res.status(400).json({ error: 'Please tell us the food name or barcode to request.' });
    }

    const user = appDb.prepare('SELECT id, name, email FROM users WHERE id = ?').get(req.user.id);
    const resolvedName = foodName || `Packaged Item (${barcode})`;
    const insertRes = appDb
      .prepare(
        `INSERT INTO food_requests (user_id, user_name, user_email, barcode, food_name, brand, pack_size, notes, status)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'pending')`
      )
      .run(
        req.user.id,
        user?.name || '',
        user?.email || '',
        barcode,
        resolvedName,
        brand,
        packSize,
        notes
      );

    const saved = appDb.prepare('SELECT * FROM food_requests WHERE id = ?').get(insertRes.lastInsertRowid);
    if (firestoreSync.isEnabled() && saved) {
      await firestoreSync.upsertDoc('food_requests', saved).catch(() => {});
    }

    const ownerEmail = process.env.OWNER_EMAIL || 'rohansagar005@gmail.com';
    const subject = `NutriPulse Food Request: ${resolvedName}${brand ? ` (${brand})` : ''}`;
    const text = [
      'A user submitted a missing food request on NutriPulse:',
      '',
      `Food / Product: ${resolvedName}`,
      `Brand: ${brand || '-'}`,
      `Barcode: ${barcode || '-'}`,
      `Pack / Serving Size: ${packSize || '-'}`,
      `Notes: ${notes || '-'}`,
      '',
      `Requested By: ${user?.name || 'User'} <${user?.email || 'no-email'}> (id ${req.user.id})`,
      `Request ID: #${saved?.id}`,
    ].join('\n');
    const html = `<div style="font-family:sans-serif;padding:16px">
      <h2>NutriPulse — New Food Request #${saved?.id}</h2>
      <p><b>Food / Product:</b> ${resolvedName}</p>
      <p><b>Brand:</b> ${brand || '-'}</p>
      <p><b>Barcode:</b> ${barcode || '-'}</p>
      <p><b>Pack / Serving Size:</b> ${packSize || '-'}</p>
      <p><b>Notes:</b> ${notes || '-'}</p>
      <hr/>
      <p style="color:#666;font-size:12px">Requested by ${user?.name || 'User'} (${user?.email || 'no-email'}, user #${req.user.id})</p>
    </div>`;

    let delivery = 'saved_in_db';
    if (hasEmailProvider()) {
      try {
        const provider = await deliverEmail({
          to: ownerEmail,
          subject,
          text,
          html,
          replyTo: user?.email || null,
        });
        if (provider) delivery = provider;
      } catch (mailErr) {
        console.warn('[foods/request] Email send warning:', mailErr.message);
      }
    }

    return res.status(201).json({
      ok: true,
      delivery,
      owner_email: ownerEmail,
      request: saved,
    });
  } catch (err) {
    return res.status(500).json({ error: err.message });
  }
});

function extractJsonObject(rawText) {
  const cleaned = String(rawText || '')
    .trim()
    .replace(/^```json\s*/i, '')
    .replace(/^```\s*/i, '')
    .replace(/```$/i, '')
    .trim();
  const firstBrace = cleaned.indexOf('{');
  const lastBrace = cleaned.lastIndexOf('}');
  const jsonSlice = firstBrace >= 0 && lastBrace > firstBrace ? cleaned.slice(firstBrace, lastBrace + 1) : cleaned;
  return JSON.parse(jsonSlice);
}

async function discoverGeminiVisionModels(apiKey) {
  try {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 6000);
    const res = await fetch(
      `https://generativelanguage.googleapis.com/v1beta/models?key=${encodeURIComponent(apiKey)}&pageSize=100`,
      { signal: controller.signal }
    );
    clearTimeout(timer);
    if (!res.ok) return [];
    const data = await res.json();
    const models = Array.isArray(data?.models) ? data.models : [];
    const usable = models
      .filter((m) => {
        const name = String(m?.name || '').toLowerCase();
        const methods = Array.isArray(m?.supportedGenerationMethods) ? m.supportedGenerationMethods : [];
        if (!methods.includes('generateContent')) return false;
        if (
          /embedding|imagen|veo|tts|aqa|robotics|computer-use|deep-research|native-audio|dialog|live|2\.5-pro|2\.0|1\.5|1\.0|gemma/.test(
            name
          )
        ) {
          return false;
        }
        return name.includes('gemini');
      })
      .map((m) => String(m.name).replace(/^models\//, ''));
    usable.sort((a, b) => {
      const score = (n) =>
        (n.includes('4-hydrogen') ? 200 : 0) +
        (n.includes('gemini-4') ? 150 : 0) +
        (n.includes('3.8-flash') ? 120 : 0) +
        (n.includes('3.5-flash') ? 110 : 0) +
        (n.includes('gemini-3') ? 95 : 0) +
        (n.includes('flash-latest') ? 80 : 0) +
        (n.includes('2.5-flash-lite') ? 55 : 0) +
        (n.includes('2.5-flash') ? 45 : 0) +
        (n.includes('flash') ? 25 : 0) -
        (n.includes('lite') ? 5 : 0) -
        (n.includes('preview') ? 3 : 0);
      return score(b) - score(a);
    });
    return usable.slice(0, 10);
  } catch (_) {
    return [];
  }
}

async function detectFoodWithGemini(imageBase64, mimeType, hint, overrideKey = '', preferredModel = '') {
  const apiKey = String(overrideKey || process.env.GEMINI_API_KEY || config.geminiApiKey || '').trim();
  if (!apiKey || !imageBase64) return { result: null, error: null, modelUsed: null };

  const cleanBase64 = String(imageBase64).replace(/^data:[^;]+;base64,/i, '').trim();
  const prompt = `Identify every food item or packaged product visible in this photo${hint ? ` (context: ${hint})` : ''}.
If it is an Indian meal (e.g. Masala Dosa, Paneer Tikka, Dal Tadka, Roti, Poha, Idli, Biryani) or a packaged brand (e.g. True Elements, Yoga Bar, Pintola), name the exact dish or product.
Reply strictly in valid JSON with this shape:
{"detected_label":"short dish or product name","search_terms":["primary food","secondary food","alt search term"],"estimated_grams":150,"confidence":0.88,"notes":"short serving note"}`;

  const discovered = await discoverGeminiVisionModels(apiKey);
  const candidateModels = [
    String(preferredModel || '').trim(),
    String(process.env.GEMINI_MODEL || '').trim(),
    'gemini-4-hydrogen',
    'gemini-4-hydrogen-preview',
    ...discovered,
    'gemini-3.8-flash',
    'gemini-3.5-flash',
    'gemini-3-flash-preview',
    'gemini-flash-latest',
    'gemini-2.5-flash',
  ].filter(Boolean);

  const tried = new Set();
  const errors = [];

  for (const model of candidateModels) {
    if (!model || tried.has(model) || /2\.5-pro|2\.0-flash|1\.5/.test(model)) continue;
    tried.add(model);
    try {
      const controller = new AbortController();
      const timer = setTimeout(() => controller.abort(), 11000);
      const res = await fetch(
        `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent?key=${encodeURIComponent(apiKey)}`,
        {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          signal: controller.signal,
          body: JSON.stringify({
            contents: [
              {
                parts: [
                  { text: prompt },
                  {
                    inlineData: {
                      mimeType: mimeType || 'image/jpeg',
                      data: cleanBase64,
                    },
                  },
                ],
              },
            ],
            generationConfig: { responseMimeType: 'application/json' },
          }),
        }
      );
      clearTimeout(timer);
      if (!res.ok) {
        const errTxt = await res.text().catch(() => '');
        errors.push(`${model} (${res.status}): ${errTxt.slice(0, 90)}`);
        continue;
      }
      const json = await res.json();
      const text = json?.candidates?.[0]?.content?.parts?.[0]?.text;
      if (!text) {
        errors.push(`${model}: empty candidate`);
        continue;
      }
      const parsed = extractJsonObject(text);
      return { result: parsed, error: null, modelUsed: model };
    } catch (err) {
      errors.push(`${model}: ${err.message}`);
    }
  }

  return {
    result: null,
    error: errors.slice(0, 3).join(' | ') || 'No active Gemini model available for this API key',
    modelUsed: null,
  };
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

  return {
    mode: 'needs_hint',
    detectedLabel: 'Type dish name or paste free Gemini key for photo AI',
    terms: ['Roti', 'Rice', 'Dal', 'Boiled Egg', 'Paneer', 'Chicken'],
    confidence: 0.25,
    notes: 'No food name/ML tag or Gemini API key was present for this image; type the dish name above or tap common foods below.',
  };
}

router.post('/snap-analyze', requireAuth, async (req, res) => {
  try {
    const {
      image_base64 = '',
      mime_type = 'image/jpeg',
      filename = '',
      hint = '',
      detected_labels = [],
      ai_detection = null,
      gemini_api_key = '',
      gemini_model = 'gemini-4-hydrogen',
      meal_type = 'L',
    } = req.body || {};

    const mlLabels = Array.isArray(detected_labels)
      ? detected_labels.map((s) => String(s).trim()).filter(Boolean)
      : [];

    const hasClientAi =
      ai_detection &&
      Array.isArray(ai_detection.search_terms) &&
      ai_detection.search_terms.length > 0;

    if (!image_base64 && !hint && mlLabels.length === 0 && !hasClientAi) {
      return res.status(400).json({ error: 'Provide an image or a food hint' });
    }

    let mode = 'local_smart_match';
    let detectedLabel = '';
    let terms = [];
    let confidence = 0.6;
    let notes = '';
    let geminiError = null;
    let modelUsed = null;

    if (hasClientAi) {
      mode = 'ai_vision';
      detectedLabel = String(ai_detection.detected_label || ai_detection.search_terms[0]);
      terms = ai_detection.search_terms.map((t) => String(t).trim()).filter(Boolean);
      confidence = Number(ai_detection.confidence || 0.88);
      modelUsed = String(ai_detection.model_used || 'gemini-4-hydrogen');
      notes = String(ai_detection.notes || `Detected by Gemini Vision (${modelUsed})`);
    } else {
      const combinedHint = [hint, ...mlLabels].filter(Boolean).join(', ');
      const { result: ai, error: gErr, modelUsed: srvModel } = await detectFoodWithGemini(
        image_base64,
        mime_type,
        combinedHint,
        gemini_api_key,
        gemini_model
      );
      geminiError = gErr;
      modelUsed = srvModel;
      if (ai && Array.isArray(ai.search_terms) && ai.search_terms.length > 0) {
        mode = 'ai_vision';
        detectedLabel = String(ai.detected_label || ai.search_terms[0]);
        terms = ai.search_terms.map((t) => String(t).trim()).filter(Boolean);
        confidence = Number(ai.confidence || 0.85);
        notes = String(ai.notes || `Detected by Gemini Vision (${modelUsed || 'gemini-4-hydrogen'})`);
      }
    }

    if (terms.length === 0 && mlLabels.length > 0) {
      mode = 'ml_kit_vision';
      detectedLabel = mlLabels.slice(0, 2).join(' · ');
      terms = [...mlLabels, ifHint(hint)].filter(Boolean);
      confidence = 0.82;
      notes = geminiError
        ? `On-device ML Kit Vision (Gemini fallback note: ${geminiError})`
        : 'Identified on-device via Google ML Kit Vision';
    }

    if (terms.length === 0) {
      const local = inferLocalSnapTerms({ hint, filename, imageBase64: image_base64 });
      if (local.mode) mode = local.mode;
      detectedLabel = local.detectedLabel;
      terms = local.terms;
      confidence = local.confidence;
      notes = geminiError ? `${local.notes} (Gemini note: ${geminiError})` : local.notes;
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
      if (matched.length < 12) {
        const brandAndGlobal = await searchGlobalUsdaFoods(term, 4);
        for (const g of brandAndGlobal) {
          if (!seenIds.has(g.food_id)) {
            seenIds.add(g.food_id);
            matched.push(g);
          }
        }
      }
      if (matched.length >= 12) break;
    }

    return res.json({
      mode,
      detected_label: detectedLabel,
      confidence,
      notes,
      model_used: modelUsed || null,
      gemini_configured: Boolean(String(process.env.GEMINI_API_KEY || config.geminiApiKey || '').trim()),
      items: matched.slice(0, 12),
    });
  } catch (err) {
    return res.status(500).json({ error: err.message });
  }
});

function ifHint(h) {
  return String(h || '').trim();
}

router.post('/test-gemini-key', requireAuth, async (req, res) => {
  const apiKey = String(req.body?.gemini_api_key || process.env.GEMINI_API_KEY || config.geminiApiKey || '').trim();
  if (!apiKey) return res.status(400).json({ error: 'gemini_api_key is required' });

  const discovered = await discoverGeminiVisionModels(apiKey);
  const candidates = [
    String(req.body?.gemini_model || '').trim(),
    'gemini-4-hydrogen',
    'gemini-4-hydrogen-preview',
    ...discovered,
    'gemini-3.8-flash',
    'gemini-3.5-flash',
    'gemini-3-flash-preview',
    'gemini-flash-latest',
    'gemini-2.5-flash',
  ].filter(Boolean);

  const tried = new Set();
  const errors = [];
  for (const model of candidates) {
    if (tried.has(model) || /2\.5-pro|2\.0-flash|1\.5/.test(model)) continue;
    tried.add(model);
    try {
      const controller = new AbortController();
      const timer = setTimeout(() => controller.abort(), 8000);
      const r = await fetch(
        `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent?key=${encodeURIComponent(apiKey)}`,
        {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          signal: controller.signal,
          body: JSON.stringify({ contents: [{ parts: [{ text: 'Reply with OK' }] }] }),
        }
      );
      clearTimeout(timer);
      if (r.ok) {
        return res.json({ ok: true, active_model: model, available_models: discovered });
      }
      const errTxt = await r.text().catch(() => '');
      errors.push(`${model} (${r.status}): ${errTxt.slice(0, 90)}`);
    } catch (e) {
      errors.push(`${model}: ${e.message}`);
    }
  }

  return res.status(400).json({
    ok: false,
    error: errors.slice(0, 3).join(' | ') || 'No active Gemini model available for this key',
    available_models: discovered,
  });
});

router.get('/custom/list', requireAuth, (req, res) => {
  const rows = appDb
    .prepare('SELECT * FROM custom_foods WHERE user_id = ? ORDER BY id DESC')
    .all(req.user.id);
  return res.json({ items: rows.map(formatCustomFood) });
});

router.post('/custom', requireAuth, async (req, res) => {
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
  await firestoreSync.upsertDoc('custom_foods', created);
  return res.status(201).json({ food: formatCustomFood(created) });
});

router.delete('/custom/:id', requireAuth, async (req, res) => {
  const info = appDb
    .prepare('DELETE FROM custom_foods WHERE id = ? AND user_id = ?')
    .run(Number(req.params.id), req.user.id);
  if (info.changes === 0) return res.status(404).json({ error: 'Custom food not found' });
  await firestoreSync.deleteDoc('custom_foods', req.params.id);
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
    } else if (Number(food_id) < 0) {
      foodRow = appDb
        .prepare('SELECT * FROM global_foods_cache WHERE fdc_id = ?')
        .get(Math.abs(Number(food_id)));
      if (!foodRow) return res.status(404).json({ error: 'Global food not found' });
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

  if (foodId < 0) {
    const globalFood = appDb
      .prepare('SELECT * FROM global_foods_cache WHERE fdc_id = ?')
      .get(Math.abs(foodId));
    if (!globalFood) return res.status(404).json({ error: 'Global food not found' });
    return res.json({ food: formatGlobalFood(globalFood) });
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
module.exports.upsertGlobalBarcodeFood = upsertGlobalBarcodeFood;
