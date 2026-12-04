'use strict';

const SENDER_NAME = 'Spentee';
const SENDER_EMAIL = 'no-reply@spentee.com';
const SUPPORT_EMAIL = 'support@spentee.com';
const SENDER_HEADER = `${SENDER_NAME} <${SENDER_EMAIL}>`;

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
  introText,
  ctaLabel,
  ctaUrl,
  securityNote,
  expiredHelpText,
}) {
  const safeUrl = sanitizeActionUrl(ctaUrl);
  const safePreheader = escapeHtml(preheader);
  const safeBadge = escapeHtml(badgeText);
  const safeHeading = escapeHtml(heading);
  const safeGreeting = escapeHtml(greeting);
  const safeIntro = escapeHtml(introText);
  const safeCtaLabel = escapeHtml(ctaLabel);
  const safeUrlHtml = escapeHtml(safeUrl);
  const safeSecurity = escapeHtml(securityNote);
  const safeExpiredHelp = escapeHtml(expiredHelpText);

  return `<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <meta http-equiv="X-UA-Compatible" content="IE=edge">
  <title>${safeHeading}</title>
</head>
<body style="margin:0;padding:0;background-color:#030D11;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif;color:#E2EEF2;">
  <div style="display:none;max-height:0;overflow:hidden;opacity:0;color:transparent;">${safePreheader}</div>
  <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" style="background-color:#030D11;padding:24px 12px;">
    <tr>
      <td align="center">
        <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" style="max-width:540px;background-color:#071A23;border:1px solid #143A47;border-radius:20px;overflow:hidden;">
          <tr>
            <td style="padding:28px 28px 20px;background-color:#04141A;border-bottom:1px solid #11313D;">
              <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0">
                <tr>
                  <td>
                    <span style="display:inline-block;padding:6px 12px;border-radius:999px;background-color:#0A2E25;border:1px solid #00E676;color:#00E676;font-size:11px;font-weight:700;letter-spacing:0.6px;text-transform:uppercase;">${safeBadge}</span>
                    <div style="margin-top:14px;font-size:24px;font-weight:800;color:#FFFFFF;letter-spacing:-0.4px;">Spentee</div>
                    <div style="margin-top:2px;font-size:12.5px;color:#8CA7B4;">Your AI Money Companion</div>
                  </td>
                </tr>
              </table>
            </td>
          </tr>
          <tr>
            <td style="padding:28px;">
              <h1 style="margin:0 0 12px;font-size:21px;line-height:1.3;font-weight:800;color:#FFFFFF;">${safeHeading}</h1>
              <p style="margin:0 0 12px;font-size:14.5px;line-height:1.55;color:#CBE0E7;">${safeGreeting}</p>
              <p style="margin:0 0 24px;font-size:14.5px;line-height:1.6;color:#9FB7C2;">${safeIntro}</p>
              <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" style="margin:0 0 24px;">
                <tr>
                  <td align="center">
                    <a href="${safeUrlHtml}" target="_blank" rel="noopener noreferrer" style="display:inline-block;width:100%;max-width:320px;box-sizing:border-box;padding:15px 24px;background-color:#00E676;color:#00241D;font-size:15px;font-weight:800;text-decoration:none;border-radius:999px;text-align:center;">${safeCtaLabel}</a>
                  </td>
                </tr>
              </table>
              <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" style="background-color:#051319;border:1px solid #123440;border-radius:14px;margin-bottom:20px;">
                <tr>
                  <td style="padding:14px 16px;">
                    <p style="margin:0 0 6px;font-size:12px;font-weight:700;color:#FFFFFF;">Link not clickable or expired?</p>
                    <p style="margin:0 0 8px;font-size:12px;line-height:1.5;color:#8EA7B3;">${safeExpiredHelp}</p>
                    <p style="margin:0;font-size:11.5px;line-height:1.45;word-break:break-all;color:#00E676;">${safeUrlHtml}</p>
                  </td>
                </tr>
              </table>
              <p style="margin:0;font-size:12.5px;line-height:1.5;color:#829CA8;">${safeSecurity}</p>
            </td>
          </tr>
          <tr>
            <td style="padding:18px 28px;background-color:#041218;border-top:1px solid #102D38;font-size:12px;line-height:1.5;color:#73909D;">
              <div>Sent by <strong style="color:#B4CCD4;">Spentee</strong> (${SENDER_EMAIL})</div>
              <div style="margin-top:4px;">Questions or need help? Contact <a href="mailto:${SUPPORT_EMAIL}" style="color:#00E676;text-decoration:none;">${SUPPORT_EMAIL}</a></div>
              <div style="margin-top:4px;font-size:11px;color:#58737F;">Note: Google Sign-In accounts do not require this email verification step.</div>
            </td>
          </tr>
        </table>
      </td>
    </tr>
  </table>
</body>
</html>`;
}

function buildVerificationEmail({ displayName, actionUrl }) {
  const safeName = String(displayName || '').trim();
  const greeting = safeName ? `Hi ${safeName},` : 'Hi there,';
  const subject = 'Verify your email address for Spentee';
  const safeUrl = sanitizeActionUrl(actionUrl);

  const html = renderSpenteeEmailShell({
    preheader: 'Confirm your email address to protect your Spentee account and enable cloud sync.',
    badgeText: 'Account Verification',
    heading: 'Verify your Spentee email',
    greeting,
    introText:
      'Tap the button below to confirm your email address, protect your account, and unlock encrypted Firebase backup across your devices.',
    ctaLabel: 'Verify My Email',
    ctaUrl: safeUrl,
    expiredHelpText:
      'Verification links expire automatically for your security. If the button fails or has expired, open the Spentee app and tap "Resend Verification Email" to receive a fresh link, or paste this URL into your browser:',
    securityNote:
      'If you did not create a Spentee account, you can safely ignore this message—no access is granted without clicking the link above.',
  });

  const text = [
    `${greeting}`,
    '',
    'Verify your Spentee email address to protect your account and unlock Firebase cloud sync:',
    safeUrl,
    '',
    'Link expired? Open the Spentee app and tap "Resend Verification Email" for a fresh link.',
    `Need help? Contact ${SUPPORT_EMAIL}`,
    '',
    `Sent by ${SENDER_NAME} (${SENDER_EMAIL})`,
  ].join('\n');

  return {
    from: SENDER_HEADER,
    replyTo: SUPPORT_EMAIL,
    subject,
    html,
    text,
  };
}

function buildPasswordResetEmail({ displayName, actionUrl }) {
  const safeName = String(displayName || '').trim();
  const greeting = safeName ? `Hi ${safeName},` : 'Hi there,';
  const subject = 'Reset your Spentee password';
  const safeUrl = sanitizeActionUrl(actionUrl);

  const html = renderSpenteeEmailShell({
    preheader: 'Follow this secure link to reset your Spentee account password.',
    badgeText: 'Password Reset',
    heading: 'Reset your Spentee password',
    greeting,
    introText:
      'We received a request to reset your Spentee password. Tap the button below to choose a strong new password.',
    ctaLabel: 'Reset My Password',
    ctaUrl: safeUrl,
    expiredHelpText:
      'For security, password reset links expire automatically after a short time and work only once. If this link expired, return to the Spentee Login screen and tap "Forgot Password?" to request a new one, or copy this URL:',
    securityNote:
      'Didn\'t request a password reset? You can safely ignore this email—your Spentee password and financial records remain safe.',
  });

  const text = [
    `${greeting}`,
    '',
    'Use the secure link below to reset your Spentee password:',
    safeUrl,
    '',
    'Link expired? Open Spentee -> Login -> Forgot Password? to request a new link.',
    `Need help? Contact ${SUPPORT_EMAIL}`,
    '',
    'Didn\'t request this? Ignore this message; your account remains secure.',
  ].join('\n');

  return {
    from: SENDER_HEADER,
    replyTo: SUPPORT_EMAIL,
    subject,
    html,
    text,
  };
}

module.exports = {
  SENDER_NAME,
  SENDER_EMAIL,
  SUPPORT_EMAIL,
  SENDER_HEADER,
  escapeHtml,
  buildVerificationEmail,
  buildPasswordResetEmail,
};
