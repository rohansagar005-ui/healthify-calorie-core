const express = require('express');
const cors = require('cors');
const authRoutes = require('./routes/auth');
const foodsRoutes = require('./routes/foods');
const foodlogRoutes = require('./routes/foodlog');
const workoutRoutes = require('./routes/workouts');
const mealsRoutes = require('./routes/meals');
const trackerRoutes = require('./routes/trackers');

const app = express();

app.use(cors());
app.use(express.json({ limit: '15mb' }));

app.get('/health', (_req, res) => {
  res.json({ ok: true, service: 'healthify-calorie-backend' });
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
