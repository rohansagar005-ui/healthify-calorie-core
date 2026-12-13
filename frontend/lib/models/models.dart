class MealBudget {
  final String mealType;
  final int mealTypeInt;
  final String displayName;
  final int calories;
  final double caloriesPercent;
  final double proteinBudget;
  final double carbsBudget;
  final double fatsBudget;
  final double fibreBudget;

  const MealBudget({
    required this.mealType,
    required this.mealTypeInt,
    required this.displayName,
    required this.calories,
    required this.caloriesPercent,
    required this.proteinBudget,
    required this.carbsBudget,
    required this.fatsBudget,
    required this.fibreBudget,
  });

  factory MealBudget.fromJson(Map<String, dynamic> json) => MealBudget(
        mealType: json['meal_type'] as String,
        mealTypeInt: (json['meal_type_int'] as num).toInt(),
        displayName: json['display_name'] as String,
        calories: (json['calories'] as num).toInt(),
        caloriesPercent: (json['calories_percent'] as num).toDouble(),
        proteinBudget: (json['protein_budget'] as num).toDouble(),
        carbsBudget: (json['carbs_budget'] as num).toDouble(),
        fatsBudget: (json['fats_budget'] as num).toDouble(),
        fibreBudget: (json['fibre_budget'] as num).toDouble(),
      );
}

class UserProfile {
  final int id;
  final String name;
  final String? email;
  final String? phone;
  final String gender;
  final int age;
  final double heightCm;
  final double weightKg;
  final double targetWeightKg;
  final String activityLevel;
  final String goalType;
  final double bmr;
  final double tdee;
  final int dailyCalorieBudget;
  final double proteinBudgetG;
  final double carbsBudgetG;
  final double fatsBudgetG;
  final double fibreBudgetG;
  final int waterGoalMl;
  final int stepsGoal;
  final double sleepGoalHours;
  final bool onboardingCompleted;
  final List<MealBudget> mealBudgets;

  const UserProfile({
    required this.id,
    required this.name,
    this.email,
    this.phone,
    required this.gender,
    required this.age,
    required this.heightCm,
    required this.weightKg,
    required this.targetWeightKg,
    required this.activityLevel,
    required this.goalType,
    required this.bmr,
    required this.tdee,
    required this.dailyCalorieBudget,
    required this.proteinBudgetG,
    required this.carbsBudgetG,
    required this.fatsBudgetG,
    required this.fibreBudgetG,
    required this.waterGoalMl,
    required this.stepsGoal,
    required this.sleepGoalHours,
    this.onboardingCompleted = true,
    required this.mealBudgets,
  });

  factory UserProfile.fromJson(Map<String, dynamic> json) => UserProfile(
        id: (json['id'] as num).toInt(),
        name: json['name'] as String,
        email: json['email'] as String?,
        phone: json['phone'] as String?,
        gender: (json['gender'] as String?) ?? 'male',
        age: (json['age'] as num?)?.toInt() ?? 28,
        heightCm: (json['height_cm'] as num?)?.toDouble() ?? 170,
        weightKg: (json['weight_kg'] as num?)?.toDouble() ?? 70,
        targetWeightKg: (json['target_weight_kg'] as num?)?.toDouble() ?? 65,
        activityLevel: (json['activity_level'] as String?) ?? 'moderate',
        goalType: (json['goal_type'] as String?) ?? 'maintain',
        bmr: (json['bmr'] as num?)?.toDouble() ?? 1650,
        tdee: (json['tdee'] as num?)?.toDouble() ?? 2550,
        dailyCalorieBudget: (json['daily_calorie_budget'] as num?)?.toInt() ?? 2000,
        proteinBudgetG: (json['protein_budget_g'] as num?)?.toDouble() ?? 100,
        carbsBudgetG: (json['carbs_budget_g'] as num?)?.toDouble() ?? 250,
        fatsBudgetG: (json['fats_budget_g'] as num?)?.toDouble() ?? 67,
        fibreBudgetG: (json['fibre_budget_g'] as num?)?.toDouble() ?? 28,
        waterGoalMl: (json['water_goal_ml'] as num?)?.toInt() ?? 2500,
        stepsGoal: (json['steps_goal'] as num?)?.toInt() ?? 8000,
        sleepGoalHours: (json['sleep_goal_hours'] as num?)?.toDouble() ?? 8.0,
        onboardingCompleted: (json['onboarding_completed'] as bool?) ?? true,
        mealBudgets: ((json['meal_budgets'] as List<dynamic>?) ?? [])
            .map((e) => MealBudget.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class MicroNutrients {
  final double sugar;
  final double saturatedFats;
  final double cholesterol;
  final double sodium;
  final double calcium;
  final double iron;
  final double vitaminC;
  final double vitaminA;
  final double magnesium;
  final double zinc;
  final bool isEstimated;

  const MicroNutrients({
    this.sugar = 0,
    this.saturatedFats = 0,
    this.cholesterol = 0,
    this.sodium = 0,
    this.calcium = 0,
    this.iron = 0,
    this.vitaminC = 0,
    this.vitaminA = 0,
    this.magnesium = 0,
    this.zinc = 0,
    this.isEstimated = true,
  });

  factory MicroNutrients.fromJson(Map<String, dynamic>? json) {
    final j = json ?? const <String, dynamic>{};
    return MicroNutrients(
      sugar: (j['sugar'] as num?)?.toDouble() ?? 0,
      saturatedFats: (j['saturated_fats'] as num?)?.toDouble() ?? 0,
      cholesterol: (j['cholesterol'] as num?)?.toDouble() ?? 0,
      sodium: (j['sodium'] as num?)?.toDouble() ?? 0,
      calcium: (j['calcium'] as num?)?.toDouble() ?? 0,
      iron: (j['iron'] as num?)?.toDouble() ?? 0,
      vitaminC: (j['vitamin_c'] as num?)?.toDouble() ?? 0,
      vitaminA: (j['vitamin_a'] as num?)?.toDouble() ?? 0,
      magnesium: (j['magnesium'] as num?)?.toDouble() ?? 0,
      zinc: (j['zinc'] as num?)?.toDouble() ?? 0,
      isEstimated: (j['is_estimated'] as bool?) ?? true,
    );
  }

  MicroNutrients scaled(double factor) => MicroNutrients(
        sugar: sugar * factor,
        saturatedFats: saturatedFats * factor,
        cholesterol: cholesterol * factor,
        sodium: sodium * factor,
        calcium: calcium * factor,
        iron: iron * factor,
        vitaminC: vitaminC * factor,
        vitaminA: vitaminA * factor,
        magnesium: magnesium * factor,
        zinc: zinc * factor,
        isEstimated: isEstimated,
      );

  Map<String, dynamic> toJson() => {
        'sugar': sugar,
        'saturated_fats': saturatedFats,
        'cholesterol': cholesterol,
        'sodium': sodium,
        'calcium': calcium,
        'iron': iron,
        'vitamin_c': vitaminC,
        'vitamin_a': vitaminA,
        'magnesium': magnesium,
        'zinc': zinc,
        'is_estimated': isEstimated,
      };
}

class FoodMeasure {
  final int? measureId;
  final int foodId;
  final String measureName;
  final double measureWeight;

  const FoodMeasure({
    required this.measureId,
    required this.foodId,
    required this.measureName,
    required this.measureWeight,
  });

  factory FoodMeasure.fromJson(Map<String, dynamic> json) => FoodMeasure(
        measureId: (json['measure_id'] as num?)?.toInt(),
        foodId: (json['food_id'] as num?)?.toInt() ?? 0,
        measureName: (json['measure_name'] as String?) ?? 'grams',
        measureWeight: (json['measure_weight'] as num?)?.toDouble() ?? 1.0,
      );

  Map<String, dynamic> toJson() => {
        'measure_id': measureId,
        'food_id': foodId,
        'measure_name': measureName,
        'measure_weight': measureWeight,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FoodMeasure &&
          measureId == other.measureId &&
          foodId == other.foodId &&
          measureName == other.measureName &&
          measureWeight == other.measureWeight;

  @override
  int get hashCode => Object.hash(measureId, foodId, measureName, measureWeight);
}

class PfcfRatio {
  final double proteinPct;
  final double fatsPct;
  final double carbsPct;
  final double fibrePct;
  final String? proteinBalance;
  final String? fatsBalance;
  final String? carbsBalance;
  final String? fibreBalance;

  const PfcfRatio({
    required this.proteinPct,
    required this.fatsPct,
    required this.carbsPct,
    required this.fibrePct,
    this.proteinBalance,
    this.fatsBalance,
    this.carbsBalance,
    this.fibreBalance,
  });

  factory PfcfRatio.fromJson(Map<String, dynamic> json) {
    final pct = (json['percentages'] as Map<String, dynamic>?) ?? {};
    final bal = (json['balance'] as Map<String, dynamic>?) ?? {};
    return PfcfRatio(
      proteinPct: (pct['protein'] as num?)?.toDouble() ?? 0,
      fatsPct: (pct['fats'] as num?)?.toDouble() ?? 0,
      carbsPct: (pct['carbs'] as num?)?.toDouble() ?? 0,
      fibrePct: (pct['fibre'] as num?)?.toDouble() ?? 0,
      proteinBalance: bal['protein'] as String?,
      fatsBalance: bal['fats'] as String?,
      carbsBalance: bal['carbs'] as String?,
      fibreBalance: bal['fibre'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'percentages': {
          'protein': proteinPct,
          'fats': fatsPct,
          'carbs': carbsPct,
          'fibre': fibrePct,
        },
        'balance': {
          'protein': proteinBalance,
          'fats': fatsBalance,
          'carbs': carbsBalance,
          'fibre': fibreBalance,
        },
      };
}

class FoodItem {
  final int foodId;
  final bool isCustomFood;
  final String foodName;
  final String foodCategory;
  final String foodGroup;
  final String? imageUrl;
  final double caloriesPer100g;
  final double proteinPer100g;
  final double fatsPer100g;
  final double carbsPer100g;
  final double fibrePer100g;
  final MicroNutrients microsPer100g;
  final FoodMeasure defaultMeasure;
  final List<FoodMeasure> measures;
  final PfcfRatio pfcf;

  const FoodItem({
    required this.foodId,
    required this.isCustomFood,
    required this.foodName,
    required this.foodCategory,
    this.foodGroup = 'meal',
    this.imageUrl,
    required this.caloriesPer100g,
    required this.proteinPer100g,
    required this.fatsPer100g,
    required this.carbsPer100g,
    required this.fibrePer100g,
    this.microsPer100g = const MicroNutrients(),
    required this.defaultMeasure,
    required this.measures,
    required this.pfcf,
  });

  factory FoodItem.fromJson(Map<String, dynamic> json) {
    final measures = ((json['measures'] as List<dynamic>?) ?? [])
        .map((e) => FoodMeasure.fromJson(e as Map<String, dynamic>))
        .toList();
    final def = json['default_measure'] != null
        ? FoodMeasure.fromJson(json['default_measure'] as Map<String, dynamic>)
        : (measures.isNotEmpty
            ? measures.first
            : FoodMeasure(measureId: null, foodId: (json['food_id'] as num).toInt(), measureName: 'grams', measureWeight: 100));
    return FoodItem(
      foodId: (json['food_id'] as num).toInt(),
      isCustomFood: (json['is_custom_food'] as bool?) ?? false,
      foodName: json['food_name'] as String,
      foodCategory: (json['food_category'] as String?) ?? 'I',
      foodGroup: (json['food_group'] as String?) ?? 'meal',
      imageUrl: json['image_url'] as String?,
      caloriesPer100g: (json['calories_per_100g'] as num).toDouble(),
      proteinPer100g: (json['protein_per_100g'] as num).toDouble(),
      fatsPer100g: (json['fats_per_100g'] as num).toDouble(),
      carbsPer100g: (json['carbs_per_100g'] as num).toDouble(),
      fibrePer100g: (json['fibre_per_100g'] as num).toDouble(),
      microsPer100g: MicroNutrients.fromJson(json['micros_per_100g'] as Map<String, dynamic>?),
      defaultMeasure: def,
      measures: measures.isNotEmpty ? measures : [def],
      pfcf: PfcfRatio.fromJson((json['pfcf'] as Map<String, dynamic>?) ?? {}),
    );
  }

  Map<String, dynamic> toJson() => {
        'food_id': foodId,
        'is_custom_food': isCustomFood,
        'food_name': foodName,
        'food_category': foodCategory,
        'food_group': foodGroup,
        'image_url': imageUrl,
        'calories_per_100g': caloriesPer100g,
        'protein_per_100g': proteinPer100g,
        'fats_per_100g': fatsPer100g,
        'carbs_per_100g': carbsPer100g,
        'fibre_per_100g': fibrePer100g,
        'micros_per_100g': microsPer100g.toJson(),
        'default_measure': defaultMeasure.toJson(),
        'measures': measures.map((m) => m.toJson()).toList(),
        'pfcf': pfcf.toJson(),
      };
}

class SnapAnalysisResult {
  final String mode;
  final String detectedLabel;
  final double confidence;
  final String notes;
  final String? modelUsed;
  final List<FoodItem> items;

  const SnapAnalysisResult({
    required this.mode,
    required this.detectedLabel,
    required this.confidence,
    required this.notes,
    this.modelUsed,
    required this.items,
  });

  factory SnapAnalysisResult.fromJson(Map<String, dynamic> json) => SnapAnalysisResult(
        mode: (json['mode'] as String?) ?? 'local_smart_match',
        detectedLabel: (json['detected_label'] as String?) ?? '',
        confidence: (json['confidence'] as num?)?.toDouble() ?? 0.6,
        notes: (json['notes'] as String?) ?? '',
        modelUsed: json['model_used'] as String?,
        items: ((json['items'] as List<dynamic>?) ?? [])
            .map((e) => FoodItem.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class BarcodeLookupOutcome {
  final FoodItem? food;
  final bool needsNutritionEnrichment;
  final Map<String, dynamic>? barcodeContext;

  const BarcodeLookupOutcome({
    this.food,
    this.needsNutritionEnrichment = false,
    this.barcodeContext,
  });
}

class FoodLogEntry {
  final int id;
  final String diaryDate;
  final String mealType;
  final int foodId;
  final bool isCustomFood;
  final String foodName;
  final int? measureId;
  final String measureName;
  final double measureWeight;
  final double quantity;
  final double calories;
  final double protein;
  final double fats;
  final double carbs;
  final double fibre;

  const FoodLogEntry({
    required this.id,
    required this.diaryDate,
    required this.mealType,
    required this.foodId,
    required this.isCustomFood,
    required this.foodName,
    this.measureId,
    required this.measureName,
    required this.measureWeight,
    required this.quantity,
    required this.calories,
    required this.protein,
    required this.fats,
    required this.carbs,
    required this.fibre,
  });

  factory FoodLogEntry.fromJson(Map<String, dynamic> json) => FoodLogEntry(
        id: (json['id'] as num).toInt(),
        diaryDate: json['diary_date'] as String,
        mealType: json['meal_type'] as String,
        foodId: (json['food_id'] as num).toInt(),
        isCustomFood: ((json['is_custom_food'] as num?) ?? 0) == 1,
        foodName: json['food_name'] as String,
        measureId: (json['measure_id'] as num?)?.toInt(),
        measureName: json['measure_name'] as String,
        measureWeight: (json['measure_weight'] as num).toDouble(),
        quantity: (json['quantity'] as num).toDouble(),
        calories: (json['calories'] as num).toDouble(),
        protein: (json['protein'] as num).toDouble(),
        fats: (json['fats'] as num).toDouble(),
        carbs: (json['carbs'] as num).toDouble(),
        fibre: (json['fibre'] as num).toDouble(),
      );
}

class MealSection {
  final String mealType;
  final int mealTypeInt;
  final String displayName;
  final int calorieBudget;
  final double caloriesConsumed;
  final double protein;
  final double fats;
  final double carbs;
  final double fibre;
  final List<FoodLogEntry> entries;

  const MealSection({
    required this.mealType,
    required this.mealTypeInt,
    required this.displayName,
    required this.calorieBudget,
    required this.caloriesConsumed,
    required this.protein,
    required this.fats,
    required this.carbs,
    required this.fibre,
    required this.entries,
  });

  factory MealSection.fromJson(Map<String, dynamic> json) => MealSection(
        mealType: json['meal_type'] as String,
        mealTypeInt: (json['meal_type_int'] as num).toInt(),
        displayName: json['display_name'] as String,
        calorieBudget: (json['calorie_budget'] as num).toInt(),
        caloriesConsumed: (json['calories_consumed'] as num).toDouble(),
        protein: (json['protein'] as num).toDouble(),
        fats: (json['fats'] as num).toDouble(),
        carbs: (json['carbs'] as num).toDouble(),
        fibre: (json['fibre'] as num).toDouble(),
        entries: ((json['entries'] as List<dynamic>?) ?? [])
            .map((e) => FoodLogEntry.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class DailySummary {
  final String date;
  final int budgetCalories;
  final double budgetProteinG;
  final double budgetCarbsG;
  final double budgetFatsG;
  final double budgetFibreG;
  final double consumedCalories;
  final double consumedProtein;
  final double consumedFats;
  final double consumedCarbs;
  final double consumedFibre;
  final MicroNutrients consumedMicros;
  final Map<String, double> microTargets;
  final double workoutBurnedCalories;
  final double stepsBurnedCalories;
  final double totalBurnedCalories;
  final double netCalories;
  final double remainingCalories;
  final PfcfRatio pfcf;
  final List<MealSection> meals;

  const DailySummary({
    required this.date,
    required this.budgetCalories,
    required this.budgetProteinG,
    required this.budgetCarbsG,
    required this.budgetFatsG,
    required this.budgetFibreG,
    required this.consumedCalories,
    required this.consumedProtein,
    required this.consumedFats,
    required this.consumedCarbs,
    required this.consumedFibre,
    this.consumedMicros = const MicroNutrients(),
    this.microTargets = const {},
    required this.workoutBurnedCalories,
    required this.stepsBurnedCalories,
    required this.totalBurnedCalories,
    required this.netCalories,
    required this.remainingCalories,
    required this.pfcf,
    required this.meals,
  });

  factory DailySummary.fromJson(Map<String, dynamic> json) {
    final budget = json['budget'] as Map<String, dynamic>;
    final consumed = json['consumed'] as Map<String, dynamic>;
    final burned = (json['burned'] as Map<String, dynamic>?) ?? {};
    final totalConsumed = (consumed['calories'] as num).toDouble();
    final totalBurned = (burned['total_calories'] as num?)?.toDouble() ?? 0;
    final rawTargets = (json['micro_targets'] as Map<String, dynamic>?) ?? {};
    return DailySummary(
      date: json['date'] as String,
      budgetCalories: (budget['calories'] as num).toInt(),
      budgetProteinG: (budget['protein_g'] as num).toDouble(),
      budgetCarbsG: (budget['carbs_g'] as num).toDouble(),
      budgetFatsG: (budget['fats_g'] as num).toDouble(),
      budgetFibreG: (budget['fibre_g'] as num).toDouble(),
      consumedCalories: totalConsumed,
      consumedProtein: (consumed['protein'] as num).toDouble(),
      consumedFats: (consumed['fats'] as num).toDouble(),
      consumedCarbs: (consumed['carbs'] as num).toDouble(),
      consumedFibre: (consumed['fibre'] as num).toDouble(),
      consumedMicros: MicroNutrients.fromJson(json['consumed_micros'] as Map<String, dynamic>?),
      microTargets: rawTargets.map((k, v) => MapEntry(k, (v as num).toDouble())),
      workoutBurnedCalories: (burned['workout_calories'] as num?)?.toDouble() ?? 0,
      stepsBurnedCalories: (burned['steps_calories'] as num?)?.toDouble() ?? 0,
      totalBurnedCalories: totalBurned,
      netCalories: (json['net_calories'] as num?)?.toDouble() ?? (totalConsumed - totalBurned),
      remainingCalories: (json['remaining_calories'] as num).toDouble(),
      pfcf: PfcfRatio.fromJson((json['pfcf'] as Map<String, dynamic>?) ?? {}),
      meals: ((json['meals'] as List<dynamic>?) ?? [])
          .map((e) => MealSection.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

class HistoryDay {
  final String diaryDate;
  final double calories;
  final double protein;
  final double fats;
  final double carbs;
  final double fibre;
  final int entryCount;

  const HistoryDay({
    required this.diaryDate,
    required this.calories,
    required this.protein,
    required this.fats,
    required this.carbs,
    required this.fibre,
    required this.entryCount,
  });

  factory HistoryDay.fromJson(Map<String, dynamic> json) => HistoryDay(
        diaryDate: json['diary_date'] as String,
        calories: (json['calories'] as num?)?.toDouble() ?? 0,
        protein: (json['protein'] as num?)?.toDouble() ?? 0,
        fats: (json['fats'] as num?)?.toDouble() ?? 0,
        carbs: (json['carbs'] as num?)?.toDouble() ?? 0,
        fibre: (json['fibre'] as num?)?.toDouble() ?? 0,
        entryCount: (json['entry_count'] as num?)?.toInt() ?? 0,
      );
}

class WorkoutItem {
  final int id;
  final String name;
  final String level;
  final String category;
  final double met;
  final String activityGroup;
  final bool distanceFlag;
  final bool repsFlag;
  final double timePerRep;
  final double? linearCoeff;
  final double? constant;
  final double? squareCoeff;
  final double? cubicCoeff;
  final String? imageUrl;
  final List<String> steps;

  const WorkoutItem({
    required this.id,
    required this.name,
    required this.level,
    required this.category,
    required this.met,
    required this.activityGroup,
    required this.distanceFlag,
    required this.repsFlag,
    required this.timePerRep,
    this.linearCoeff,
    this.constant,
    this.squareCoeff,
    this.cubicCoeff,
    this.imageUrl,
    this.steps = const [],
  });

  factory WorkoutItem.fromJson(Map<String, dynamic> json) => WorkoutItem(
        id: (json['id'] as num).toInt(),
        name: json['name'] as String,
        level: (json['level'] as String?) ?? '',
        category: (json['category'] as String?) ?? '',
        met: (json['met'] as num?)?.toDouble() ?? 3.5,
        activityGroup: (json['activity_group'] as String?) ?? '',
        distanceFlag: ((json['distance_flag'] as num?) ?? 0) == 1,
        repsFlag: ((json['reps_flag'] as num?) ?? 0) == 1,
        timePerRep: (json['time_per_rep'] as num?)?.toDouble() ?? 3.0,
        linearCoeff: (json['linear_coeff'] as num?)?.toDouble(),
        constant: (json['constant'] as num?)?.toDouble(),
        squareCoeff: (json['square_coeff'] as num?)?.toDouble(),
        cubicCoeff: (json['cubic_coeff'] as num?)?.toDouble(),
        imageUrl: json['image_url'] as String?,
        steps: ((json['steps'] as List<dynamic>?) ?? []).map((e) => e.toString()).toList(),
      );
}

class SplitExercise {
  final int workoutId;
  final String name;
  final String level;
  final int sets;
  final int reps;
  final int durationMins;
  final String note;
  final double met;
  final double estimatedCaloriesBurned;
  final String? imageUrl;
  final List<String> steps;

  const SplitExercise({
    required this.workoutId,
    required this.name,
    required this.level,
    required this.sets,
    required this.reps,
    required this.durationMins,
    required this.note,
    required this.met,
    required this.estimatedCaloriesBurned,
    this.imageUrl,
    this.steps = const [],
  });

  factory SplitExercise.fromJson(Map<String, dynamic> json) => SplitExercise(
        workoutId: (json['workout_id'] as num).toInt(),
        name: json['name'] as String,
        level: (json['level'] as String?) ?? '',
        sets: (json['sets'] as num?)?.toInt() ?? 3,
        reps: (json['reps'] as num?)?.toInt() ?? 10,
        durationMins: (json['duration_mins'] as num?)?.toInt() ?? 10,
        note: (json['note'] as String?) ?? '',
        met: (json['met'] as num?)?.toDouble() ?? 3.8,
        estimatedCaloriesBurned: (json['estimated_calories_burned'] as num?)?.toDouble() ?? 0,
        imageUrl: json['image_url'] as String?,
        steps: ((json['steps'] as List<dynamic>?) ?? []).map((e) => e.toString()).toList(),
      );
}

class WorkoutSplit {
  final String key;
  final String title;
  final String subtitle;
  final List<String> targetMuscles;
  final int totalDurationMins;
  final double totalEstimatedCalories;
  final List<SplitExercise> exercises;

  const WorkoutSplit({
    required this.key,
    required this.title,
    required this.subtitle,
    required this.targetMuscles,
    required this.totalDurationMins,
    required this.totalEstimatedCalories,
    required this.exercises,
  });

  factory WorkoutSplit.fromJson(Map<String, dynamic> json) => WorkoutSplit(
        key: json['key'] as String,
        title: json['title'] as String,
        subtitle: json['subtitle'] as String,
        targetMuscles: ((json['target_muscles'] as List<dynamic>?) ?? []).cast<String>(),
        totalDurationMins: (json['total_duration_mins'] as num?)?.toInt() ?? 45,
        totalEstimatedCalories: (json['total_estimated_calories'] as num?)?.toDouble() ?? 0,
        exercises: ((json['exercises'] as List<dynamic>?) ?? [])
            .map((e) => SplitExercise.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class WorkoutLogEntry {
  final int id;
  final String diaryDate;
  final int workoutId;
  final String workoutName;
  final String level;
  final String category;
  final double durationMins;
  final double distanceKm;
  final int reps;
  final double met;
  final double caloriesBurned;

  const WorkoutLogEntry({
    required this.id,
    required this.diaryDate,
    required this.workoutId,
    required this.workoutName,
    required this.level,
    required this.category,
    required this.durationMins,
    required this.distanceKm,
    required this.reps,
    required this.met,
    required this.caloriesBurned,
  });

  factory WorkoutLogEntry.fromJson(Map<String, dynamic> json) => WorkoutLogEntry(
        id: (json['id'] as num).toInt(),
        diaryDate: json['diary_date'] as String,
        workoutId: (json['workout_id'] as num).toInt(),
        workoutName: json['workout_name'] as String,
        level: (json['level'] as String?) ?? '',
        category: (json['category'] as String?) ?? '',
        durationMins: (json['duration_mins'] as num?)?.toDouble() ?? 0,
        distanceKm: (json['distance_km'] as num?)?.toDouble() ?? 0,
        reps: (json['reps'] as num?)?.toInt() ?? 0,
        met: (json['met'] as num?)?.toDouble() ?? 0,
        caloriesBurned: (json['calories_burned'] as num?)?.toDouble() ?? 0,
      );
}

class YogaGuideline {
  final String title;
  final String description;

  const YogaGuideline({required this.title, required this.description});

  factory YogaGuideline.fromJson(Map<String, dynamic> json) => YogaGuideline(
        title: (json['title'] as String?) ?? '',
        description: (json['description'] as String?) ?? '',
      );
}

class SavedMeal {
  final int id;
  final String name;
  final String mealType;
  final double totalCalories;
  final double totalProtein;
  final double totalFats;
  final double totalCarbs;
  final double totalFibre;
  final List<Map<String, dynamic>> items;

  const SavedMeal({
    required this.id,
    required this.name,
    required this.mealType,
    required this.totalCalories,
    required this.totalProtein,
    required this.totalFats,
    required this.totalCarbs,
    required this.totalFibre,
    required this.items,
  });

  factory SavedMeal.fromJson(Map<String, dynamic> json) => SavedMeal(
        id: (json['id'] as num).toInt(),
        name: json['name'] as String,
        mealType: (json['meal_type'] as String?) ?? 'L',
        totalCalories: (json['total_calories'] as num?)?.toDouble() ?? 0,
        totalProtein: (json['total_protein'] as num?)?.toDouble() ?? 0,
        totalFats: (json['total_fats'] as num?)?.toDouble() ?? 0,
        totalCarbs: (json['total_carbs'] as num?)?.toDouble() ?? 0,
        totalFibre: (json['total_fibre'] as num?)?.toDouble() ?? 0,
        items: ((json['items'] as List<dynamic>?) ?? []).cast<Map<String, dynamic>>(),
      );
}

class FastingSession {
  final int id;
  final String planName;
  final int fastingHours;
  final int eatingHours;
  final DateTime startedAt;
  final DateTime targetEndAt;
  final DateTime? endedAt;
  final bool isActive;
  final bool isGoalMet;

  const FastingSession({
    required this.id,
    required this.planName,
    required this.fastingHours,
    required this.eatingHours,
    required this.startedAt,
    required this.targetEndAt,
    this.endedAt,
    required this.isActive,
    required this.isGoalMet,
  });

  factory FastingSession.fromJson(Map<String, dynamic> json) => FastingSession(
        id: (json['id'] as num).toInt(),
        planName: (json['plan_name'] as String?) ?? '16:8',
        fastingHours: (json['fasting_hours'] as num?)?.toInt() ?? 16,
        eatingHours: (json['eating_hours'] as num?)?.toInt() ?? 8,
        startedAt: DateTime.parse(json['started_at'] as String),
        targetEndAt: DateTime.parse(json['target_end_at'] as String),
        endedAt: json['ended_at'] != null ? DateTime.parse(json['ended_at'] as String) : null,
        isActive: ((json['is_active'] as num?) ?? 0) == 1,
        isGoalMet: ((json['is_goal_met'] as num?) ?? 0) == 1,
      );
}

class WeightEntry {
  final String diaryDate;
  final double weightKg;
  final double bmi;

  const WeightEntry({required this.diaryDate, required this.weightKg, required this.bmi});

  factory WeightEntry.fromJson(Map<String, dynamic> json) => WeightEntry(
        diaryDate: json['diary_date'] as String,
        weightKg: (json['weight_kg'] as num).toDouble(),
        bmi: (json['bmi'] as num?)?.toDouble() ?? 0,
      );
}

class TrackerDailyState {
  final String date;
  final int waterMl;
  final int waterGoalMl;
  final double sleepHours;
  final double sleepGoalHours;
  final String bedTime;
  final String wakeTime;
  final String sleepQuality;
  final int steps;
  final int stepsGoal;
  final double stepsDistanceKm;
  final double stepsCaloriesBurned;
  final double currentWeightKg;
  final double targetWeightKg;
  final double bmi;
  final List<WeightEntry> weightHistory;
  final FastingSession? activeFasting;
  final List<FastingSession> fastingHistory;

  const TrackerDailyState({
    required this.date,
    required this.waterMl,
    required this.waterGoalMl,
    required this.sleepHours,
    required this.sleepGoalHours,
    required this.bedTime,
    required this.wakeTime,
    required this.sleepQuality,
    required this.steps,
    required this.stepsGoal,
    required this.stepsDistanceKm,
    required this.stepsCaloriesBurned,
    required this.currentWeightKg,
    required this.targetWeightKg,
    required this.bmi,
    required this.weightHistory,
    required this.activeFasting,
    required this.fastingHistory,
  });

  factory TrackerDailyState.fromJson(Map<String, dynamic> json) {
    final water = (json['water'] as Map<String, dynamic>?) ?? {};
    final sleep = (json['sleep'] as Map<String, dynamic>?) ?? {};
    final steps = (json['steps'] as Map<String, dynamic>?) ?? {};
    final weight = (json['weight'] as Map<String, dynamic>?) ?? {};
    final fasting = (json['fasting'] as Map<String, dynamic>?) ?? {};

    return TrackerDailyState(
      date: (json['date'] as String?) ?? '',
      waterMl: (water['amount_ml'] as num?)?.toInt() ?? 0,
      waterGoalMl: (water['goal_ml'] as num?)?.toInt() ?? 2500,
      sleepHours: (sleep['duration_hours'] as num?)?.toDouble() ?? 0,
      sleepGoalHours: (sleep['goal_hours'] as num?)?.toDouble() ?? 8.0,
      bedTime: (sleep['bed_time'] as String?) ?? '23:00',
      wakeTime: (sleep['wake_time'] as String?) ?? '07:00',
      sleepQuality: (sleep['quality'] as String?) ?? 'Good',
      steps: (steps['steps'] as num?)?.toInt() ?? 0,
      stepsGoal: (steps['goal_steps'] as num?)?.toInt() ?? 8000,
      stepsDistanceKm: (steps['distance_km'] as num?)?.toDouble() ?? 0,
      stepsCaloriesBurned: (steps['calories_burned'] as num?)?.toDouble() ?? 0,
      currentWeightKg: (weight['current_kg'] as num?)?.toDouble() ?? 70,
      targetWeightKg: (weight['target_kg'] as num?)?.toDouble() ?? 65,
      bmi: (weight['bmi'] as num?)?.toDouble() ?? 22,
      weightHistory: ((weight['history'] as List<dynamic>?) ?? [])
          .map((e) => WeightEntry.fromJson(e as Map<String, dynamic>))
          .toList(),
      activeFasting: fasting['active'] != null
          ? FastingSession.fromJson(fasting['active'] as Map<String, dynamic>)
          : null,
      fastingHistory: ((fasting['history'] as List<dynamic>?) ?? [])
          .map((e) => FastingSession.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

class ProgressPhoto {
  final int id;
  final String diaryDate;
  final String imageBase64;
  final double? weightKg;
  final String note;

  const ProgressPhoto({
    required this.id,
    required this.diaryDate,
    required this.imageBase64,
    this.weightKg,
    this.note = '',
  });

  factory ProgressPhoto.fromJson(Map<String, dynamic> json) => ProgressPhoto(
        id: (json['id'] as num).toInt(),
        diaryDate: (json['diary_date'] as String?) ?? '',
        imageBase64: (json['image_base64'] as String?) ?? '',
        weightKg: (json['weight_kg'] as num?)?.toDouble(),
        note: (json['note'] as String?) ?? '',
      );
}

class StreakBadge {
  final String key;
  final String title;
  final bool unlocked;

  const StreakBadge({required this.key, required this.title, required this.unlocked});

  factory StreakBadge.fromJson(Map<String, dynamic> json) => StreakBadge(
        key: (json['key'] as String?) ?? '',
        title: (json['title'] as String?) ?? '',
        unlocked: (json['unlocked'] as bool?) ?? false,
      );
}

class StreakSummary {
  final int currentStreakDays;
  final int totalLoggedDays;
  final int waterGoalDays;
  final int workoutsCompleted;
  final int progressPhotosCount;
  final List<StreakBadge> badges;

  const StreakSummary({
    this.currentStreakDays = 0,
    this.totalLoggedDays = 0,
    this.waterGoalDays = 0,
    this.workoutsCompleted = 0,
    this.progressPhotosCount = 0,
    this.badges = const [],
  });

  factory StreakSummary.fromJson(Map<String, dynamic> json) => StreakSummary(
        currentStreakDays: (json['current_streak_days'] as num?)?.toInt() ?? 0,
        totalLoggedDays: (json['total_logged_days'] as num?)?.toInt() ?? 0,
        waterGoalDays: (json['water_goal_days'] as num?)?.toInt() ?? 0,
        workoutsCompleted: (json['workouts_completed'] as num?)?.toInt() ?? 0,
        progressPhotosCount: (json['progress_photos_count'] as num?)?.toInt() ?? 0,
        badges: ((json['badges'] as List<dynamic>?) ?? [])
            .map((e) => StreakBadge.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class DietPlanMeal {
  final String mealType;
  final String displayName;
  final int targetCalories;
  final List<FoodItem> suggestions;

  const DietPlanMeal({
    required this.mealType,
    required this.displayName,
    required this.targetCalories,
    required this.suggestions,
  });

  factory DietPlanMeal.fromJson(Map<String, dynamic> json) => DietPlanMeal(
        mealType: (json['meal_type'] as String?) ?? 'B',
        displayName: (json['display_name'] as String?) ?? 'Meal',
        targetCalories: (json['target_calories'] as num?)?.toInt() ?? 400,
        suggestions: ((json['suggestions'] as List<dynamic>?) ?? [])
            .map((e) => FoodItem.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}
