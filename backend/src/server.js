const config = require('./config');
const app = require('./app');

app.listen(config.port, () => {
  console.log(`Healthify Calorie Backend listening on http://localhost:${config.port}`);
});
