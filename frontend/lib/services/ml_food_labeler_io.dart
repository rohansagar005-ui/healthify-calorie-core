import 'dart:io';
import 'package:google_mlkit_image_labeling/google_mlkit_image_labeling.dart';

const _genericStopLabels = {
  'food',
  'dish',
  'cuisine',
  'ingredient',
  'recipe',
  'meal',
  'natural foods',
  'whole food',
  'fast food',
  'comfort food',
  'junk food',
  'superfood',
  'finger food',
  'tableware',
  'plate',
  'bowl',
  'serving',
  'produce',
  'plant',
  'still life',
  'photography',
  'yellow',
  'red',
  'green',
  'orange',
  'brown',
  'white',
  'flesh',
  'nail',
  'finger',
  'hand',
  'thumb',
  'wrist',
  'skin',
  'arm',
  'palm',
  'person',
  'human',
  'table',
  'countertop',
  'wood',
  'desk',
  'cutlery',
  'spoon',
  'fork',
  'kitchenware',
  'glassware',
};

Future<List<String>> detectFoodLabelsFromPath(String? filePath) async {
  if (filePath == null || filePath.isEmpty) return const [];
  if (!Platform.isAndroid && !Platform.isIOS) return const [];

  ImageLabeler? labeler;
  try {
    labeler = ImageLabeler(options: ImageLabelerOptions(confidenceThreshold: 0.45));
    final input = InputImage.fromFilePath(filePath);
    final labels = await labeler.processImage(input);
    final specific = <String>[];
    for (final l in labels) {
      final text = l.label.trim();
      if (text.isEmpty) continue;
      if (!_genericStopLabels.contains(text.toLowerCase())) {
        specific.add(text);
      }
    }
    return specific.take(5).toList();
  } catch (_) {
    return const [];
  } finally {
    if (labeler != null) {
      try {
        await labeler.close();
      } catch (_) {}
    }
  }
}
