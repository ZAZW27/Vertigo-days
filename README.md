# Vertigo-days

**Vertigo** is a personal, offline-first Android calorie, exercise, weight, and body tracker built with **Flutter** and **SQLite (`drift` + `FTS5`)**.

No accounts, no subscriptions, no ads, no analytics, and no backend server.

---

## Key Features

- **Chat-style Food Diary**
  - Natural English & Indonesian input (`yogurt 150g, 2 butir telur rebus dan 1 sdm madu`, `kayaknya aku baru aja minum seperempat susu ultramilk coklat 1 liter deh`, `oreo strawberry 5 biji`).
  - Splits multi-item meals, parses grams/ml/liters/kg, portions, and Indonesian/English fractions (`seperempat`, `setengah`, `1/4`, `half`, etc.).
  - Instant offline **FTS5 autocomplete** while typing (zero AI calls).
  - Vague-food disambiguation (`"Want something specific?"` → variant picker or generic entry).
  - Bidirectional **Grams ↔ Pieces** amount sheet with per-piece nutrition breakdown.
  - Snapshot-safe diary entries (editing or deleting a saved food never alters past days).
  - Scroll-driven Sliver date header morphing smoothly between **Wheel Mode** (diagonal circular wheel with daily summaries) and **Row Mode** (full-week horizontal strip).
  - Bilingual live UI toggle (**English / Indonesia**).
- **Local-First Nutrition Lookup**
  - Lookup order: Local SQLite FTS5 library → Open Food Facts (no API key, strict matching) → optional user-supplied AI fallback.
  - Auto-detects AI provider from API key (Google Gemini, Anthropic Claude, Groq, OpenRouter, xAI Grok, OpenAI, or custom OpenAI-compatible host), dynamically discovers & caches usable models with `(+ camera)` badges, includes a live **Check** button, and auto-retries transient `HTTP 502/503/504` spikes.
  - API keys are stored encrypted on-device via `flutter_secure_storage` (never hardcoded or committed).
  - Unknown nutrient fields remain `null` and render as `-` (never `0`).
  - Full offline support with **Pending lookup** queue.
- **100% Local Exercise & Strength Tracking (Zero AI)**
  - Parses cardio duration (`30 mins running and 15 mins stretching`), distance (`cycling 35km` with editable default speed `km/h`), and strength sets (`curls 6 kg 12x3`, shared `20x10 push ups, pull ups, laterals`).
  - Disambiguates food names containing exercise words (`pre-workout drink`, `isotonic for running`) and asks to clarify unclear workouts (`I did cardio for 50km today`).
  - **Quick Workout** modal (top-right barbell button) with uniform minimalist icons, inline keyboard-editable steppers, cardio distance/pace, and strength reps/sets.
  - Always labeled **Estimate** (never AI estimate).
- **Weight, Body & Strength Progress (Male-only)**
  - Weight Tracker with target weight, line chart + dashed target line, and swipe-to-delete history.
  - **Kemenkes Indonesia BMI** categories, **US Navy male body fat range** (`±3%`, rejects `waist ≤ neck`), BMI+age fallback (`±5%`), 5 ACE-aligned male SVG silhouettes, visual stage-to-measurement estimation, and `"Estimate, not medical advice"` notice.
  - **Strength Progress** screen tracking load and volume (`kg × reps × sets`) per exercise over time.
- **Water, Weekly Summary, Goal Calculator & Onboarding**
  - 4-step First Launch onboarding (3-column DOB wheel, vertical height ruler `cm/ft`, horizontal weight ruler `kg/lbs`, Mifflin-St Jeor daily goals + `"Save foods on this phone"` toggle).
  - Water tracker (`+1 glass` / `Undo`), 7-day Weekly Summary with shareable text, and male-only Mifflin-St Jeor Goal Calculator.

### Planned (Phase 6 / Later)
- Photo food logging (multimodal AI), Android local notification reminders, Android home screen widget, and Meal Planning (`Plan` tab currently shows *Coming soon*).

---

## Tech Stack

- **Flutter** (Dart, Material, zero-bloat custom animations)
- **SQLite** via `drift` + `sqlite3_flutter_libs` with **FTS5** virtual search table
- **flutter_secure_storage** for encrypted on-device API keys
- **flutter_svg** for male body silhouettes
- **http** & **intl**

---

## Running & Building

```bash
# Install dependencies
flutter pub get

# Run tests
flutter test

# Build optimized split release APKs (<10 MB per ABI)
flutter build apk --release --split-per-abi --obfuscate --split-debug-info=build/debug-info
```

Install on an Android phone (64-bit):
```bash
adb install -r build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
```
