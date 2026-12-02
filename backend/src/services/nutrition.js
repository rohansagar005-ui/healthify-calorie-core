/**
 * Core calorie, macro, micronutrient, and workout burn math
 * reverse-engineered from HealthifyMe v31.9:
 * - FoodLogUtils.getQuantityFactoredValue / calculateCalories / getPFCFRatioBalance
 * - foodlog micronutrients (sugar, saturated_fats, cholesterol, sodium, calcium, iron, vitamin_c, vitamin_a, magnesium, zinc)
 * - BaseWorkoutEnergyCalculator.computeRMR / computeKcal
 * - EnergyCalculatorDistance / EnergyCalculatorReps / calorieburnmap fallback
 * - MealTypeInterface$MealType
 */

const MEAL_TYPES = [
  { mealType: 'B', mealTypeInt: 0, displayName: 'Breakfast', defaultPercent: 0.25 },
  { mealType: 'SM', mealTypeInt: 1, displayName: 'Morning Snack', defaultPercent: 0.10 },
  { mealType: 'L', mealTypeInt: 2, displayName: 'Lunch', defaultPercent: 0.30 },
  { mealType: 'S', mealTypeInt: 3, displayName: 'Evening Snack', defaultPercent: 0.10 },
  { mealType: 'D', mealTypeInt: 4, displayName: 'Dinner', defaultPercent: 0.25 },
];

const MEAL_TYPE_MAP = Object.fromEntries(MEAL_TYPES.map((m) => [m.mealType, m]));

const ACTIVITY_MULTIPLIERS = {
  sedentary: 1.2,
  light: 1.375,
  moderate: 1.55,
  active: 1.725,
  very_active: 1.9,
};

const GOAL_ADJUSTMENTS = {
  lose: -500,
  mild_lose: -250,
  maintain: 0,
  gain: 300,
};

const MICRO_RDA_TARGETS = {
  sugar: 36,          // g (max recommended added/free sugar)
  saturated_fats: 20, // g
  cholesterol: 300,   // mg
  sodium: 2300,       // mg
  calcium: 1000,      // mg
  iron: 18,           // mg
  vitamin_c: 90,      // mg
  vitamin_a: 900,     // mcg
  magnesium: 400,     // mg
  zinc: 11,           // mg
};

function round2(n) {
  return Math.round((Number(n) || 0) * 100) / 100;
}

function getQuantityFactoredValue(basePer100g, quantity, measureWeight) {
  if (!measureWeight || measureWeight <= 0 || !quantity || quantity <= 0) {
    return 0;
  }
  return (Number(basePer100g || 0) * Number(quantity) * Number(measureWeight)) / 100.0;
}

function getPFCFRatioBalance({ protein = 0, fats = 0, carbs = 0, fibre = 0 }) {
  const pCal = Number(protein || 0) * 4.0;
  const fCal = Number(fats || 0) * 9.0;
  const cCal = Number(carbs || 0) * 4.0;
  const fibCal = Number(fibre || 0) * 4.0;
  const total = pCal + fCal + cCal;

  if (total <= 0) {
    return {
      percentages: { protein: 0, fats: 0, carbs: 0, fibre: 0 },
      balance: { protein: null, fats: null, carbs: null, fibre: null },
    };
  }

  const pPct = (pCal / total) * 100.0;
  const fPct = (fCal / total) * 100.0;
  const cPct = (cCal / total) * 100.0;
  const fibPct = (fibCal / total) * 100.0;

  const classify = (pct, lowMax, highMin) => {
    if (pct <= 0) return null;
    if (pct < lowMax) return 'LOW';
    if (pct > highMin) return 'HIGH';
    return 'BALANCED';
  };

  return {
    percentages: {
      protein: round2(pPct),
      fats: round2(fPct),
      carbs: round2(cPct),
      fibre: round2(fibPct),
    },
    balance: {
      protein: classify(pPct, 15.0, 25.0),
      fats: classify(fPct, 25.0, 35.0),
      carbs: classify(cPct, 45.0, 55.0),
      fibre: classify(fibPct, 10.0, 20.0),
    },
  };
}

/**
 * Computes micronutrients per 100g from explicit custom values if present,
 * or derives category/name/macro-based estimates for offline catalog items.
 */
function resolveMicrosPer100g(food) {
  const hasExplicit = [
    food.sugar,
    food.saturated_fats,
    food.cholesterol,
    food.sodium,
    food.calcium,
    food.iron,
    food.vitamin_c,
    food.vitamin_a,
    food.magnesium,
    food.zinc,
  ].some((v) => v != null);

  if (hasExplicit) {
    return {
      sugar: Number(food.sugar || 0),
      saturated_fats: Number(food.saturated_fats || 0),
      cholesterol: Number(food.cholesterol || 0),
      sodium: Number(food.sodium || 0),
      calcium: Number(food.calcium || 0),
      iron: Number(food.iron || 0),
      vitamin_c: Number(food.vitamin_c || 0),
      vitamin_a: Number(food.vitamin_a || 0),
      magnesium: Number(food.magnesium || 0),
      zinc: Number(food.zinc || 0),
      is_estimated: false,
    };
  }

  const name = String(food.food_name || '').toLowerCase();
  const cat = String(food.food_category || 'I').toUpperCase();
  const p = Number(food.protein || 0);
  const f = Number(food.fats || 0);
  const c = Number(food.carbs || 0);
  const fib = Number(food.fibre || 0);

  const isDairy = /milk|curd|yogurt|paneer|cheese|butter|ghee|lassi|khoya|cream/.test(name);
  const isAnimal = /egg|chicken|fish|mutton|prawn|salmon|tuna|meat|lamb|turkey/.test(name);
  const isVegOrFruit = /spinach|palak|broccoli|carrot|tomato|orange|lemon|apple|banana|mango|berry|salad|greens|kale|pepper|guava|amla/.test(name);
  const isSweet = /cake|sweet|sugar|jam|tart|chocolate|cookie|biscuit|ice cream|halwa|laddu|gulab|juice|cola/.test(name);
  const isPackagedOrRest = cat === 'PF' || cat === 'RF' || cat === 'R';

  const sugar = isSweet ? Math.max(0, c * 0.65) : isVegOrFruit ? Math.max(0, (c - fib) * 0.45) : Math.max(0, (c - fib) * 0.12);
  const saturatedFats = (isDairy || isAnimal) ? f * 0.55 : f * 0.25;
  const cholesterol = isAnimal ? (name.includes('egg') ? 370 : 65 + p * 1.2) : isDairy ? Math.min(120, f * 3.0) : 0;
  const sodium = isPackagedOrRest ? 240 + f * 8 + p * 6 : isDairy ? 55 : 28 + p * 3;
  const calcium = isDairy ? 140 + p * 14 : isVegOrFruit ? 45 + fib * 8 : 18 + p * 1.5 + fib * 4;
  const iron = isVegOrFruit || /dal|lentil|chickpea|rajma|bean|oats|ragi|parantha|roti/.test(name)
    ? 1.1 + fib * 0.35 + p * 0.12
    : isAnimal
      ? 1.4 + p * 0.08
      : 0.4 + fib * 0.2;
  const vitaminC = isVegOrFruit ? 18 + fib * 4.5 : cat === 'I' && fib > 1 ? 6 + fib * 1.5 : 1.5;
  const vitaminA = isDairy ? 45 + f * 8 : isVegOrFruit ? 90 + fib * 12 : isAnimal ? 35 : 8;
  const magnesium = 12 + fib * 8 + p * 1.8;
  const zinc = isAnimal ? 1.5 + p * 0.12 : 0.35 + p * 0.09 + fib * 0.12;

  return {
    sugar: round2(sugar),
    saturated_fats: round2(saturatedFats),
    cholesterol: round2(cholesterol),
    sodium: round2(sodium),
    calcium: round2(calcium),
    iron: round2(iron),
    vitamin_c: round2(vitaminC),
    vitamin_a: round2(vitaminA),
    magnesium: round2(magnesium),
    zinc: round2(zinc),
    is_estimated: true,
  };
}

function calculateFoodNutrition(food, quantity, measureWeight) {
  const calories = round2(getQuantityFactoredValue(food.calories, quantity, measureWeight));
  const protein = round2(getQuantityFactoredValue(food.protein, quantity, measureWeight));
  const fats = round2(getQuantityFactoredValue(food.fats, quantity, measureWeight));
  const carbs = round2(getQuantityFactoredValue(food.carbs, quantity, measureWeight));
  const fibre = round2(getQuantityFactoredValue(food.fibre, quantity, measureWeight));
  const totalGrams = round2(Number(quantity || 0) * Number(measureWeight || 0));

  const microsPer100 = resolveMicrosPer100g(food);
  const micros = {
    sugar: round2(getQuantityFactoredValue(microsPer100.sugar, quantity, measureWeight)),
    saturated_fats: round2(getQuantityFactoredValue(microsPer100.saturated_fats, quantity, measureWeight)),
    cholesterol: round2(getQuantityFactoredValue(microsPer100.cholesterol, quantity, measureWeight)),
    sodium: round2(getQuantityFactoredValue(microsPer100.sodium, quantity, measureWeight)),
    calcium: round2(getQuantityFactoredValue(microsPer100.calcium, quantity, measureWeight)),
    iron: round2(getQuantityFactoredValue(microsPer100.iron, quantity, measureWeight)),
    vitamin_c: round2(getQuantityFactoredValue(microsPer100.vitamin_c, quantity, measureWeight)),
    vitamin_a: round2(getQuantityFactoredValue(microsPer100.vitamin_a, quantity, measureWeight)),
    magnesium: round2(getQuantityFactoredValue(microsPer100.magnesium, quantity, measureWeight)),
    zinc: round2(getQuantityFactoredValue(microsPer100.zinc, quantity, measureWeight)),
    is_estimated: microsPer100.is_estimated,
  };

  return {
    calories,
    protein,
    fats,
    carbs,
    fibre,
    totalGrams,
    micros,
    micro_targets: MICRO_RDA_TARGETS,
    pfcf: getPFCFRatioBalance({ protein, fats, carbs, fibre }),
  };
}

function computeRmr({ gender = 'male', age = 28, heightCm = 170, weightKg = 70 }) {
  const genderOffset = String(gender).toLowerCase() === 'female' ? -161 : 5;
  return 10 * Number(weightKg) + 6.25 * Number(heightCm) - 5 * Number(age) + genderOffset;
}

function calculateBmrAndBudget({
  gender = 'male',
  age = 28,
  heightCm = 170,
  weightKg = 70,
  activityLevel = 'moderate',
  goalType = 'maintain',
  customCalorieBudget = null,
}) {
  const bmr = Math.round(computeRmr({ gender, age, heightCm, weightKg }));
  const multiplier = ACTIVITY_MULTIPLIERS[activityLevel] || ACTIVITY_MULTIPLIERS.moderate;
  const tdee = Math.round(bmr * multiplier);
  const delta = GOAL_ADJUSTMENTS[goalType] ?? 0;
  const rawTarget = customCalorieBudget != null ? Number(customCalorieBudget) : tdee + delta;
  const dailyCalorieBudget = Math.max(1200, Math.round(rawTarget));

  const proteinBudgetG = round2((dailyCalorieBudget * 0.2) / 4);
  const carbsBudgetG = round2((dailyCalorieBudget * 0.5) / 4);
  const fatsBudgetG = round2((dailyCalorieBudget * 0.3) / 9);
  const fibreBudgetG = round2((dailyCalorieBudget / 1000) * 14);

  const mealBudgets = MEAL_TYPES.map((m) => ({
    mealType: m.mealType,
    mealTypeInt: m.mealTypeInt,
    displayName: m.displayName,
    caloriesPercent: m.defaultPercent * 100,
    calories: Math.round(dailyCalorieBudget * m.defaultPercent),
    proteinBudget: round2(proteinBudgetG * m.defaultPercent),
    carbsBudget: round2(carbsBudgetG * m.defaultPercent),
    fatsBudget: round2(fatsBudgetG * m.defaultPercent),
    fibreBudget: round2(fibreBudgetG * m.defaultPercent),
  }));

  return {
    bmr,
    tdee,
    dailyCalorieBudget,
    proteinBudgetG,
    carbsBudgetG,
    fatsBudgetG,
    fibreBudgetG,
    mealBudgets,
  };
}

/**
 * Mirrors HealthifyMe's BaseWorkoutEnergyCalculator.computeKcal(rmr, met, durationMins),
 * polynomial distance MET, and calorieburnmap fallback for rep-based strength workouts.
 */
function calculateWorkoutCaloriesBurned({
  workout,
  userProfile,
  durationMins = 30,
  distanceKm = 0,
  reps = 0,
  calorieBurnMapPerMin = null,
}) {
  const rmr = computeRmr({
    gender: userProfile?.gender || 'male',
    age: userProfile?.age || 28,
    heightCm: userProfile?.height_cm || 170,
    weightKg: userProfile?.weight_kg || 70,
  });

  let effectiveMins = Number(durationMins || 0);
  if (effectiveMins <= 0 && workout.reps_flag && reps > 0) {
    const timePerRep = Number(workout.time_per_rep || 3) > 0 ? Number(workout.time_per_rep || 3) : 3;
    effectiveMins = (Number(reps) * timePerRep) / 60.0;
  }
  if (effectiveMins <= 0) {
    effectiveMins = 30;
  }

  let effectiveMet = Number(workout.met || 0);
  if (effectiveMet <= 0) {
    const lvl = String(workout.level || '').toLowerCase();
    if (calorieBurnMapPerMin && calorieBurnMapPerMin > 0) {
      const kcal = round2(calorieBurnMapPerMin * effectiveMins);
      const derivedMet = round2((kcal / (rmr / 24.0)) / (effectiveMins / 60.0));
      return {
        durationMins: round2(effectiveMins),
        met: derivedMet,
        caloriesBurned: kcal,
      };
    }
    effectiveMet = lvl.includes('vigorous') ? 5.5 : 3.8;
  }

  if (
    workout.distance_flag &&
    Number(distanceKm) > 0 &&
    effectiveMins > 0 &&
    workout.linear_coeff != null
  ) {
    const speedKmh = Number(distanceKm) / (effectiveMins / 60.0);
    const polyMet =
      Number(workout.cubic_coeff || 0) * Math.pow(speedKmh, 3) +
      Number(workout.square_coeff || 0) * Math.pow(speedKmh, 2) +
      Number(workout.linear_coeff || 0) * speedKmh +
      Number(workout.constant || 0);
    if (Number.isFinite(polyMet) && polyMet >= 1.2 && polyMet <= 25) {
      effectiveMet = polyMet;
    }
  }

  const caloriesBurned = round2((rmr / 24.0) * effectiveMet * (effectiveMins / 60.0));
  return {
    durationMins: round2(effectiveMins),
    met: round2(effectiveMet),
    caloriesBurned,
  };
}

function calculateStepsMetrics(steps, weightKg = 70, heightCm = 170) {
  const s = Math.max(0, Math.round(Number(steps || 0)));
  const strideMeters = (Number(heightCm || 170) * 0.415) / 100.0;
  const distanceKm = round2((s * strideMeters) / 1000.0);
  const caloriesBurned = round2(s * 0.04 * (Number(weightKg || 70) / 70.0));
  return { steps: s, distanceKm, caloriesBurned };
}

function calculateBmi(weightKg, heightCm) {
  const hMeters = Number(heightCm || 170) / 100.0;
  if (hMeters <= 0) return 0;
  return round2(Number(weightKg || 70) / (hMeters * hMeters));
}

function resolveMealType(input) {
  if (input == null) return MEAL_TYPE_MAP.B;
  const upper = String(input).trim().toUpperCase();
  if (MEAL_TYPE_MAP[upper]) return MEAL_TYPE_MAP[upper];
  const byInt = MEAL_TYPES.find((m) => String(m.mealTypeInt) === upper);
  if (byInt) return byInt;
  const byName = MEAL_TYPES.find((m) => m.displayName.toUpperCase() === upper);
  return byName || MEAL_TYPE_MAP.B;
}

module.exports = {
  MEAL_TYPES,
  MEAL_TYPE_MAP,
  ACTIVITY_MULTIPLIERS,
  GOAL_ADJUSTMENTS,
  MICRO_RDA_TARGETS,
  round2,
  getQuantityFactoredValue,
  getPFCFRatioBalance,
  resolveMicrosPer100g,
  calculateFoodNutrition,
  computeRmr,
  calculateBmrAndBudget,
  calculateWorkoutCaloriesBurned,
  calculateStepsMetrics,
  calculateBmi,
  resolveMealType,
};
