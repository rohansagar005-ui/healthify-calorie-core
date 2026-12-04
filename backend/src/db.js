const fs = require('node:fs');
const path = require('node:path');
const { DatabaseSync } = require('node:sqlite');
const config = require('./config');

fs.mkdirSync(path.dirname(config.appDbPath), { recursive: true });

if (!fs.existsSync(config.foodsDbPath)) {
  throw new Error(`Missing foods database at ${config.foodsDbPath}`);
}

const foodsDb = new DatabaseSync(config.foodsDbPath, { readOnly: true });
const appDb = new DatabaseSync(config.appDbPath);

appDb.exec(`
  PRAGMA journal_mode = WAL;
  PRAGMA foreign_keys = ON;

  CREATE TABLE IF NOT EXISTS users (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL,
    email TEXT UNIQUE,
    phone TEXT UNIQUE,
    password_hash TEXT,
    gender TEXT NOT NULL DEFAULT 'male',
    age INTEGER NOT NULL DEFAULT 28,
    height_cm REAL NOT NULL DEFAULT 170,
    weight_kg REAL NOT NULL DEFAULT 70,
    target_weight_kg REAL NOT NULL DEFAULT 65,
    activity_level TEXT NOT NULL DEFAULT 'moderate',
    goal_type TEXT NOT NULL DEFAULT 'maintain',
    bmr REAL NOT NULL DEFAULT 1649,
    tdee REAL NOT NULL DEFAULT 2556,
    daily_calorie_budget INTEGER NOT NULL DEFAULT 2000,
    protein_budget_g REAL NOT NULL DEFAULT 100,
    carbs_budget_g REAL NOT NULL DEFAULT 250,
    fats_budget_g REAL NOT NULL DEFAULT 67,
    fibre_budget_g REAL NOT NULL DEFAULT 28,
    water_goal_ml INTEGER NOT NULL DEFAULT 2500,
    steps_goal INTEGER NOT NULL DEFAULT 8000,
    sleep_goal_hours REAL NOT NULL DEFAULT 8.0,
    onboarding_completed INTEGER NOT NULL DEFAULT 0,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    updated_at TEXT NOT NULL DEFAULT (datetime('now'))
  );

  CREATE TABLE IF NOT EXISTS otp_codes (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    identifier TEXT NOT NULL,
    code TEXT NOT NULL,
    expires_at TEXT NOT NULL,
    used INTEGER NOT NULL DEFAULT 0,
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
  );

  CREATE TABLE IF NOT EXISTS refresh_tokens (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id INTEGER NOT NULL,
    token_hash TEXT NOT NULL,
    expires_at TEXT NOT NULL,
    revoked INTEGER NOT NULL DEFAULT 0,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE
  );

  CREATE TABLE IF NOT EXISTS user_meal_preferences (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id INTEGER NOT NULL,
    meal_type TEXT NOT NULL,
    meal_type_int INTEGER NOT NULL,
    display_name TEXT NOT NULL,
    calories INTEGER NOT NULL,
    calories_percent REAL NOT NULL,
    protein_budget REAL NOT NULL,
    carbs_budget REAL NOT NULL,
    fats_budget REAL NOT NULL,
    fibre_budget REAL NOT NULL,
    UNIQUE(user_id, meal_type_int),
    FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE
  );

  CREATE TABLE IF NOT EXISTS custom_foods (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id INTEGER NOT NULL,
    food_name TEXT NOT NULL,
    food_category TEXT NOT NULL DEFAULT 'C',
    calories REAL NOT NULL DEFAULT 0,
    protein REAL NOT NULL DEFAULT 0,
    fats REAL NOT NULL DEFAULT 0,
    carbs REAL NOT NULL DEFAULT 0,
    fibre REAL NOT NULL DEFAULT 0,
    sugar REAL DEFAULT NULL,
    saturated_fats REAL DEFAULT NULL,
    cholesterol REAL DEFAULT NULL,
    sodium REAL DEFAULT NULL,
    calcium REAL DEFAULT NULL,
    iron REAL DEFAULT NULL,
    vitamin_c REAL DEFAULT NULL,
    vitamin_a REAL DEFAULT NULL,
    magnesium REAL DEFAULT NULL,
    zinc REAL DEFAULT NULL,
    measure_name TEXT NOT NULL DEFAULT 'serve',
    measure_weight REAL NOT NULL DEFAULT 100,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE
  );

  CREATE TABLE IF NOT EXISTS food_logs (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id INTEGER NOT NULL,
    diary_date TEXT NOT NULL,
    meal_type TEXT NOT NULL,
    meal_type_int INTEGER NOT NULL,
    food_id INTEGER NOT NULL,
    is_custom_food INTEGER NOT NULL DEFAULT 0,
    food_name TEXT NOT NULL,
    measure_id INTEGER,
    measure_name TEXT NOT NULL,
    measure_weight REAL NOT NULL,
    quantity REAL NOT NULL,
    calories REAL NOT NULL DEFAULT 0,
    protein REAL NOT NULL DEFAULT 0,
    fats REAL NOT NULL DEFAULT 0,
    carbs REAL NOT NULL DEFAULT 0,
    fibre REAL NOT NULL DEFAULT 0,
    sugar REAL NOT NULL DEFAULT 0,
    saturated_fats REAL NOT NULL DEFAULT 0,
    cholesterol REAL NOT NULL DEFAULT 0,
    sodium REAL NOT NULL DEFAULT 0,
    calcium REAL NOT NULL DEFAULT 0,
    iron REAL NOT NULL DEFAULT 0,
    vitamin_c REAL NOT NULL DEFAULT 0,
    vitamin_a REAL NOT NULL DEFAULT 0,
    magnesium REAL NOT NULL DEFAULT 0,
    zinc REAL NOT NULL DEFAULT 0,
    consumed_at TEXT NOT NULL DEFAULT (datetime('now')),
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE
  );

  CREATE TABLE IF NOT EXISTS my_meals (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id INTEGER NOT NULL,
    name TEXT NOT NULL,
    meal_type TEXT NOT NULL DEFAULT 'L',
    items_json TEXT NOT NULL,
    total_calories REAL NOT NULL DEFAULT 0,
    total_protein REAL NOT NULL DEFAULT 0,
    total_fats REAL NOT NULL DEFAULT 0,
    total_carbs REAL NOT NULL DEFAULT 0,
    total_fibre REAL NOT NULL DEFAULT 0,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE
  );

  CREATE TABLE IF NOT EXISTS workout_logs (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id INTEGER NOT NULL,
    diary_date TEXT NOT NULL,
    workout_id INTEGER NOT NULL,
    workout_name TEXT NOT NULL,
    level TEXT NOT NULL DEFAULT '',
    category TEXT NOT NULL DEFAULT '',
    duration_mins REAL NOT NULL DEFAULT 0,
    distance_km REAL NOT NULL DEFAULT 0,
    reps INTEGER NOT NULL DEFAULT 0,
    met REAL NOT NULL DEFAULT 0,
    calories_burned REAL NOT NULL DEFAULT 0,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE
  );

  CREATE TABLE IF NOT EXISTS water_logs (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id INTEGER NOT NULL,
    diary_date TEXT NOT NULL,
    amount_ml INTEGER NOT NULL DEFAULT 0,
    goal_ml INTEGER NOT NULL DEFAULT 2500,
    updated_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(user_id, diary_date),
    FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE
  );

  CREATE TABLE IF NOT EXISTS weight_logs (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id INTEGER NOT NULL,
    diary_date TEXT NOT NULL,
    weight_kg REAL NOT NULL,
    bmi REAL NOT NULL DEFAULT 0,
    note TEXT DEFAULT '',
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(user_id, diary_date),
    FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE
  );

  CREATE TABLE IF NOT EXISTS sleep_logs (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id INTEGER NOT NULL,
    diary_date TEXT NOT NULL,
    duration_hours REAL NOT NULL DEFAULT 0,
    bed_time TEXT DEFAULT '23:00',
    wake_time TEXT DEFAULT '07:00',
    quality TEXT DEFAULT 'Good',
    updated_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(user_id, diary_date),
    FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE
  );

  CREATE TABLE IF NOT EXISTS steps_logs (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id INTEGER NOT NULL,
    diary_date TEXT NOT NULL,
    steps INTEGER NOT NULL DEFAULT 0,
    goal_steps INTEGER NOT NULL DEFAULT 8000,
    distance_km REAL NOT NULL DEFAULT 0,
    calories_burned REAL NOT NULL DEFAULT 0,
    updated_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(user_id, diary_date),
    FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE
  );

  CREATE TABLE IF NOT EXISTS fasting_sessions (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id INTEGER NOT NULL,
    plan_name TEXT NOT NULL DEFAULT '16:8',
    fasting_hours INTEGER NOT NULL DEFAULT 16,
    eating_hours INTEGER NOT NULL DEFAULT 8,
    started_at TEXT NOT NULL,
    target_end_at TEXT NOT NULL,
    ended_at TEXT,
    is_active INTEGER NOT NULL DEFAULT 1,
    is_goal_met INTEGER NOT NULL DEFAULT 0,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE
  );

  CREATE INDEX IF NOT EXISTS idx_food_logs_user_date ON food_logs(user_id, diary_date, meal_type_int);
  CREATE INDEX IF NOT EXISTS idx_custom_foods_user ON custom_foods(user_id, food_name);
  CREATE INDEX IF NOT EXISTS idx_workout_logs_user_date ON workout_logs(user_id, diary_date);
  CREATE INDEX IF NOT EXISTS idx_weight_logs_user_date ON weight_logs(user_id, diary_date);
  CREATE INDEX IF NOT EXISTS idx_fasting_user_active ON fasting_sessions(user_id, is_active);

  CREATE TABLE IF NOT EXISTS progress_photos (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id INTEGER NOT NULL,
    diary_date TEXT NOT NULL,
    image_base64 TEXT NOT NULL,
    weight_kg REAL DEFAULT NULL,
    note TEXT DEFAULT '',
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE
  );

  CREATE INDEX IF NOT EXISTS idx_progress_photos_user_date ON progress_photos(user_id, diary_date DESC);

  CREATE TABLE IF NOT EXISTS global_foods_cache (
    fdc_id INTEGER PRIMARY KEY,
    food_name TEXT NOT NULL,
    food_category TEXT NOT NULL DEFAULT 'PF',
    calories REAL NOT NULL DEFAULT 0,
    protein REAL NOT NULL DEFAULT 0,
    fats REAL NOT NULL DEFAULT 0,
    carbs REAL NOT NULL DEFAULT 0,
    fibre REAL NOT NULL DEFAULT 0,
    sugar REAL DEFAULT NULL,
    saturated_fats REAL DEFAULT NULL,
    cholesterol REAL DEFAULT NULL,
    sodium REAL DEFAULT NULL,
    calcium REAL DEFAULT NULL,
    iron REAL DEFAULT NULL,
    vitamin_c REAL DEFAULT NULL,
    vitamin_a REAL DEFAULT NULL,
    magnesium REAL DEFAULT NULL,
    zinc REAL DEFAULT NULL,
    measure_name TEXT NOT NULL DEFAULT 'serve',
    measure_weight REAL NOT NULL DEFAULT 100,
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
  );

  CREATE TABLE IF NOT EXISTS food_requests (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id INTEGER NOT NULL,
    user_name TEXT DEFAULT '',
    user_email TEXT DEFAULT '',
    barcode TEXT DEFAULT '',
    food_name TEXT NOT NULL,
    brand TEXT DEFAULT '',
    pack_size TEXT DEFAULT '',
    notes TEXT DEFAULT '',
    status TEXT NOT NULL DEFAULT 'pending',
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE
  );
`);

function ensureColumns(table, cols) {
  const existing = new Set(appDb.prepare(`PRAGMA table_info(${table})`).all().map((c) => c.name));
  for (const [col, def] of cols) {
    if (!existing.has(col)) {
      appDb.exec(`ALTER TABLE ${table} ADD COLUMN ${col} ${def}`);
    }
  }
}

ensureColumns('users', [
  ['target_weight_kg', 'REAL NOT NULL DEFAULT 65'],
  ['water_goal_ml', 'INTEGER NOT NULL DEFAULT 2500'],
  ['steps_goal', 'INTEGER NOT NULL DEFAULT 8000'],
  ['sleep_goal_hours', 'REAL NOT NULL DEFAULT 8.0'],
  ['onboarding_completed', 'INTEGER NOT NULL DEFAULT 1'],
]);

const microCols = [
  ['sugar', 'REAL NOT NULL DEFAULT 0'],
  ['saturated_fats', 'REAL NOT NULL DEFAULT 0'],
  ['cholesterol', 'REAL NOT NULL DEFAULT 0'],
  ['sodium', 'REAL NOT NULL DEFAULT 0'],
  ['calcium', 'REAL NOT NULL DEFAULT 0'],
  ['iron', 'REAL NOT NULL DEFAULT 0'],
  ['vitamin_c', 'REAL NOT NULL DEFAULT 0'],
  ['vitamin_a', 'REAL NOT NULL DEFAULT 0'],
  ['magnesium', 'REAL NOT NULL DEFAULT 0'],
  ['zinc', 'REAL NOT NULL DEFAULT 0'],
];

ensureColumns('food_logs', microCols);
ensureColumns(
  'custom_foods',
  microCols.map(([c]) => [c, 'REAL DEFAULT NULL'])
);
ensureColumns('global_foods_cache', [
  ['barcode', 'TEXT DEFAULT NULL'],
  ['image_url', 'TEXT DEFAULT NULL'],
  ['source', 'TEXT DEFAULT NULL'],
]);
appDb.exec('CREATE INDEX IF NOT EXISTS idx_global_foods_barcode ON global_foods_cache(barcode);');

const { createFirestoreSync } = require('./firestoreSync');

// Seed curated True Elements & popular clean-label Indian/fitness brand foods into global_foods_cache
try {
  const brandFoodsPath = path.join(__dirname, '..', 'data', 'brand_foods.json');
  if (fs.existsSync(brandFoodsPath)) {
    const brandFoods = JSON.parse(fs.readFileSync(brandFoodsPath, 'utf8'));
    if (Array.isArray(brandFoods)) {
      const upsertBrand = appDb.prepare(
        `INSERT OR REPLACE INTO global_foods_cache (
          fdc_id, food_name, food_category, calories, protein, fats, carbs, fibre,
          sugar, saturated_fats, cholesterol, sodium, calcium, iron, vitamin_c, vitamin_a, magnesium, zinc,
          measure_name, measure_weight
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`
      );
      for (const b of brandFoods) {
        if (!b?.fdc_id || !b?.food_name) continue;
        upsertBrand.run(
          Number(b.fdc_id),
          String(b.food_name),
          String(b.food_category || 'PF'),
          Number(b.calories || 0),
          Number(b.protein || 0),
          Number(b.fats || 0),
          Number(b.carbs || 0),
          Number(b.fibre || 0),
          b.sugar ?? null,
          b.saturated_fats ?? null,
          b.cholesterol ?? null,
          b.sodium ?? null,
          b.calcium ?? null,
          b.iron ?? null,
          b.vitamin_c ?? null,
          b.vitamin_a ?? null,
          b.magnesium ?? null,
          b.zinc ?? null,
          String(b.measure_name || 'serve'),
          Number(b.measure_weight || 100)
        );
      }
    }
  }
} catch (err) {
  console.warn('[db] Could not seed brand_foods.json:', err.message);
}

const firestoreSync = createFirestoreSync({ appDb });

module.exports = { foodsDb, appDb, firestoreSync };
