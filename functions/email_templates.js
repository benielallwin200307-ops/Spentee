'use strict';

const DEFAULT_SENDER_NAME = 'Spentee Support';
const DEFAULT_SENDER_EMAIL = 'support@spentee.com';
const DEFAULT_SUPPORT_EMAIL = 'support@spentee.com';

const EMAIL_ADDRESS_PATTERN = /^[^\s@<>]+@[^\s@<>]+\.[^\s@<>]+$/;

function sanitizeHeaderText(value, fallback) {
  const cleaned = String(value ?? '').replace(/[\r\n<>]/g, '').trim();
  return cleaned || fallback;
}

function sanitizeEmailAddress(value, fallback) {
  const cleaned = String(value ?? '').replace(/[\r\n]/g, '').trim();
  return EMAIL_ADDRESS_PATTERN.test(cleaned) ? cleaned : fallback;
}

function resolveSenderConfig(overrides = {}) {
  const senderName = sanitizeHeaderText(
    overrides.senderName ?? process.env.AUTH_EMAIL_SENDER_NAME,
    DEFAULT_SENDER_NAME,
  );
  const senderEmail = sanitizeEmailAddress(
    overrides.senderEmail ?? process.env.AUTH_EMAIL_SENDER_EMAIL,
    DEFAULT_SENDER_EMAIL,
  );
  const replyTo = sanitizeEmailAddress(
    overrides.replyTo ?? process.env.AUTH_EMAIL_REPLY_TO,
    DEFAULT_SUPPORT_EMAIL,
  );
  return {
    senderName,
    senderEmail,
    replyTo,
    senderHeader: `${senderName} <${senderEmail}>`,
  };
}

const DEFAULT_SENDER = resolveSenderConfig();
const SENDER_NAME = DEFAULT_SENDER.senderName;
const SENDER_EMAIL = DEFAULT_SENDER.senderEmail;
const SUPPORT_EMAIL = DEFAULT_SENDER.replyTo;
const SENDER_HEADER = DEFAULT_SENDER.senderHeader;

function escapeHtml(value) {
  return String(value ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

function sanitizeActionUrl(rawUrl) {
  const trimmed = String(rawUrl || '').trim();
  if (!trimmed.startsWith('https://')) {
    throw new Error('Action link must use HTTPS.');
  }
  return trimmed;
}

function renderSpenteeEmailShell({
  preheader,
  badgeText,
  heading,
  greeting,
  introLines,
  ctaLabel,
  ctaUrl,
  securityHeading,
  securityNote,
  ignoreNote,
  senderName = SENDER_NAME,
  supportEmail = SUPPORT_EMAIL,
}) {
  const safeUrl = sanitizeActionUrl(ctaUrl);
  const safePreheader = escapeHtml(preheader);
  const safeBadge = escapeHtml(badgeText);
  const safeHeading = escapeHtml(heading);
  const safeGreeting = escapeHtml(greeting);
  const safeIntroHtml = introLines
    .map(
      (line, idx) =>
        `<p style="margin:0 0 ${idx === introLines.length - 1 ? '24px' : '10px'};font-size:15px;line-height:1.6;color:#C4D9E2;">${escapeHtml(line)}</p>`,
    )
    .join('\n              ');
  const safeCtaLabel = escapeHtml(ctaLabel);
  const safeUrlHtml = escapeHtml(safeUrl);
  const safeSecurityHeading = escapeHtml(securityHeading);
  const safeSecurityNote = escapeHtml(securityNote);
  const safeIgnoreNote = escapeHtml(ignoreNote);
  const safeSenderName = escapeHtml(senderName);
  const safeSupportEmail = escapeHtml(supportEmail);

  return `<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <meta http-equiv="X-UA-Compatible" content="IE=edge">
  <title>${safeHeading}</title>
</head>
<body style="margin:0;padding:0;background-color:#030D11;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif;color:#E6F1F5;">
  <div style="display:none;max-height:0;overflow:hidden;opacity:0;color:transparent;">${safePreheader}</div>
  <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" style="background-color:#030D11;padding:24px 12px;">
    <tr>
      <td align="center">
        <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" style="max-width:540px;background-color:#071A23;border:1px solid #163F4D;border-radius:20px;overflow:hidden;">
          <tr>
            <td style="padding:28px 28px 22px;background-color:#04141A;border-bottom:1px solid #133642;">
              <span style="display:inline-block;padding:6px 12px;border-radius:999px;background-color:#0A2E25;border:1px solid #00E676;color:#6BFFB8;font-size:11px;font-weight:700;letter-spacing:0.6px;text-transform:uppercase;">${safeBadge}</span>
              <div style="margin-top:14px;font-size:24px;font-weight:800;color:#FFFFFF;letter-spacing:-0.4px;">Spentee</div>
              <div style="margin-top:2px;font-size:13px;color:#9AB4C0;">Your AI Money Companion</div>
            </td>
          </tr>
          <tr>
            <td style="padding:28px;">
              <h1 style="margin:0 0 12px;font-size:22px;line-height:1.3;font-weight:800;color:#FFFFFF;">${safeHeading}</h1>
              <p style="margin:0 0 12px;font-size:15px;line-height:1.55;font-weight:600;color:#E6F1F5;">${safeGreeting}</p>
              ${safeIntroHtml}
              <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" style="margin:0 0 24px;">
                <tr>
                  <td align="center">
                    <a href="${safeUrlHtml}" target="_blank" rel="noopener noreferrer" style="display:inline-block;width:100%;max-width:300px;box-sizing:border-box;padding:15px 24px;background-color:#00E676;color:#02261E;font-size:15px;font-weight:800;text-decoration:none;border-radius:999px;text-align:center;">${safeCtaLabel}</a>
                  </td>
                </tr>
              </table>
              <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" style="background-color:#051319;border:1px solid #133845;border-radius:14px;margin-bottom:18px;">
                <tr>
                  <td style="padding:16px;">
                    <p style="margin:0 0 6px;font-size:12.5px;font-weight:700;color:#FFFFFF;">${safeSecurityHeading}</p>
                    <p style="margin:0 0 10px;font-size:12.5px;line-height:1.55;color:#A7C0CB;">${safeSecurityNote}</p>
                    <p style="margin:0;font-size:11.5px;line-height:1.45;word-break:break-all;color:#6BFFB8;">${safeUrlHtml}</p>
                  </td>
                </tr>
              </table>
              <p style="margin:0;font-size:13px;line-height:1.55;color:#9AB4C0;">${safeIgnoreNote}</p>
            </td>
          </tr>
          <tr>
            <td style="padding:20px 28px;background-color:#041218;border-top:1px solid #11313D;font-size:12.5px;line-height:1.6;color:#9AB4C0;">
              <div style="font-weight:700;color:#FFFFFF;">${safeSenderName}</div>
              <div style="margin-top:2px;"><a href="mailto:${safeSupportEmail}" style="color:#6BFFB8;text-decoration:underline;">${safeSupportEmail}</a></div>
              <div style="margin-top:4px;">Need help? Contact our support team.</div>
            </td>
          </tr>
        </table>
      </td>
    </tr>
  </table>
</body>
</html>`;
}

function buildVerificationEmail({ displayName, actionUrl, senderConfig } = {}) {
  const sender = resolveSenderConfig(senderConfig);
  const safeName = String(displayName || '').trim();
  const greeting = safeName ? `Hi ${safeName},` : 'Hi there,';
  const subject = 'Welcome to Spentee. Verify your email';
  const safeUrl = sanitizeActionUrl(actionUrl);

  const introLines = [
    'Welcome to Spentee, your AI Money Companion.',
    'Please verify your email address to confirm your account and help protect your financial information.',
  ];
  const securityNote =
    "This verification link is intended for your account and can only be used according to Firebase's action-link rules. If the link expires or no longer works, open Spentee and request a new verification email.";
  const ignoreNote =
    "If you didn't create a Spentee account, you can safely ignore this email.";

  const html = renderSpenteeEmailShell({
    preheader: 'Confirm your email address to secure your Spentee account.',
    badgeText: 'Account Verification',
    heading: 'Welcome to Spentee!',
    greeting,
    introLines,
    ctaLabel: 'Verify My Email',
    ctaUrl: safeUrl,
    securityHeading: 'Security & link guidance',
    securityNote,
    ignoreNote,
    senderName: sender.senderName,
    supportEmail: sender.replyTo,
  });

  const text = [
    'Welcome to Spentee!',
    '',
    greeting,
    '',
    introLines[0],
    introLines[1],
    '',
    `Verify My Email: ${safeUrl}`,
    '',
    securityNote,
    '',
    ignoreNote,
    '',
    sender.senderName,
    sender.replyTo,
    'Need help? Contact our support team.',
  ].join('\n');

  return {
    from: sender.senderHeader,
    replyTo: sender.replyTo,
    subject,
    html,
    text,
  };
}

function buildPasswordResetEmail({ displayName, actionUrl, senderConfig } = {}) {
  const sender = resolveSenderConfig(senderConfig);
  const safeName = String(displayName || '').trim();
  const greeting = safeName ? `Hi ${safeName},` : 'Hi there,';
  const subject = 'Reset your Spentee password';
  const safeUrl = sanitizeActionUrl(actionUrl);

  const introLines = [
    'We received a request to reset your Spentee password. Tap the button below to choose a strong new password.',
  ];
  const securityNote =
    "This password reset link can only be used according to Firebase's action-link rules. If it expires or no longer works, open Spentee -> Login -> Forgot Password? to request a new link.";
  const ignoreNote =
    "Didn't request a password reset? You can safely ignore this email—your Spentee password and financial records remain safe.";

  const html = renderSpenteeEmailShell({
    preheader: 'Follow this secure link to reset your Spentee account password.',
    badgeText: 'Password Reset',
    heading: 'Reset your Spentee password',
    greeting,
    introLines,
    ctaLabel: 'Reset My Password',
    ctaUrl: safeUrl,
    securityHeading: 'Link not clickable or expired?',
    securityNote,
    ignoreNote,
    senderName: sender.senderName,
    supportEmail: sender.replyTo,
  });

  const text = [
    greeting,
    '',
    'Use the secure link below to reset your Spentee password:',
    safeUrl,
    '',
    securityNote,
    '',
    ignoreNote,
    '',
    sender.senderName,
    sender.replyTo,
    'Need help? Contact our support team.',
  ].join('\n');

  return {
    from: sender.senderHeader,
    replyTo: sender.replyTo,
    subject,
    html,
    text,
  };
}

module.exports = {
  DEFAULT_SENDER_NAME,
  DEFAULT_SENDER_EMAIL,
  DEFAULT_SUPPORT_EMAIL,
  SENDER_NAME,
  SENDER_EMAIL,
  SUPPORT_EMAIL,
  SENDER_HEADER,
  resolveSenderConfig,
  escapeHtml,
  buildVerificationEmail,
  buildPasswordResetEmail,
};
