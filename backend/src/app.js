const path = require('node:path');
const express = require('express');
const cors = require('cors');
const { firestoreSync } = require('./db');
const authRoutes = require('./routes/auth');
const foodsRoutes = require('./routes/foods');
const foodlogRoutes = require('./routes/foodlog');
const workoutRoutes = require('./routes/workouts');
const mealsRoutes = require('./routes/meals');
const trackerRoutes = require('./routes/trackers');

const app = express();

// Start Firestore hydration eagerly when configured
firestoreSync.ensureHydrated().catch(() => {});

app.use(cors({
  origin: true,
  methods: ['GET', 'POST', 'PUT', 'PATCH', 'DELETE', 'OPTIONS'],
  allowedHeaders: ['Content-Type', 'Authorization', 'x-admin-secret'],
}));
app.use(express.json({ limit: '15mb' }));
app.use('/assets', express.static(path.join(__dirname, '..', 'public')));

app.get('/health', (_req, res) => {
  res.json({
    ok: true,
    service: 'health-fuel-backend',
    firestore: firestoreSync.getStatus(),
  });
});

app.get('/privacy', (_req, res) => {
  res.type('html').send(`<!doctype html>
<html lang="en">
<head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Health Fuel — Privacy Policy</title></head>
<body style="font-family:system-ui,-apple-system,sans-serif;max-width:720px;margin:40px auto;padding:0 20px;line-height:1.6;color:#171717">
  <h1>Health Fuel Privacy Policy</h1>
  <p>Last updated: December 2026</p>
  <h2>1. Data We Collect</h2>
  <ul>
    <li><strong>Account Info:</strong> Name and email address or phone number when you create a cloud account.</li>
    <li><strong>Health &amp; Fitness Logs:</strong> Height, weight, target weight, age, gender, activity level, meals, workouts, water, sleep, fasting timers, optional step counts, and optional progress photos you choose to save.</li>
    <li><strong>Camera &amp; Photos:</strong> Used only when you choose to scan barcodes, read nutrition labels, snap food photos, or save progress photos.</li>
  </ul>
  <h2>2. How Data Is Used</h2>
  <p>Your data is used strictly to calculate calorie/macro budgets and persist your personal fitness logs inside the app. We do not sell your personal or health data to third parties or advertisers.</p>
  <h2>3. Optional Offline Mode</h2>
  <p>You can use Health Fuel offline on your device without creating a cloud account; offline data remains on your phone.</p>
  <h2>4. Account &amp; Data Deletion</h2>
  <p>You can permanently delete your cloud account and all associated logs anytime inside the app under <strong>Profile &rarr; Privacy &amp; Account &rarr; Delete Account &amp; Data</strong>, or via <a href="/account-deletion">Account Deletion instructions</a>.</p>
  <h2>5. Contact</h2>
  <p>Email: <a href="mailto:rohansagar005@gmail.com">rohansagar005@gmail.com</a></p>
</body>
</html>`);
});

app.get('/account-deletion', (_req, res) => {
  res.type('html').send(`<!doctype html>
<html lang="en">
<head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Health Fuel — Delete Account &amp; Data</title></head>
<body style="font-family:system-ui,-apple-system,sans-serif;max-width:720px;margin:40px auto;padding:0 20px;line-height:1.6;color:#171717">
  <h1>Delete Your Health Fuel Account &amp; Data</h1>
  <p>To immediately erase your account and all synced nutrition, workout, tracker, and progress-photo records:</p>
  <ol>
    <li>Open <strong>Health Fuel</strong> on your device.</li>
    <li>Tap the <strong>Profile</strong> tab.</li>
    <li>Scroll to <strong>Privacy &amp; Account</strong> and tap <strong>Delete Account &amp; Data</strong>.</li>
    <li>Confirm permanent deletion. All server records and session tokens are erased immediately.</li>
  </ol>
  <p>If you cannot access the app, email <a href="mailto:rohansagar005@gmail.com">rohansagar005@gmail.com</a> from your registered email address with the subject <em>Delete Health Fuel Account</em>.</p>
</body>
</html>`);
});

app.use('/api/v1', async (_req, _res, next) => {
  await firestoreSync.ensureHydrated();
  next();
});

app.use('/api/v1/auth', authRoutes);
app.use('/api/v1/foods', foodsRoutes);
app.use('/api/v1/foodlog', foodlogRoutes);
app.use('/api/v1/workouts', workoutRoutes);
app.use('/api/v1/meals', mealsRoutes);
app.use('/api/v1/trackers', trackerRoutes);

app.use((err, _req, res, _next) => {
  console.error(err);
  res.status(500).json({ error: 'Internal server error' });
});

module.exports = app;
