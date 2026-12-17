import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/models.dart';
import '../services/api_client.dart';
import '../services/barcode_image_reader.dart';
import '../services/ml_food_labeler.dart';
import '../theme/app_theme.dart';
import '../widgets/calorie_widgets.dart';

enum _FoodsSection { search, snap, plan, meals }

class CalculatorTab extends StatefulWidget {
  final ApiClient api;
  final String initialMealType;
  final String selectedDate;
  final int snapTrigger;
  final DailySummary? summary;
  final bool loadingSummary;
  final Future<void> Function()? onRefresh;
  final VoidCallback? onBackToToday;
  final VoidCallback onFoodLogged;
  final Future<void> Function(FoodLogEntry entry, double newQty)? onUpdateQuantity;
  final Future<void> Function(int entryId)? onDeleteEntry;
  final bool initialShowAddScreen;

  const CalculatorTab({
    super.key,
    required this.api,
    required this.initialMealType,
    required this.selectedDate,
    this.snapTrigger = 0,
    this.summary,
    this.loadingSummary = false,
    this.onRefresh,
    this.onBackToToday,
    required this.onFoodLogged,
    this.onUpdateQuantity,
    this.onDeleteEntry,
    this.initialShowAddScreen = false,
  });

  @override
  State<CalculatorTab> createState() => _CalculatorTabState();
}

class _CalculatorTabState extends State<CalculatorTab> {
  static const List<({String type, String title, IconData icon})> _mealSlots = [
    (type: 'B', title: 'Breakfast', icon: Icons.wb_sunny_outlined),
    (type: 'SM', title: 'Morning Snack', icon: Icons.local_cafe_outlined),
    (type: 'L', title: 'Lunch', icon: Icons.restaurant_menu_rounded),
    (type: 'S', title: 'Evening Snack', icon: Icons.bakery_dining_outlined),
    (type: 'D', title: 'Dinner', icon: Icons.nights_stay_outlined),
  ];

  final _searchCtrl = TextEditingController();
  final _snapHintCtrl = TextEditingController();
  final ImagePicker _picker = ImagePicker();
  Timer? _debounce;

  List<FoodItem> _results = [];
  List<FoodItem> _recentCache = [];
  List<SavedMeal> _savedMeals = [];
  List<DietPlanMeal> _dietPlan = [];
  bool _loading = false;
  bool _loadingMore = false;
  bool _loadingPlan = false;
  bool _hasMore = true;
  int _offset = 0;
  _FoodsSection _section = _FoodsSection.search;
  late bool _addingMode;
  String? _error;
  String _category = '';
  bool _includeGlobal = true;
  late String _mealType;

  // Snap Food Photo state
  Uint8List? _snapBytes;
  String? _snapFilename;
  List<String> _mlDetectedLabels = [];
  bool _analyzingSnap = false;
  SnapAnalysisResult? _snapResult;
  final Set<int> _selectedSnapIds = {};

  @override
  void initState() {
    super.initState();
    _mealType = widget.initialMealType;
    _addingMode = widget.initialShowAddScreen || widget.snapTrigger > 0;
    if (widget.snapTrigger > 0) {
      _section = _FoodsSection.snap;
    }
    _initRecentAndSearch();
    _loadSavedMeals();
  }

  Future<void> _initRecentAndSearch() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('recent_foods_v1');
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as List<dynamic>;
        _recentCache = decoded
            .map((e) => FoodItem.fromJson(e as Map<String, dynamic>))
            .toList();
        if (mounted && _results.isEmpty) {
          setState(() => _results = List<FoodItem>.from(_recentCache));
        }
      }
    } catch (_) {}
    await _runSearch('');
  }

  Future<void> _recordRecentFood(FoodItem food) async {
    _recentCache.removeWhere(
      (f) => f.foodId == food.foodId && f.isCustomFood == food.isCustomFood,
    );
    _recentCache.insert(0, food);
    if (_recentCache.length > 12) {
      _recentCache = _recentCache.sublist(0, 12);
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'recent_foods_v1',
        jsonEncode(_recentCache.map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  @override
  void didUpdateWidget(covariant CalculatorTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialMealType != widget.initialMealType) {
      _mealType = widget.initialMealType;
      _runSearch(_searchCtrl.text);
    }
    if (oldWidget.snapTrigger != widget.snapTrigger && widget.snapTrigger > 0) {
      setState(() {
        _addingMode = true;
        _section = _FoodsSection.snap;
      });
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    _snapHintCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSavedMeals() async {
    try {
      final meals = await widget.api.getSavedMeals();
      if (mounted) setState(() => _savedMeals = meals);
    } catch (_) {}
  }

  Future<void> _loadDietPlan() async {
    if (_loadingPlan) return;
    setState(() => _loadingPlan = true);
    try {
      final plan = await widget.api.getDietPlan();
      if (mounted) setState(() => _dietPlan = plan);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loadingPlan = false);
    }
  }

  Future<void> _runSearch(String query, {bool append = false}) async {
    const pageSize = 40;
    if (append) {
      setState(() => _loadingMore = true);
    } else {
      setState(() {
        _loading = true;
        _error = null;
        _offset = 0;
        _hasMore = true;
      });
    }
    try {
      final items = await widget.api.searchFoods(
        query: query.trim(),
        mealType: _mealType,
        category: _category.isEmpty ? null : _category,
        includeGlobal: _includeGlobal && query.trim().length >= 2,
        limit: pageSize,
        offset: append ? _offset : 0,
      );
      if (mounted) {
        setState(() {
          if (append) {
            _results.addAll(items);
          } else if (query.trim().isEmpty && _recentCache.isNotEmpty) {
            final filteredRecent = _category.isEmpty
                ? _recentCache
                : _recentCache
                    .where((f) => f.foodCategory == _category)
                    .toList();
            final seen = <String>{};
            final merged = <FoodItem>[];
            for (final f in [...filteredRecent, ...items]) {
              final k = '${f.isCustomFood ? 'c' : 'f'}:${f.foodId}';
              if (seen.add(k)) merged.add(f);
            }
            _results = merged;
          } else {
            _results = items;
          }
          _offset = _results.length;
          _hasMore = items.length >= pageSize;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  Future<void> _openBarcodeLookup() async {
    final code = await showDialog<String>(
      context: context,
      builder: (_) => _BarcodeEntryDialog(picker: _picker),
    );
    if (code == null || code.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    BarcodeLookupOutcome? outcome;
    Object? lookupErr;
    try {
      outcome = await widget.api.lookupBarcodeDetailed(code);
    } catch (e) {
      lookupErr = e;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
    if (!mounted) return;

    if (lookupErr != null) {
      final msg = lookupErr.toString().toLowerCase();
      if (msg.contains('not found') || msg.contains('404')) {
        await _openRequestFoodDialog(barcode: code);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Couldn’t look up that barcode right now. Please try again.'),
          ),
        );
      }
      return;
    }

    if (outcome != null && !outcome.needsNutritionEnrichment && outcome.food != null) {
      await _openCalculator(outcome.food!);
      return;
    }

    await _openRequestFoodDialog(
      barcode: code,
      existingName: outcome?.food?.foodName,
      barcodeContext: outcome?.barcodeContext,
    );
  }

  Future<void> _openRequestFoodDialog({
    String barcode = '',
    String? existingName,
    Map<String, dynamic>? barcodeContext,
    String? initialFoodName,
  }) async {
    final submittedName = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _RequestMissingFoodDialog(
        api: widget.api,
        barcode: barcode,
        existingName: existingName,
        barcodeContext: barcodeContext,
        initialFoodName: initialFoodName,
      ),
    );

    if (submittedName != null && submittedName.isNotEmpty && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Thanks! Request for "$submittedName" sent to our team — we’ll add it soon.'),
        ),
      );
    }
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 280), () => _runSearch(value));
  }

  Future<void> _pickAndAnalyzePhoto(ImageSource source) async {
    XFile? file;
    try {
      file = await _picker.pickImage(
        source: source,
        maxWidth: 1200,
        imageQuality: 85,
        requestFullMetadata: false,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Photo pick failed: $e')));
      }
      return;
    }
    if (file == null) return;

    try {
      final bytes = await file.readAsBytes();
      final labels = await detectFoodLabelsFromPath(file.path);
      if (!mounted) return;
      setState(() {
        _snapBytes = bytes;
        _snapFilename = file!.name;
        _mlDetectedLabels = labels;
      });
      await _analyzeSnap();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Photo analysis failed: $e')));
      }
    }
  }

  Future<void> _configureGeminiKey() async {
    final existing = await widget.api.getGeminiKey();
    final existingModel = await widget.api.getGeminiModel();
    final ctrl = TextEditingController(text: existing ?? '');
    if (!mounted) return;
    bool verifying = false;
    String? dialogErr;
    final verifiedModel = await showDialog<String?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Gemini AI Vision Key'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                existingModel != null
                    ? 'Active model: $existingModel. Paste a Gemini API key from aistudio.google.com to use Gemini 4 Hydrogen or auto-select the latest active model.'
                    : 'Paste a free Gemini API key (from aistudio.google.com). Automatically detects Gemini 4 Hydrogen or the newest active vision model for your key.',
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: ctrl,
                decoration: const InputDecoration(labelText: 'Gemini API Key (AIza...)'),
              ),
              if (dialogErr != null) ...[
                const SizedBox(height: 8),
                Text(dialogErr!, style: TextStyle(fontSize: 11, color: Theme.of(ctx).colorScheme.error)),
              ],
            ],
          ),
          actions: [
            TextButton(onPressed: verifying ? null : () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: verifying
                  ? null
                  : () async {
                      setD(() {
                        verifying = true;
                        dialogErr = null;
                      });
                      try {
                        final model = await widget.api.testAndSaveGeminiKey(ctrl.text);
                        if (ctx.mounted) Navigator.pop(ctx, model ?? '');
                      } catch (e) {
                        setD(() {
                          verifying = false;
                          dialogErr = e.toString();
                        });
                      }
                    },
              child: Text(verifying ? 'Verifying...' : 'Verify & Save'),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
    if (verifiedModel != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            verifiedModel.isEmpty ? 'Gemini key cleared' : 'Gemini ready ($verifiedModel)',
          ),
        ),
      );
      if (_snapBytes != null && verifiedModel.isNotEmpty) await _analyzeSnap();
    }
  }

  Future<void> _analyzeSnap() async {
    if (_snapBytes == null && _snapHintCtrl.text.trim().isEmpty && _mlDetectedLabels.isEmpty) return;
    setState(() {
      _analyzingSnap = true;
      _error = null;
    });
    try {
      final res = await widget.api.snapAnalyzeFood(
        imageBase64: _snapBytes != null ? base64Encode(_snapBytes!) : null,
        mimeType: 'image/jpeg',
        filename: _snapFilename,
        hint: _snapHintCtrl.text.trim().isEmpty ? null : _snapHintCtrl.text.trim(),
        detectedLabels: _mlDetectedLabels,
        mealType: _mealType,
      );
      if (mounted) {
        setState(() {
          _snapResult = res;
          _selectedSnapIds
            ..clear()
            ..addAll(res.items.take(2).map((e) => e.foodId));
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _analyzingSnap = false);
    }
  }

  Future<void> _openCalculator(FoodItem food) async {
    final logged = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (_) => FoodCalculatorSheet(
        food: food,
        initialMealType: _mealType,
        onLogFood: (measure, quantity, mealType) async {
          await widget.api.logFood(
            diaryDate: widget.selectedDate,
            mealType: mealType,
            foodId: food.foodId,
            isCustomFood: food.isCustomFood,
            measureId: measure.measureId,
            measureName: measure.measureName,
            measureWeight: measure.measureWeight,
            quantity: quantity,
          );
        },
      ),
    );
    if (logged == true && mounted) {
      await _recordRecentFood(food);
      setState(() => _addingMode = false);
      widget.onFoodLogged();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Logged ${food.foodName}')),
        );
      }
    }
  }

  Future<void> _openCreateCustomFood() async {
    final nameCtrl = TextEditingController();
    final calCtrl = TextEditingController();
    final proCtrl = TextEditingController(text: '0');
    final carbCtrl = TextEditingController(text: '0');
    final fatCtrl = TextEditingController(text: '0');
    final fibCtrl = TextEditingController(text: '0');
    final unitCtrl = TextEditingController(text: 'serve');
    final weightCtrl = TextEditingController(text: '100');

    final created = await showDialog<FoodItem>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New Custom Food (per 100g)'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Food Name')),
              const SizedBox(height: 8),
              TextField(controller: calCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Calories / 100g')),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: TextField(controller: proCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Protein (g)'))),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: carbCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Carbs (g)'))),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: TextField(controller: fatCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Fats (g)'))),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: fibCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Fibre (g)'))),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: TextField(controller: unitCtrl, decoration: const InputDecoration(labelText: 'Serving Name'))),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: weightCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Weight (g)'))),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              if (nameCtrl.text.trim().isEmpty || calCtrl.text.trim().isEmpty) return;
              final item = await widget.api.createCustomFood(
                foodName: nameCtrl.text.trim(),
                caloriesPer100g: double.tryParse(calCtrl.text) ?? 0,
                proteinPer100g: double.tryParse(proCtrl.text) ?? 0,
                fatsPer100g: double.tryParse(fatCtrl.text) ?? 0,
                carbsPer100g: double.tryParse(carbCtrl.text) ?? 0,
                fibrePer100g: double.tryParse(fibCtrl.text) ?? 0,
                measureName: unitCtrl.text.trim().isEmpty ? 'serve' : unitCtrl.text.trim(),
                measureWeight: double.tryParse(weightCtrl.text) ?? 100,
              );
              if (ctx.mounted) Navigator.pop(ctx, item);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (created != null) {
      await _runSearch(_searchCtrl.text);
      if (mounted) await _openCalculator(created);
    }
  }

  Future<void> _openCreateSavedMeal() async {
    final nameCtrl = TextEditingController();
    String mealType = _mealType;
    final selected = <FoodItem>[];
    final qCtrl = TextEditingController();
    List<FoodItem> candidates = _results.take(8).toList();

    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Create Saved Meal Combo'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Meal Name (e.g. Dal + Roti Lunch)')),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: mealType,
                    decoration: const InputDecoration(labelText: 'Default Meal Slot', isDense: true),
                    items: const [
                      DropdownMenuItem(value: 'B', child: Text('Breakfast')),
                      DropdownMenuItem(value: 'SM', child: Text('Morning Snack')),
                      DropdownMenuItem(value: 'L', child: Text('Lunch')),
                      DropdownMenuItem(value: 'S', child: Text('Evening Snack')),
                      DropdownMenuItem(value: 'D', child: Text('Dinner')),
                    ],
                    onChanged: (v) => setD(() => mealType = v ?? 'L'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: qCtrl,
                    decoration: InputDecoration(
                      labelText: 'Search food to add',
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.search),
                        onPressed: () async {
                          final found = await widget.api.searchFoods(query: qCtrl.text.trim(), limit: 10);
                          setD(() => candidates = found);
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (selected.isNotEmpty) ...[
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: selected
                          .map((f) => InputChip(label: Text(f.foodName), onDeleted: () => setD(() => selected.remove(f))))
                          .toList(),
                    ),
                    const SizedBox(height: 8),
                  ],
                  ...candidates.take(6).map(
                        (f) => ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(f.foodName),
                          subtitle: Text('1 ${f.defaultMeasure.measureName} (${((f.caloriesPer100g * f.defaultMeasure.measureWeight) / 100).round()} kcal)'),
                          trailing: IconButton(
                            icon: const Icon(Icons.add_circle_outline),
                            onPressed: () => setD(() => selected.add(f)),
                          ),
                        ),
                      ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                if (nameCtrl.text.trim().isEmpty || selected.isEmpty) return;
                await widget.api.createSavedMeal(
                  name: nameCtrl.text.trim(),
                  mealType: mealType,
                  items: selected
                      .map(
                        (f) => {
                          'food_id': f.foodId,
                          'is_custom_food': f.isCustomFood,
                          'measure_id': f.defaultMeasure.measureId,
                          'measure_name': f.defaultMeasure.measureName,
                          'measure_weight': f.defaultMeasure.measureWeight,
                          'quantity': 1,
                        },
                      )
                      .toList(),
                );
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: const Text('Save Meal'),
            ),
          ],
        ),
      ),
    );
    if (created == true) {
      await _loadSavedMeals();
    }
  }

  String _mealTitle(String mealType) {
    for (final s in _mealSlots) {
      if (s.type == mealType) return s.title;
    }
    return 'Meal';
  }

  void _openAddForMeal(String mealType) {
    setState(() {
      _mealType = mealType;
      _addingMode = true;
    });
    _runSearch(_searchCtrl.text);
  }

  Future<void> _promptEditQty(BuildContext context, FoodLogEntry entry) async {
    if (widget.onUpdateQuantity == null) return;
    final ctrl = TextEditingController(
      text: entry.quantity == entry.quantity.roundToDouble()
          ? entry.quantity.toInt().toString()
          : entry.quantity.toString(),
    );
    final result = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Edit ${entry.foodName}'),
        content: TextField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: 'Quantity (${entry.measureName})'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              final val = double.tryParse(ctrl.text);
              if (val != null && val > 0) Navigator.pop(ctx, val);
            },
            child: const Text('Update'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (result != null) {
      await widget.onUpdateQuantity!(entry, result);
    }
  }

  Widget _buildMealsOverview(ColorScheme cs, bool isDark, bool isPastDay) {
    final data = widget.summary;
    final mealsByType = <String, MealSection>{
      for (final m in data?.meals ?? const <MealSection>[]) m.mealType: m,
    };
    final eatenCal = data?.consumedCalories ?? 0;
    final budgetCal = data?.budgetCalories ?? 0;
    final totalAllowance = budgetCal + (data?.totalBurnedCalories ?? 0);

    return RefreshIndicator(
      onRefresh: () async {
        if (widget.onRefresh != null) {
          await widget.onRefresh!();
        }
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 110),
        children: [
          if (isPastDay) ...[
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: cs.secondaryContainer.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(Icons.auto_awesome, size: 15, color: cs.primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Logging foods for past date: ${widget.selectedDate}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (widget.onBackToToday != null)
                    TextButton(
                      style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                      onPressed: widget.onBackToToday,
                      child: const Text('Today'),
                    ),
                ],
              ),
            ),
          ],
          MensuraCard(
            radius: 18,
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Daily Meals (${widget.selectedDate})',
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        data == null
                            ? (widget.loadingSummary ? 'Loading meals...' : 'Tap any meal below to log food')
                            : '${data.remainingCalories >= 0 ? '${data.remainingCalories.round()} kcal left for food' : '${data.remainingCalories.abs().round()} kcal over budget'} · P ${data.consumedProtein.round()}g · C ${data.consumedCarbs.round()}g · F ${data.consumedFats.round()}g',
                        style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  budgetCal > 0
                      ? '${eatenCal.round()} / ${totalAllowance.round()} kcal'
                      : '${eatenCal.round()} kcal',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: cs.primary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          for (final slot in _mealSlots) ...[
            Builder(
              builder: (context) {
                final group = mealsByType[slot.type];
                final entries = group?.entries ?? const <FoodLogEntry>[];
                final cal = group?.caloriesConsumed ?? 0.0;
                final budget = group?.calorieBudget ?? 0;
                final overMeal = budget > 0 && cal > budget;

                return MensuraCard(
                  margin: const EdgeInsets.only(bottom: 12),
                  radius: 20,
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => _openAddForMeal(slot.type),
                        child: Row(
                          children: [
                            Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                color: isDark
                                    ? MensuraTokens.surfaceMutedDark
                                    : MensuraTokens.surfaceMutedLight,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isDark
                                      ? MensuraTokens.borderDark
                                      : MensuraTokens.borderLight,
                                ),
                              ),
                              child: Icon(slot.icon, size: 19, color: cs.onSurface),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    slot.title,
                                    style: const TextStyle(
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: -0.3,
                                    ),
                                  ),
                                  Text(
                                    budget > 0
                                        ? '${cal.toStringAsFixed(0)} / $budget kcal'
                                        : '${cal.toStringAsFixed(0)} kcal',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w500,
                                      color: overMeal ? cs.error : cs.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? MensuraTokens.surfaceMutedDark
                                    : MensuraTokens.surfaceMutedLight,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: isDark
                                      ? MensuraTokens.borderDark
                                      : MensuraTokens.borderLight,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.add, size: 15, color: cs.primary),
                                  const SizedBox(width: 3),
                                  Text(
                                    'Add',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: cs.primary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      const MensuraDashedDivider(),
                      if (entries.isEmpty)
                        InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => _openAddForMeal(slot.type),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Tap to add foods to ${slot.title}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                                Icon(Icons.chevron_right, size: 18, color: cs.onSurfaceVariant),
                              ],
                            ),
                          ),
                        )
                      else ...[
                        const SizedBox(height: 6),
                        for (final e in entries)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 5),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        e.foodName,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 13.5,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${e.quantity} ${e.measureName} (${(e.quantity * e.measureWeight).toStringAsFixed(0)}g) · P ${e.protein.toStringAsFixed(1)}g',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: cs.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '${e.calories.toStringAsFixed(0)} kcal',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12.5,
                                  ),
                                ),
                                if (widget.onUpdateQuantity != null ||
                                    widget.onDeleteEntry != null)
                                  PopupMenuButton<String>(
                                    padding: EdgeInsets.zero,
                                    onSelected: (action) {
                                      if (action == 'edit') {
                                        _promptEditQty(context, e);
                                      }
                                      if (action == 'delete' &&
                                          widget.onDeleteEntry != null) {
                                        widget.onDeleteEntry!(e.id);
                                      }
                                    },
                                    itemBuilder: (_) => [
                                      if (widget.onUpdateQuantity != null)
                                        const PopupMenuItem(
                                          value: 'edit',
                                          child: Text('Edit quantity'),
                                        ),
                                      if (widget.onDeleteEntry != null)
                                        const PopupMenuItem(
                                          value: 'delete',
                                          child: Text('Delete'),
                                        ),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ],
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final todayIso = DateTime.now().toIso8601String().substring(0, 10);
    final isPastDay = widget.selectedDate != todayIso;

    if (!_addingMode) {
      return _buildMealsOverview(cs, isDark, isPastDay);
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Column(
            children: [
              Row(
                children: [
                  MensuraBackButton(
                    size: 42,
                    onPressed: () => setState(() => _addingMode = false),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Add to ${_mealTitle(_mealType)}',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: _mealType,
                      isDense: true,
                      borderRadius: BorderRadius.circular(12),
                      items: _mealSlots
                          .map(
                            (s) => DropdownMenuItem(
                              value: s.type,
                              child: Text(
                                s.title,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null && v != _mealType) {
                          setState(() => _mealType = v);
                          _runSearch(_searchCtrl.text);
                        }
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (isPastDay) ...[
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: cs.secondaryContainer.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.auto_awesome, size: 15, color: cs.primary),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Adding food for past date: ${widget.selectedDate}',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ),
                      if (widget.onBackToToday != null)
                        TextButton(
                          style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                          onPressed: widget.onBackToToday,
                          child: const Text('Today'),
                        ),
                    ],
                  ),
                ),
              ],
              Align(
                alignment: Alignment.centerLeft,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final seg in const [
                        (_FoodsSection.search, 'Foods', Icons.search),
                        (_FoodsSection.snap, 'Snap Photo', Icons.camera_alt_outlined),
                        (_FoodsSection.plan, 'Diet Plan', Icons.restaurant_menu),
                        (_FoodsSection.meals, 'Saved Meals', Icons.bookmarks_outlined),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            avatar: Icon(
                              seg.$3,
                              size: 17,
                              color: _section == seg.$1
                                  ? cs.onPrimary
                                  : cs.onSurfaceVariant,
                            ),
                            checkmarkColor: cs.onPrimary,
                            label: Text(seg.$2),
                            selected: _section == seg.$1,
                            onSelected: (_) {
                              setState(() => _section = seg.$1);
                              if (seg.$1 == _FoodsSection.plan && _dietPlan.isEmpty) {
                                _loadDietPlan();
                              }
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              if (_section == _FoodsSection.search) ...[
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _searchCtrl,
                        onChanged: _onQueryChanged,
                        decoration: InputDecoration(
                          hintText: 'Search Indian, True Elements & 3M+ global foods...',
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: _searchCtrl.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.clear),
                                  onPressed: () {
                                    _searchCtrl.clear();
                                    _runSearch('');
                                  },
                                )
                              : null,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton.filledTonal(
                      onPressed: _openBarcodeLookup,
                      icon: const Icon(Icons.qr_code_scanner),
                      tooltip: 'Barcode Lookup',
                    ),
                    const SizedBox(width: 6),
                    IconButton.filledTonal(
                      onPressed: _openCreateCustomFood,
                      icon: const Icon(Icons.add_box_outlined),
                      tooltip: 'Create custom food',
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _catChip('', 'All'),
                      _catChip('R', 'Recipes'),
                      _catChip('I', 'Ingredients'),
                      _catChip('PF', 'Packaged'),
                      _catChip('RF', 'Restaurant'),
                      FilterChip(
                        label: const Text('+ Global & Brand Foods'),
                        selected: _includeGlobal,
                        onSelected: (v) {
                          setState(() => _includeGlobal = v);
                          if (_searchCtrl.text.trim().length >= 2) {
                            _runSearch(_searchCtrl.text);
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ] else if (_section == _FoodsSection.meals) ...[
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonalIcon(
                    onPressed: _openCreateSavedMeal,
                    icon: const Icon(Icons.add),
                    label: const Text('Create Saved Meal Combo'),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (_loading || _analyzingSnap || _loadingPlan) const LinearProgressIndicator(minHeight: 2),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(_error!, style: TextStyle(color: cs.error)),
          ),
        Expanded(
          child: switch (_section) {
            _FoodsSection.snap => _buildSnapView(cs),
            _FoodsSection.plan => _buildDietPlanView(cs),
            _FoodsSection.meals => _buildSavedMealsView(),
            _FoodsSection.search => _buildFoodGridView(_results, cs),
          },
        ),
      ],
    );
  }

  Widget _buildSnapView(ColorScheme cs) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
      children: [
        Container(
          decoration: MensuraTokens.cardDecoration(context, radius: 21),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_snapBytes != null)
                Image.memory(
                  _snapBytes!,
                  height: 220,
                  width: double.infinity,
                  fit: BoxFit.cover,
                ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: isDark
                                ? MensuraTokens.surfaceMutedDark
                                : MensuraTokens.surfaceMutedLight,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isDark
                                  ? MensuraTokens.borderDark
                                  : MensuraTokens.borderLight,
                            ),
                          ),
                          child: Icon(
                            Icons.camera_enhance_rounded,
                            color: cs.primary,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Snap Food Photo',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.5,
                                ),
                              ),
                              Text(
                                'Take or upload a meal photo to detect matching foods & calculate calories, macros & micros.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Text(
                          'Date',
                          style: TextStyle(
                            fontSize: 11,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: isDark
                                ? MensuraTokens.surfaceMutedDark
                                : MensuraTokens.borderLight,
                            borderRadius: BorderRadius.circular(48),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.timer_outlined,
                                size: 13,
                                color: cs.onSurfaceVariant,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                widget.selectedDate,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: cs.onSurfaceVariant,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (_mlDetectedLabels.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Text(
                        'Items',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: cs.onSurface,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: _mlDetectedLabels
                            .map(
                              (lbl) => InkWell(
                                borderRadius: BorderRadius.circular(45),
                                onTap: () {
                                  _snapHintCtrl.text = lbl;
                                  _analyzeSnap();
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    gradient: isDark
                                        ? null
                                        : MensuraTokens.darkButtonGradient,
                                    color: isDark
                                        ? MensuraTokens.surfaceMutedDark
                                        : null,
                                    borderRadius: BorderRadius.circular(45),
                                    border: Border.all(
                                      color: isDark
                                          ? MensuraTokens.borderStrongDark
                                          : MensuraTokens.inkSub,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.auto_awesome,
                                        size: 13,
                                        color: MensuraTokens.pillText,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        lbl,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: MensuraTokens.pillText,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ],
                    const SizedBox(height: 14),
                    TextField(
                      controller: _snapHintCtrl,
                      decoration: const InputDecoration(
                        labelText:
                            'Optional dish hint (e.g. Masala Dosa, Chicken Biryani)',
                        prefixIcon: Icon(Icons.auto_awesome_outlined),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        if (!kIsWeb)
                          FilledButton.icon(
                            onPressed: _analyzingSnap
                                ? null
                                : () =>
                                    _pickAndAnalyzePhoto(ImageSource.camera),
                            icon: const Icon(Icons.photo_camera),
                            label: const Text('Take Photo'),
                          ),
                        FilledButton.tonalIcon(
                          onPressed: _analyzingSnap
                              ? null
                              : () =>
                                  _pickAndAnalyzePhoto(ImageSource.gallery),
                          icon: const Icon(Icons.photo_library_outlined),
                          label: Text(
                            kIsWeb ? 'Choose Food Photo' : 'Gallery',
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: _analyzingSnap ? null : _analyzeSnap,
                          icon: const Icon(Icons.manage_search),
                          label: const Text('Detect Item'),
                        ),
                        TextButton.icon(
                          onPressed: _configureGeminiKey,
                          icon: const Icon(Icons.key_outlined, size: 17),
                          label: const Text('AI Vision Key'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (_snapResult != null) ...[
          const SizedBox(height: 12),
          Container(
            decoration: MensuraTokens.cardDecoration(context, radius: 18),
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Detected: ${_snapResult!.detectedLabel}',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Chip(
                      label: Text(
                        switch (_snapResult!.mode) {
                          'ai_vision' =>
                            '${_snapResult!.modelUsed ?? "Gemini 4 Hydrogen"} · ${(100 * _snapResult!.confidence).round()}%',
                          'ml_kit_vision' =>
                            'ML Kit ${(100 * _snapResult!.confidence).round()}%',
                          'needs_hint' => 'Add Dish Hint',
                          _ =>
                            'Smart Match ${(100 * _snapResult!.confidence).round()}%',
                        },
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                  ],
                ),
                Text(
                  _snapResult!.notes,
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (_selectedSnapIds.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: FilledButton.icon(
                onPressed: () async {
                  final picked = _snapResult!.items
                      .where((it) => _selectedSnapIds.contains(it.foodId))
                      .toList();
                  for (final f in picked) {
                    await widget.api.logFood(
                      diaryDate: widget.selectedDate,
                      mealType: _mealType,
                      foodId: f.foodId,
                      isCustomFood: f.isCustomFood,
                      measureId: f.defaultMeasure.measureId,
                      measureName: f.defaultMeasure.measureName,
                      measureWeight: f.defaultMeasure.measureWeight,
                      quantity: 1,
                    );
                  }
                  if (mounted) {
                    setState(() => _addingMode = false);
                    widget.onFoodLogged();
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Logged ${picked.length} plate items'),
                      ),
                    );
                  }
                },
                icon: const Icon(Icons.playlist_add_check),
                label: Text(
                  'Log ${_selectedSnapIds.length} Checked Plate Item(s)',
                ),
              ),
            ),
          ..._snapResult!.items.map(
            (f) => Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Checkbox(
                  value: _selectedSnapIds.contains(f.foodId),
                  onChanged: (v) {
                    setState(() {
                      if (v == true) {
                        _selectedSnapIds.add(f.foodId);
                      } else {
                        _selectedSnapIds.remove(f.foodId);
                      }
                    });
                  },
                ),
                Expanded(child: _buildFoodTile(f, cs)),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildDietPlanView(ColorScheme cs) {
    if (_loadingPlan && _dietPlan.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_dietPlan.isEmpty) {
      return Center(
        child: FilledButton.icon(
          onPressed: _loadDietPlan,
          icon: const Icon(Icons.auto_awesome),
          label: const Text('Generate 5-Meal Diet Plan'),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: _dietPlan.map((meal) {
        return Card(
          margin: const EdgeInsets.only(bottom: 12),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(meal.displayName, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                    Chip(label: Text('Target ~${meal.targetCalories} kcal')),
                  ],
                ),
                const SizedBox(height: 8),
                ...meal.suggestions.map((f) => _buildFoodTile(f, cs, overrideMealType: meal.mealType)),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildSavedMealsView() {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      itemCount: _savedMeals.length,
      itemBuilder: (_, idx) {
        final m = _savedMeals[idx];
        return Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            title: Text(m.name, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text('${m.items.length} items · ${m.totalCalories.toStringAsFixed(0)} kcal · P ${m.totalProtein.toStringAsFixed(0)}g'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                FilledButton(
                  onPressed: () async {
                    await widget.api.logSavedMeal(
                      mealId: m.id,
                      diaryDate: widget.selectedDate,
                      mealType: _mealType,
                    );
                    if (mounted) {
                      setState(() => _addingMode = false);
                    }
                    widget.onFoodLogged();
                  },
                  child: const Text('Log All'),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    await widget.api.deleteSavedMeal(m.id);
                    await _loadSavedMeals();
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildFoodGridView(List<FoodItem> list, ColorScheme cs) {
    if (list.isEmpty && !_loading) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.search_off_rounded, size: 42, color: cs.onSurfaceVariant),
              const SizedBox(height: 8),
              const Text(
                'Couldn’t find that item yet. Let us know what you need and our team will add it!',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              FilledButton.tonalIcon(
                onPressed: () => _openRequestFoodDialog(
                  initialFoodName: _searchCtrl.text.trim(),
                ),
                icon: const Icon(Icons.add_circle_outline, size: 18),
                label: const Text('Request Food via Email'),
              ),
            ],
          ),
        ),
      );
    }
    final showRecentHeader = _searchCtrl.text.trim().isEmpty;
    return RefreshIndicator(
      onRefresh: () => _runSearch(_searchCtrl.text),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 800;
          if (!isWide) {
            return ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              itemCount: (showRecentHeader ? 1 : 0) + list.length + (_hasMore ? 1 : 0),
              itemBuilder: (_, idx) {
                if (showRecentHeader && idx == 0) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      'Recent & Suggested Foods',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  );
                }
                final itemIdx = idx - (showRecentHeader ? 1 : 0);
                if (itemIdx >= list.length) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Center(
                      child: OutlinedButton(
                        onPressed: _loadingMore ? null : () => _runSearch(_searchCtrl.text, append: true),
                        child: Text(_loadingMore ? 'Loading more...' : 'Load More Foods'),
                      ),
                    ),
                  );
                }
                return _buildFoodTile(list[itemIdx], cs);
              },
            );
          }
          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              if (showRecentHeader)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Recent & Suggested Foods',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: list
                    .map(
                      (f) => SizedBox(
                        width: (constraints.maxWidth - 42) / 2,
                        child: _buildFoodTile(f, cs),
                      ),
                    )
                    .toList(),
              ),
              if (_hasMore)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Center(
                    child: OutlinedButton(
                      onPressed: _loadingMore ? null : () => _runSearch(_searchCtrl.text, append: true),
                      child: Text(_loadingMore ? 'Loading more...' : 'Load More Foods'),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildFoodTile(FoodItem f, ColorScheme cs, {String? overrideMealType}) {
    final defCal = (f.caloriesPer100g * f.defaultMeasure.measureWeight) / 100.0;
    return MensuraCard(
      margin: const EdgeInsets.only(bottom: 10),
      radius: 18,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () {
          if (overrideMealType != null) _mealType = overrideMealType;
          _openCalculator(f);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FoodAvatarThumb(foodGroup: f.foodGroup, imageUrl: f.imageUrl),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      f.foodName,
                      softWrap: true,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '1 ${f.defaultMeasure.measureName} (${f.defaultMeasure.measureWeight.toStringAsFixed(0)}g) · ${f.caloriesPer100g.toStringAsFixed(0)} kcal/100g · P ${f.proteinPer100g.toStringAsFixed(1)}g',
                      softWrap: true,
                      style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${defCal.toStringAsFixed(0)} kcal',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: cs.primary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Calc & Micros →',
                    style: TextStyle(
                      fontSize: 11,
                      color: cs.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _catChip(String code, String label) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        label: Text(label),
        selected: _category == code,
        onSelected: (_) {
          setState(() => _category = code);
          _runSearch(_searchCtrl.text);
        },
      ),
    );
  }
}

class _RequestMissingFoodDialog extends StatefulWidget {
  final ApiClient api;
  final String barcode;
  final String? existingName;
  final Map<String, dynamic>? barcodeContext;
  final String? initialFoodName;

  const _RequestMissingFoodDialog({
    required this.api,
    this.barcode = '',
    this.existingName,
    this.barcodeContext,
    this.initialFoodName,
  });

  @override
  State<_RequestMissingFoodDialog> createState() => _RequestMissingFoodDialogState();
}

class _RequestMissingFoodDialogState extends State<_RequestMissingFoodDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _brandCtrl;
  late final TextEditingController _packCtrl;
  late final TextEditingController _barcodeCtrl;
  final _notesCtrl = TextEditingController();

  bool _sending = false;
  String? _errorMsg;
  late String _preName;

  @override
  void initState() {
    super.initState();
    _preName = widget.existingName?.trim().isNotEmpty == true
        ? widget.existingName!.trim()
        : (widget.barcodeContext?['product_name']?.toString().trim().isNotEmpty == true
            ? widget.barcodeContext!['product_name'].toString().trim()
            : (widget.initialFoodName?.trim() ?? ''));
    final preBrand = widget.barcodeContext?['brands']?.toString().trim() ?? '';
    final prePack = widget.barcodeContext?['serving_size']?.toString().trim() ?? '';

    _nameCtrl = TextEditingController(text: _preName);
    _brandCtrl = TextEditingController(text: preBrand);
    _packCtrl = TextEditingController(text: prePack);
    _barcodeCtrl = TextEditingController(text: widget.barcode.trim());
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _brandCtrl.dispose();
    _packCtrl.dispose();
    _barcodeCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    final barcode = _barcodeCtrl.text.trim();
    if (name.isEmpty && barcode.isEmpty) {
      setState(() => _errorMsg = 'Please enter the food name or barcode so we know what to add.');
      return;
    }

    setState(() {
      _sending = true;
      _errorMsg = null;
    });
    try {
      await widget.api.submitFoodRequest(
        foodName: name.isNotEmpty ? name : 'Packaged Item ($barcode)',
        brand: _brandCtrl.text.trim(),
        barcode: barcode,
        packSize: _packCtrl.text.trim(),
        notes: _notesCtrl.text.trim(),
      );
      if (mounted) {
        Navigator.pop(context, name.isNotEmpty ? name : barcode);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _errorMsg = 'Could not send request right now. Please check connection and try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final intro = widget.barcode.trim().isNotEmpty
        ? (_preName.isNotEmpty
            ? 'We don’t have full nutrition details for "$_preName" yet! Send this quick request and our team will add it soon.'
            : 'We don’t have this packaged item (${widget.barcode}) in our catalog yet! Submit the product name below to email our team — we’ll add it soon.')
        : 'Can’t find a food in our catalog? Tell us what you’re looking for and we’ll email our team to add it!';

    return AlertDialog(
      title: const Text('Request Missing Food'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(intro, style: const TextStyle(fontSize: 12.5, height: 1.35)),
              const SizedBox(height: 12),
              TextField(
                controller: _nameCtrl,
                enabled: !_sending,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Food / Product Name *',
                  hintText: 'e.g. Haldiram Boondi or Lay’s Magic Masala',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _brandCtrl,
                      enabled: !_sending,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Brand (optional)',
                        hintText: 'e.g. Haldiram’s',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _packCtrl,
                      enabled: !_sending,
                      decoration: const InputDecoration(
                        labelText: 'Pack / Weight (optional)',
                        hintText: 'e.g. 50g pack',
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _barcodeCtrl,
                enabled: !_sending,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Barcode Digits (optional)',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _notesCtrl,
                enabled: !_sending,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Notes / Flavour Details (optional)',
                  hintText: 'Anything extra to help us find the exact item',
                  isDense: true,
                ),
              ),
              if (_sending) ...[
                const SizedBox(height: 10),
                const LinearProgressIndicator(minHeight: 2),
              ],
              if (_errorMsg != null) ...[
                const SizedBox(height: 8),
                Text(
                  _errorMsg!,
                  style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _sending ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          onPressed: _sending ? null : _submit,
          icon: const Icon(Icons.arrow_forward, size: 18),
          label: const Text('Send Request'),
        ),
      ],
    );
  }
}

class _BarcodeEntryDialog extends StatefulWidget {
  final ImagePicker picker;

  const _BarcodeEntryDialog({required this.picker});

  @override
  State<_BarcodeEntryDialog> createState() => _BarcodeEntryDialogState();
}

class _BarcodeEntryDialogState extends State<_BarcodeEntryDialog> {
  final _codeCtrl = TextEditingController();
  bool _scanning = false;
  String? _scanStatus;
  bool _scanError = false;

  @override
  void dispose() {
    _codeCtrl.dispose();
    super.dispose();
  }

  Future<void> _scanSource(ImageSource source) async {
    setState(() {
      _scanning = true;
      _scanStatus = 'Opening ${source == ImageSource.camera ? "camera" : "gallery"}...';
      _scanError = false;
    });
    try {
      final picked = await widget.picker.pickImage(
        source: source,
        maxWidth: 1400,
        imageQuality: 92,
        requestFullMetadata: false,
      );
      if (picked == null) {
        if (!mounted) return;
        setState(() {
          _scanning = false;
          _scanStatus = null;
        });
        return;
      }
      if (!mounted) return;
      setState(() => _scanStatus = 'Reading barcode...');
      final bytes = await picked.readAsBytes();
      final decoded = await BarcodeImageReader.decodeFromBytes(bytes);
      if (decoded != null && decoded.isNotEmpty) {
        _codeCtrl.text = decoded;
        if (mounted) Navigator.pop(context, decoded);
        return;
      }
      if (!mounted) return;
      setState(() {
        _scanning = false;
        _scanError = true;
        _scanStatus =
            'Couldn’t catch the bars clearly — hold steady over the barcode in good light, or type the digits below.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _scanning = false;
        _scanError = true;
        _scanStatus = 'Scan failed: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Packaged Food Barcode'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Scan the EAN/UPC barcode directly with your camera or a photo, or type the digits below.',
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (!kIsWeb)
                  FilledButton.icon(
                    onPressed: _scanning ? null : () => _scanSource(ImageSource.camera),
                    icon: const Icon(Icons.qr_code_scanner, size: 18),
                    label: const Text('Scan Barcode'),
                  ),
                FilledButton.tonalIcon(
                  onPressed: _scanning ? null : () => _scanSource(ImageSource.gallery),
                  icon: const Icon(Icons.photo_library_outlined, size: 18),
                  label: const Text('From Photo'),
                ),
              ],
            ),
            if (_scanning) ...[
              const SizedBox(height: 10),
              const LinearProgressIndicator(minHeight: 2),
            ],
            if (_scanStatus != null) ...[
              const SizedBox(height: 8),
              Text(
                _scanStatus!,
                style: TextStyle(
                  fontSize: 12,
                  color: _scanError ? Theme.of(context).colorScheme.error : Theme.of(context).colorScheme.primary,
                ),
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _codeCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Or enter EAN / UPC barcode digits',
                hintText: 'e.g. 8901058851755 or 3017620422003',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _scanning ? null : () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: _scanning ? null : () => Navigator.pop(context, _codeCtrl.text.trim()),
          child: const Text('Lookup'),
        ),
      ],
    );
  }
}
