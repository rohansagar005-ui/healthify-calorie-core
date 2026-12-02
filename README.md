# Healthify Calorie Core (Reverse-Engineered from HealthifyMe v31.9)

Extracted and rebuilt core **authentication** and **food calorie & macro calculation** functionality from `com.healthifyme.basic` (`v31.9`), stripped of ads, payment SDKs, CGM/smart-scale drivers, social feeds, and other non-core modules.

## What Was Reverse-Engineered from the APK

1. **Food & Serving Database (`assets/SecuredHealthifyMe.sqlite`)**
   - Decrypted SQLCipher v4 food catalog containing:
     - **`16,810`** foods (`foods` table: `calories`, `protein`, `fats`, `carbs`, `fibre` per 100g, `food_category` `I`/`R`/`PF`/`RF`, `food_rank`, meal relevance weights)
     - **`43,528`** searchable food names & aliases (`foodnames_v2`)
     - **`69,720`** serving unit mappings (`foodmeasuretoweightmaps`: `katori`, `bowl`, `cup`, `paratha`, `piece`, `grams`, `oz`, `serve`, etc.)
   - Exported into a clean unencrypted SQLite file at `backend/data/healthify_foods.db` (workout tables and bloat stripped).

2. **Calorie & Macro Calculation (`com.healthifyme.basic.utils.FoodLogUtils`)**
   - **Portion scaling (`getQuantityFactoredValue` / `calculateCalories`)**:
     $$\text{value} = \frac{\text{basePer100g} \times \text{quantity} \times \text{measureWeight}}{100}$$
   - **PFCF Ratio Balance (`getPFCFRatioBalance`)**:
     - Energy split: $\text{Protein} \times 4$, $\text{Fats} \times 9$, $\text{Carbs} \times 4$, $\text{Fibre} \times 4$
     - Classifications (`LOW` / `BALANCED` / `HIGH`):
       - **Protein**: `< 15%` LOW, `15%–25%` BALANCED, `> 25%` HIGH
       - **Fats**: `< 25%` LOW, `25%–35%` BALANCED, `> 35%` HIGH
       - **Carbs**: `< 45%` LOW, `45%–55%` BALANCED, `> 55%` HIGH
       - **Fibre**: `< 10%` LOW, `10%–20%` BALANCED, `> 20%` HIGH

3. **Meal Types (`com.healthifyme.mealtype.MealTypeInterface$MealType`)**
   - `B` (Breakfast, 25%), `SM` (Morning Snack, 10%), `L` (Lunch, 30%), `S` (Evening Snack, 10%), `D` (Dinner, 25%).

---

## Project Structure

- `backend/` — Node.js + Express + built-in `node:sqlite` REST API (`PORT=4000`)
  - Auth: `POST /api/v1/auth/signup`, `POST /api/v1/auth/login`, `POST /api/v1/auth/otp/send`, `POST /api/v1/auth/otp/verify`, `POST /api/v1/auth/refresh`, `POST /api/v1/auth/logout`, `GET /api/v1/auth/me`, `PUT /api/v1/auth/profile`
  - Foods & Calculator: `GET /api/v1/foods/search`, `GET /api/v1/foods/:id`, `POST /api/v1/foods/calculate`, `GET/POST/DELETE /api/v1/foods/custom`
  - Food Log: `GET /api/v1/foodlog/daily`, `GET /api/v1/foodlog/history`, `POST /api/v1/foodlog`, `PATCH /api/v1/foodlog/:id`, `DELETE /api/v1/foodlog/:id`
- `frontend/` — Flutter Material 3 client (Auth + OTP, Daily Calorie Diary, Food Calorie Calculator across 43,528+ foods, Custom Foods, BMR/TDEE Calorie Budget & Profile)

---

## Running Locally

### 1. Start the Node.js Backend
```powershell
cd "r:\Healthify Me reverse Enginneer\backend"
npm install
npm start
```
Run backend tests:
```powershell
npm test
```

### 2. Run the Flutter Frontend
```powershell
cd "r:\Healthify Me reverse Enginneer\frontend"
flutter pub get
flutter run
```
- On Android Emulator, the app automatically connects to `http://10.0.2.2:4000`.
- On Windows/Web/Desktop, it connects to `http://localhost:4000` (editable directly on the login screen).
