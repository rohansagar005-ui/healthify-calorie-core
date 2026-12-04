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

app.use(cors());
app.use(express.json({ limit: '15mb' }));
app.use('/assets', express.static(path.join(__dirname, '..', 'public')));

app.get('/health', (_req, res) => {
  res.json({
    ok: true,
    service: 'healthify-calorie-backend',
    firestore: firestoreSync.getStatus(),
  });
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
