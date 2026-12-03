require('dotenv').config();
const path = require('path');

module.exports = {
  port: Number(process.env.PORT || 4000),
  jwtSecret: process.env.JWT_SECRET || 'healthify-core-dev-secret-change-in-prod',
  jwtRefreshSecret: process.env.JWT_REFRESH_SECRET || 'healthify-core-dev-refresh-secret-change-in-prod',
  accessTokenTtl: process.env.ACCESS_TOKEN_TTL || '1h',
  refreshTokenDays: Number(process.env.REFRESH_TOKEN_DAYS || 30),
  foodsDbPath: process.env.FOODS_DB_PATH || path.join(__dirname, '..', 'data', 'healthify_foods.db'),
  appDbPath: process.env.APP_DB_PATH || path.join(__dirname, '..', 'data', 'healthify_app.db'),
  exposeDevOtp: process.env.NODE_ENV === 'test' || process.env.EXPOSE_DEV_OTP === 'true',
  smtpHost: process.env.SMTP_HOST || 'smtp.gmail.com',
  smtpPort: Number(process.env.SMTP_PORT || 587),
  smtpUser: process.env.SMTP_USER || '',
  smtpPass: process.env.SMTP_PASS || '',
  smtpFrom: process.env.EMAIL_FROM || process.env.SMTP_FROM || process.env.SMTP_USER || 'onboarding@resend.dev',
  resendApiKey: process.env.RESEND_API_KEY || '',
  brevoApiKey: process.env.BREVO_API_KEY || '',
  usdaApiKey: process.env.USDA_API_KEY || 'DEMO_KEY',
  geminiApiKey: process.env.GEMINI_API_KEY || '',
  adminSecret: process.env.ADMIN_SECRET || '',
  firebaseServiceAccountJson: process.env.FIREBASE_SERVICE_ACCOUNT_JSON || '',
  firebaseDatabaseId: process.env.FIREBASE_FIRESTORE_DATABASE_ID || '(default)',
  firestorePrefix: process.env.FIRESTORE_COLLECTION_PREFIX || 'healthify_',
};
