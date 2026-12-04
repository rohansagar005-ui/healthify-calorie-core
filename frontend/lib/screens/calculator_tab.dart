import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import '../models/models.dart';
import '../services/api_client.dart';
import '../services/barcode_image_reader.dart';
import '../services/ml_food_labeler.dart';
import '../widgets/calorie_widgets.dart';

enum _FoodsSection { search, snap, plan, meals }

class CalculatorTab extends StatefulWidget {
  final ApiClient api;
  final String initialMealType;
  final String selectedDate;
  final VoidCallback onFoodLogged;

  const CalculatorTab({
    super.key,
    required this.api,
    required this.initialMealType,
    required this.selectedDate,
    required this.onFoodLogged,
  });

  @override
  State<CalculatorTab> createState() => _CalculatorTabState();
}

class _CalculatorTabState extends State<CalculatorTab> {
  final _searchCtrl = TextEditingController();
  final _snapHintCtrl = TextEditingController();
  final ImagePicker _picker = ImagePicker();
  Timer? _debounce;

  List<FoodItem> _results = [];
  List<SavedMeal> _savedMeals = [];
  List<DietPlanMeal> _dietPlan = [];
  bool _loading = false;
  bool _loadingMore = false;
  bool _loadingPlan = false;
  bool _hasMore = true;
  int _offset = 0;
  _FoodsSection _section = _FoodsSection.search;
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
    _runSearch('');
    _loadSavedMeals();
  }

  @override
  void didUpdateWidget(covariant CalculatorTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialMealType != widget.initialMealType) {
      _mealType = widget.initialMealType;
      _runSearch(_searchCtrl.text);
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
    final codeCtrl = TextEditingController();
    bool scanning = false;
    String? scanStatus;
    bool scanError = false;

    final code = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          Future<void> scanSource(ImageSource source) async {
            setD(() {
              scanning = true;
              scanStatus = 'Opening ${source == ImageSource.camera ? "camera" : "gallery"}...';
              scanError = false;
            });
            try {
              final picked = await _picker.pickImage(
                source: source,
                maxWidth: 1400,
                imageQuality: 92,
                requestFullMetadata: false,
              );
              if (picked == null) {
                setD(() {
                  scanning = false;
                  scanStatus = null;
                });
                return;
              }
              setD(() => scanStatus = 'Reading barcode...');
              final bytes = await picked.readAsBytes();
              var decoded = await BarcodeImageReader.decodeFromBytes(bytes);
              if (decoded == null || decoded.isEmpty) {
                setD(() => scanStatus = 'Trying Gemini barcode reader...');
                decoded = await widget.api.readBarcodeDigitsWithGemini(base64Encode(bytes));
              }
              if (decoded != null && decoded.isNotEmpty) {
                codeCtrl.text = decoded;
                if (ctx.mounted) {
                  Navigator.pop(ctx, decoded);
                }
                return;
              }
              setD(() {
                scanning = false;
                scanError = true;
                scanStatus = 'Could not read bars clearly. Hold camera closer/steady on the barcode or type digits below.';
              });
            } catch (e) {
              setD(() {
                scanning = false;
                scanError = true;
                scanStatus = 'Scan failed: $e';
              });
            }
          }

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
                          onPressed: scanning ? null : () => scanSource(ImageSource.camera),
                          icon: const Icon(Icons.qr_code_scanner, size: 18),
                          label: const Text('Scan Barcode'),
                        ),
                      FilledButton.tonalIcon(
                        onPressed: scanning ? null : () => scanSource(ImageSource.gallery),
                        icon: const Icon(Icons.photo_library_outlined, size: 18),
                        label: const Text('From Photo'),
                      ),
                    ],
                  ),
                  if (scanning) ...[
                    const SizedBox(height: 10),
                    const LinearProgressIndicator(minHeight: 2),
                  ],
                  if (scanStatus != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      scanStatus!,
                      style: TextStyle(
                        fontSize: 12,
                        color: scanError ? Theme.of(ctx).colorScheme.error : Theme.of(ctx).colorScheme.primary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: codeCtrl,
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
              TextButton(onPressed: scanning ? null : () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton(
                onPressed: scanning ? null : () => Navigator.pop(ctx, codeCtrl.text.trim()),
                child: const Text('Lookup'),
              ),
            ],
          );
        },
      ),
    );
    codeCtrl.dispose();
    if (code == null || code.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final outcome = await widget.api.lookupBarcodeDetailed(code);
      if (!outcome.needsNutritionEnrichment && outcome.food != null) {
        if (mounted) await _openCalculator(outcome.food!);
        return;
      }

      // Product found by name, but Open Food Facts had empty macros -> auto-enrich & save to DB!
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Found ${outcome.food?.foodName ?? code}. Fetching nutrition profile & saving to database...',
            ),
            duration: const Duration(seconds: 3),
          ),
        );
      }
      final enriched = await widget.api.autoEnrichBarcodeWithGemini(
        barcode: code,
        context: outcome.barcodeContext,
      );
      if (enriched != null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Saved ${enriched.foodName} to global database!')),
          );
          await _openCalculator(enriched);
        }
        return;
      }

      // Ask user for a quick nutrition label snap so Gemini reads & permanently saves it
      if (mounted) {
        await _promptAutoAddPackagedProduct(
          barcode: code,
          existingName: outcome.food?.foodName,
          barcodeContext: outcome.barcodeContext,
        );
      }
    } catch (e) {
      if (mounted) {
        final msg = e.toString();
        if (msg.toLowerCase().contains('not found') || msg.contains('404')) {
          await _promptAutoAddPackagedProduct(barcode: code);
        } else {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
        }
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _promptAutoAddPackagedProduct({
    required String barcode,
    String? existingName,
    Map<String, dynamic>? barcodeContext,
  }) async {
    bool processing = false;
    String? statusMsg;

    final savedFood = await showDialog<FoodItem>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          Future<void> scanLabel(ImageSource source) async {
            setD(() {
              processing = true;
              statusMsg = 'Capturing nutrition label...';
            });
            try {
              final picked = await _picker.pickImage(
                source: source,
                maxWidth: 1400,
                imageQuality: 90,
                requestFullMetadata: false,
              );
              if (picked == null) {
                setD(() {
                  processing = false;
                  statusMsg = null;
                });
                return;
              }
              setD(() => statusMsg = 'Reading product & nutrition facts via Gemini 4 Hydrogen...');
              final bytes = await picked.readAsBytes();
              final mergedCtx = <String, dynamic>{
                ...?barcodeContext,
                if (existingName != null && existingName.isNotEmpty) 'product_name': existingName,
              };
              final registered = await widget.api.autoEnrichBarcodeWithGemini(
                barcode: barcode,
                context: mergedCtx,
                labelImageBytes: bytes,
              );
              if (registered != null) {
                if (ctx.mounted) Navigator.pop(ctx, registered);
                return;
              }
              setD(() {
                processing = false;
                statusMsg = 'Could not read nutrition table. Make sure your Gemini AI Vision Key is verified and the Nutrition Facts label is clear.';
              });
            } catch (e) {
              setD(() {
                processing = false;
                statusMsg = 'Failed: $e';
              });
            }
          }

          return AlertDialog(
            title: Text(existingName ?? 'New Product ($barcode)'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  existingName != null
                      ? 'This item is missing nutrition numbers in the public database. Snap a quick photo of its Nutrition Facts label—NutriPulse will read all macros automatically and save it permanently.'
                      : 'Barcode $barcode is not in our database yet! Snap the pack / Nutrition Facts label and NutriPulse will automatically add the full product & nutrition profile for everyone.',
                  style: const TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (!kIsWeb)
                      FilledButton.icon(
                        onPressed: processing ? null : () => scanLabel(ImageSource.camera),
                        icon: const Icon(Icons.photo_camera, size: 18),
                        label: const Text('Snap Nutrition Label'),
                      ),
                    FilledButton.tonalIcon(
                      onPressed: processing ? null : () => scanLabel(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library_outlined, size: 18),
                      label: const Text('From Photo'),
                    ),
                  ],
                ),
                if (processing) ...[
                  const SizedBox(height: 10),
                  const LinearProgressIndicator(minHeight: 2),
                ],
                if (statusMsg != null) ...[
                  const SizedBox(height: 8),
                  Text(statusMsg!, style: const TextStyle(fontSize: 12)),
                ],
              ],
            ),
            actions: [
              TextButton(onPressed: processing ? null : () => Navigator.pop(ctx), child: const Text('Cancel')),
            ],
          );
        },
      ),
    );

    if (savedFood != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Added ${savedFood.foodName} to database!')),
      );
      await _openCalculator(savedFood);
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
      widget.onFoodLogged();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Logged ${food.foodName}')),
      );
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

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Column(
            children: [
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
                            avatar: Icon(seg.$3, size: 17),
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
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: cs.primary.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(Icons.camera_enhance_rounded, color: cs.primary),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Snap Food Photo', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                          Text(
                            'Take or upload a meal photo to detect matching foods & calculate calories, macros & micros.',
                            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (_snapBytes != null) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Image.memory(_snapBytes!, height: 180, width: double.infinity, fit: BoxFit.cover),
                  ),
                  const SizedBox(height: 10),
                  if (_mlDetectedLabels.isNotEmpty) ...[
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: _mlDetectedLabels
                          .map(
                            (lbl) => ActionChip(
                              avatar: const Icon(Icons.auto_awesome, size: 15),
                              label: Text(lbl),
                              onPressed: () {
                                _snapHintCtrl.text = lbl;
                                _analyzeSnap();
                              },
                            ),
                          )
                          .toList(),
                    ),
                    const SizedBox(height: 10),
                  ],
                ],
                TextField(
                  controller: _snapHintCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Optional dish hint (e.g. Masala Dosa, Chicken Biryani)',
                    prefixIcon: Icon(Icons.auto_awesome_outlined),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    if (!kIsWeb)
                      FilledButton.icon(
                        onPressed: _analyzingSnap ? null : () => _pickAndAnalyzePhoto(ImageSource.camera),
                        icon: const Icon(Icons.photo_camera),
                        label: const Text('Take Photo'),
                      ),
                    FilledButton.tonalIcon(
                      onPressed: _analyzingSnap ? null : () => _pickAndAnalyzePhoto(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library_outlined),
                      label: Text(kIsWeb ? 'Choose Food Photo' : 'Gallery'),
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
        ),
        if (_snapResult != null) ...[
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Detected: ${_snapResult!.detectedLabel}',
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                        ),
                      ),
                      Chip(
                        label: Text(
                          switch (_snapResult!.mode) {
                            'ai_vision' => '${_snapResult!.modelUsed ?? "Gemini 4 Hydrogen"} · ${(100 * _snapResult!.confidence).round()}%',
                            'ml_kit_vision' => 'ML Kit ${(100 * _snapResult!.confidence).round()}%',
                            'needs_hint' => 'Add Dish Hint',
                            _ => 'Smart Match ${(100 * _snapResult!.confidence).round()}%',
                          },
                          style: const TextStyle(fontSize: 11),
                        ),
                      ),
                    ],
                  ),
                  Text(_snapResult!.notes, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          if (_selectedSnapIds.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: FilledButton.icon(
                onPressed: () async {
                  final picked = _snapResult!.items.where((it) => _selectedSnapIds.contains(it.foodId)).toList();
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
                    widget.onFoodLogged();
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Logged ${picked.length} plate items')),
                    );
                  }
                },
                icon: const Icon(Icons.playlist_add_check),
                label: Text('Log ${_selectedSnapIds.length} Checked Plate Item(s)'),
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
              const Text('No matching foods found. Try simpler words or create a custom food.', textAlign: TextAlign.center),
            ],
          ),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 800;
        if (!isWide) {
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            itemCount: list.length + (_hasMore ? 1 : 0),
            itemBuilder: (_, idx) {
              if (idx >= list.length) {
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
              return _buildFoodTile(list[idx], cs);
            },
          );
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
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
    );
  }

  Widget _buildFoodTile(FoodItem f, ColorScheme cs, {String? overrideMealType}) {
    final defCal = (f.caloriesPer100g * f.defaultMeasure.measureWeight) / 100.0;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () {
          if (overrideMealType != null) _mealType = overrideMealType;
          _openCalculator(f);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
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
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15, height: 1.25),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '1 ${f.defaultMeasure.measureName} (${f.defaultMeasure.measureWeight.toStringAsFixed(0)}g) · ${f.caloriesPer100g.toStringAsFixed(0)} kcal/100g · P ${f.proteinPer100g.toStringAsFixed(1)}g',
                      softWrap: true,
                      style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('${defCal.toStringAsFixed(0)} kcal', style: TextStyle(fontWeight: FontWeight.w800, color: cs.primary)),
                  const SizedBox(height: 2),
                  Text('Calc & Micros →', style: TextStyle(fontSize: 11, color: cs.primary, fontWeight: FontWeight.w600)),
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
