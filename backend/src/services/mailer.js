const nodemailer = require('nodemailer');
const config = require('../config');

function hasEmailProvider() {
  return Boolean(config.resendApiKey || config.brevoApiKey || (config.smtpUser && config.smtpPass));
}

async function deliverEmail({ to, subject, text, html, replyTo = null }) {
  if (!hasEmailProvider()) return null;

  if (config.resendApiKey) {
    const r = await fetch('https://api.resend.com/emails', {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${config.resendApiKey}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        from: config.smtpFrom || 'NutriPulse <onboarding@resend.dev>',
        to: [to],
        ...(replyTo ? { reply_to: replyTo } : {}),
        subject,
        text,
        html,
      }),
    });
    if (!r.ok) {
      throw new Error(`Resend failed (${r.status}): ${await r.text()}`);
    }
    return 'resend';
  }

  if (config.brevoApiKey) {
    const r = await fetch('https://api.brevo.com/v3/smtp/email', {
      method: 'POST',
      headers: {
        'api-key': config.brevoApiKey,
        'Content-Type': 'application/json',
        Accept: 'application/json',
      },
      body: JSON.stringify({
        sender: { name: 'NutriPulse', email: config.smtpFrom },
        to: [{ email: to }],
        ...(replyTo ? { replyTo: { email: replyTo } } : {}),
        subject,
        textContent: text,
        htmlContent: html,
      }),
    });
    if (!r.ok) {
      throw new Error(`Brevo failed (${r.status}): ${await r.text()}`);
    }
    return 'brevo';
  }

  if (config.smtpUser && config.smtpPass) {
    const transporter = nodemailer.createTransport({
      host: config.smtpHost,
      port: config.smtpPort,
      secure: config.smtpPort === 465,
      auth: { user: config.smtpUser, pass: config.smtpPass },
    });
    await transporter.sendMail({
      from: config.smtpFrom,
      to,
      ...(replyTo ? { replyTo } : {}),
      subject,
      text,
      html,
    });
    return 'smtp';
  }

  return null;
}

module.exports = {
  hasEmailProvider,
  deliverEmail,
};
