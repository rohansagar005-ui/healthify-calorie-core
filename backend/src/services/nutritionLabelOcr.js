const os = require('os');
const { createWorker, PSM } = require('tesseract.js');
const engData = require('@tesseract.js-data/eng');

// Serialize OCR runs so at most one Tesseract WASM worker allocates memory at a time
// (critical for Render Free tier 512 MB RAM stability).
let ocrQueue = Promise.resolve();

function cleanOcrText(raw) {
  return String(raw || '')
    .replace(/\r/g, '\n')
    // Fix spaced decimals like "12. 5" -> "12.5" or "12,5" -> "12.5"
    .replace(/(\d)[.,]\s+(\d)/g, '$1.$2')
    .replace(/(\d),(\d)/g, '$1.$2')
    // Normalize common unit OCR confusions
    .replace(/kca[l1I!]/gi, 'kcal')
    .replace(/\bN[il1]l\b/gi, '0')
    .replace(/\bTrace\b/gi, '0');
}

function stripPercentages(line) {
  return line.replace(/\d+(?:\.\d+)?\s*%/g, ' ');
}

function extractNumbers(segment) {
  const cleaned = stripPercentages(segment);
  const matches = cleaned.match(/(?:<\s*)?\d+(?:\.\d+)?/g) || [];
  return matches
    .map((m) => Number.parseFloat(m.replace(/^<\s*/, '')))
    .filter((n) => Number.isFinite(n) && n >= 0);
}

function detectServingGrams(text) {
  const patterns = [
    /(?:serving\s*size|serve\s*size|per\s*serv(?:e|ing)|1\s*(?:pack|bar|pouch|biscuit|piece|scoop|cup|bottle|can))\D{0,25}?(\d+(?:\.\d+)?)\s*(?:g|gm|gms|ml)\b/i,
    /\(\s*(\d+(?:\.\d+)?)\s*(?:g|gm|gms|ml)\s*\)/i,
  ];
  for (const re of patterns) {
    const m = text.match(re);
    if (m) {
      const val = Number.parseFloat(m[1]);
      if (Number.isFinite(val) && val > 0 && val <= 1000) {
        return val;
      }
    }
  }
  return null;
}

function detectServingUnit(text) {
  const m = text.match(
    /serving\s*size\s*[:\-]?\s*(?:\d+\s*)?(pack|bar|pouch|biscuit|piece|scoop|slice|bottle|can|sachet|cookie|wrap|serve)/i
  );
  if (m && m[1]) return m[1].toLowerCase();
  return 'serve';
}

function detectBasisAndColumnOrder(lines) {
  let per100Index = -1;
  let perServeIndex = -1;

  for (const line of lines.slice(0, 12)) {
    const m100 = line.match(/\b(?:per\s*)?100\s*(?:g|gm|gms|ml)\b/i);
    const mServ = line.match(/\b(?:per\s*serv(?:e|ing)|per\s*pack|per\s*portion)\b/i);
    if (m100 && mServ) {
      per100Index = m100.index;
      perServeIndex = mServ.index;
      break;
    }
    if (m100 && per100Index === -1) per100Index = 0;
    if (mServ && perServeIndex === -1) perServeIndex = 0;
  }

  const hasBothColumns = per100Index >= 0 && perServeIndex >= 0;
  if (hasBothColumns) {
    return {
      basis: 'per_100g',
      per100First: per100Index <= perServeIndex,
      hasBothColumns: true,
    };
  }
  if (per100Index >= 0) {
    return { basis: 'per_100g', per100First: true, hasBothColumns: false };
  }
  if (perServeIndex >= 0 || lines.some((l) => /\bserving\s*size\b|\bamount\s*per\s*serv/i.test(l))) {
    return { basis: 'per_serving', per100First: false, hasBothColumns: false };
  }
  return { basis: 'per_100g', per100First: true, hasBothColumns: false };
}

function pickColumnValue(nums, layout, { serveGrams = null, maxExpected = 100 } = {}) {
  if (!nums.length) return null;
  const reasonable = nums.filter((n) => n <= maxExpected);
  const candidates = reasonable.length ? reasonable : nums;

  if (candidates.length >= 2 && layout.hasBothColumns) {
    if (serveGrams && serveGrams > 0 && serveGrams < 90 && candidates[0] !== candidates[1]) {
      return Math.max(candidates[0], candidates[1]);
    }
    if (serveGrams && serveGrams > 110 && candidates[0] !== candidates[1]) {
      return Math.min(candidates[0], candidates[1]);
    }
    return layout.per100First ? candidates[0] : candidates[1];
  }
  return candidates[0];
}

function extractCaloriesFromLine(line, layout, serveGrams) {
  // Prefer numbers directly preceding "kcal"
  const kcalMatches = [...stripPercentages(line).matchAll(/(\d+(?:\.\d+)?)\s*kcal\b/gi)].map((m) =>
    Number.parseFloat(m[1])
  );
  if (kcalMatches.length) {
    return pickColumnValue(kcalMatches, layout, { isCalories: true, serveGrams, maxExpected: 950 });
  }

  const nums = extractNumbers(line);
  if (!nums.length) return null;

  // Handle "1757 kJ / 420 kcal" style without explicit unit surviving OCR
  if (nums.length === 2 && nums[0] > 900 && nums[1] <= 900 && Math.abs(nums[0] / 4.184 - nums[1]) < 45) {
    return nums[1];
  }
  if (nums.length === 1 && nums[0] > 950 && /\bkj\b/i.test(line)) {
    return Math.round((nums[0] / 4.184) * 10) / 10;
  }

  return pickColumnValue(nums, layout, { isCalories: true, serveGrams, maxExpected: 950 });
}

function parseNutritionLabelText(rawText) {
  const cleaned = cleanOcrText(rawText);
  const lines = cleaned
    .split('\n')
    .map((l) => l.trim())
    .filter(Boolean);

  const serveGrams = detectServingGrams(cleaned);
  const servingUnit = detectServingUnit(cleaned);
  const layout = detectBasisAndColumnOrder(lines);

  const result = {
    basis: layout.basis,
    serve_grams: serveGrams,
    serving_name: servingUnit,
    calories: null,
    protein: null,
    carbs: null,
    fats: null,
    fibre: null,
    sugar: null,
    saturated_fats: null,
    sodium: null,
  };

  for (let i = 0; i < lines.length; i += 1) {
    const line = lines[i];
    // Combine with next line only when this row has no numbers (wrapped OCR tables)
    const numsOnLine = extractNumbers(line);
    const effectiveLine =
      numsOnLine.length === 0 && i + 1 < lines.length && extractNumbers(lines[i + 1]).length > 0
        ? `${line} ${lines[i + 1]}`
        : line;

    if (result.calories == null && /\b(calories?|energy(?:\s+value)?)\b/i.test(line)) {
      const val = extractCaloriesFromLine(effectiveLine, layout, serveGrams);
      if (val != null && val <= 950) result.calories = val;
      continue;
    }

    if (result.protein == null && /\b(proteins?|prot[ei][il]?n|protem)\b/i.test(line)) {
      const nums = extractNumbers(effectiveLine);
      const val = pickColumnValue(nums, layout, { serveGrams, maxExpected: 100 });
      if (val != null) result.protein = val;
      continue;
    }

    if (result.carbs == null && /\b(total\s*carbohydrates?|carbohydrates?|carbohvdrates?|total\s*carbs?|carbs)\b/i.test(line)) {
      const nums = extractNumbers(effectiveLine);
      const val = pickColumnValue(nums, layout, { serveGrams, maxExpected: 100 });
      if (val != null) result.carbs = val;
      continue;
    }

    if (
      result.saturated_fats == null &&
      /\b(saturated\s*fat(?:ty\s*acids?)?|saturates)\b/i.test(line)
    ) {
      const nums = extractNumbers(effectiveLine);
      const val = pickColumnValue(nums, layout, { serveGrams, maxExpected: 100 });
      if (val != null) result.saturated_fats = val;
      continue;
    }

    if (
      result.fats == null &&
      /\b(total\s*fats?|fats?)\b/i.test(line) &&
      !/\b(saturated|trans|mono|poly|unsaturated|of\s*which)\b/i.test(line)
    ) {
      const nums = extractNumbers(effectiveLine);
      const val = pickColumnValue(nums, layout, { serveGrams, maxExpected: 100 });
      if (val != null) result.fats = val;
      continue;
    }

    if (
      result.fibre == null &&
      /\b(total\s*dietary\s*fib(?:re|er)|dietary\s*fib(?:re|er)|fib(?:re|er)|roughage)\b/i.test(line)
    ) {
      const nums = extractNumbers(effectiveLine);
      const val = pickColumnValue(nums, layout, { serveGrams, maxExpected: 100 });
      if (val != null) result.fibre = val;
      continue;
    }

    if (
      result.sugar == null &&
      /\b(total\s*sugars?|sugars?)\b/i.test(line) &&
      !/\badded\b/i.test(line)
    ) {
      const nums = extractNumbers(effectiveLine);
      const val = pickColumnValue(nums, layout, { serveGrams, maxExpected: 100 });
      if (val != null) result.sugar = val;
      continue;
    }

    if (result.sodium == null && /\bsodium\b/i.test(line)) {
      const nums = extractNumbers(effectiveLine);
      let val = pickColumnValue(nums, layout, { serveGrams, maxExpected: 10000 });
      if (val != null && /\bg\b/i.test(effectiveLine) && !/\bmg\b/i.test(effectiveLine) && val < 20) {
        val = Math.round(val * 1000);
      }
      if (val != null) result.sodium = val;
    }
  }

  const matchedFields = [
    result.calories,
    result.protein,
    result.carbs,
    result.fats,
    result.fibre,
    result.sugar,
    result.sodium,
  ].filter((v) => v != null).length;

  return {
    ...result,
    matched_fields: matchedFields,
    raw_text: cleaned.slice(0, 2000),
  };
}

async function recognizeImageBuffer(buffer) {
  const run = async () => {
    const worker = await createWorker(engData.code, 1, {
      langPath: engData.langPath,
      gzip: engData.gzip,
      cachePath: os.tmpdir(),
    });
    try {
      await worker.setParameters({
        tessedit_pageseg_mode: PSM.AUTO,
      });
      const { data } = await worker.recognize(buffer);
      return parseNutritionLabelText(data?.text || '');
    } finally {
      await worker.terminate().catch(() => {});
    }
  };

  const task = ocrQueue.then(run, run);
  ocrQueue = task.catch(() => {});
  return task;
}

module.exports = {
  parseNutritionLabelText,
  recognizeImageBuffer,
};
