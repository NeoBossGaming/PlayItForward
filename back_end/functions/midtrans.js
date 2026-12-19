// Midtrans BI-SNAP Core API (QRIS). Docs: https://docs.midtrans.com
//
// Two directions:
//  - out: we ask Midtrans for a QRIS code (access token, then generate QR)
//  - in:  Midtrans tells us the QR was paid (a signed notification, which we
//         verify with Midtrans's public key before believing it)
//
// All credentials come from back_end/functions/.env (never committed). See
// .env.example for the names.
const crypto = require("node:crypto");
const fs = require("node:fs");

const SANDBOX_URL = "https://merchants.sbx.midtrans.com";
const PRODUCTION_URL = "https://merchants.midtrans.com";
const QR_GENERATE_PATH = "/v1.0/qr/qr-mpm-generate";
const TOKEN_PATH = "/v1.0/access-token/b2b";
// The path Midtrans signs when it notifies us (part of the signed string)
const QR_NOTIFY_PATH = "/v1.0/qr/qr-mpm-notify";
// Refresh the cached token this long before it really expires
const TOKEN_MARGIN_SECONDS = 60;
// Midtrans notification code meaning "paid"
const NOTIFY_PAID = "00";

// A PEM can be given inline (with \n written as backslash-n) or as a path.
const readPem = (inline, path) => {
  if (inline) return inline.replace(/\\n/g, "\n").trim();
  if (path) return fs.readFileSync(path, "utf8").trim();
  return "";
};

const getConfig = () => {
  const env = process.env;
  const clientId = env.MIDTRANS_CLIENT_ID || "";
  return {
    baseUrl: env.MIDTRANS_BASE_URL || (env.MIDTRANS_IS_PRODUCTION === "true" ?
      PRODUCTION_URL : SANDBOX_URL),
    clientId,
    clientSecret: env.MIDTRANS_CLIENT_SECRET || "",
    partnerId: env.MIDTRANS_PARTNER_ID || clientId,
    channelId: env.MIDTRANS_CHANNEL_ID || "",
    merchantId: env.MIDTRANS_MERCHANT_ID || "",
    // Our private key signs the access-token request
    privateKey: readPem(
        env.MIDTRANS_PRIVATE_KEY, env.MIDTRANS_PRIVATE_KEY_PATH),
    // Midtrans's public key checks the notifications
    midtransPublicKey: readPem(
        env.MIDTRANS_PUBLIC_KEY, env.MIDTRANS_PUBLIC_KEY_PATH),
  };
};

// True when everything needed to ask for a QR is present
const isConfigured = () => {
  const c = getConfig();
  return Boolean(c.clientId && c.clientSecret && c.channelId && c.privateKey);
};

// ISO-8601 in Jakarta time (UTC+7), e.g. 2026-12-19T23:05:30+07:00
const isoJakarta = (date = new Date()) => {
  const shifted = new Date(date.getTime() + 7 * 3600 * 1000);
  return shifted.toISOString().replace(/\.\d+Z$/, "+07:00");
};

const sha256Hex = (text) =>
  crypto.createHash("sha256").update(text).digest("hex");

// The body is hashed minified. We send exactly this string, so both sides
// agree.
const minify = (text) => JSON.stringify(JSON.parse(text));

// Access-token request signature: SHA256withRSA over "clientId|timestamp"
const signToken = (clientId, timestamp, privateKey) => crypto
    .createSign("RSA-SHA256")
    .update(`${clientId}|${timestamp}`)
    .sign(privateKey, "base64");

// Transaction signature: HMAC-SHA512 (key = client secret, output base64) over
// "METHOD:path:accessToken:lowercase-hex-sha256(minified body):timestamp"
const signTransaction = ({method, path, token, body, timestamp, secret}) => {
  const stringToSign =
    `${method}:${path}:${token}:${sha256Hex(body)}:${timestamp}`;
  return crypto.createHmac("sha512", secret)
      .update(stringToSign).digest("base64");
};

// What Midtrans signs on a notification. Same layout as above, but without the
// access token, and signed with Midtrans's private key (RSA).
const notificationStringToSign = (rawBody, timestamp) =>
  `POST:${QR_NOTIFY_PATH}:${sha256Hex(minify(rawBody))}:${timestamp}`;

const verifyNotification = (rawBody, timestamp, signature, publicKey) => {
  if (!publicKey || !timestamp || !signature) return false;
  try {
    return crypto.createVerify("RSA-SHA256")
        .update(notificationStringToSign(rawBody, timestamp))
        .verify(publicKey, signature, "base64");
  } catch (error) {
    return false;
  }
};

let cachedToken = null; // {token, expiresAt}

const getAccessToken = async (config) => {
  if (cachedToken && cachedToken.expiresAt > Date.now()) {
    return cachedToken.token;
  }
  const timestamp = isoJakarta();
  const res = await fetch(config.baseUrl + TOKEN_PATH, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      "X-TIMESTAMP": timestamp,
      "X-CLIENT-KEY": config.clientId,
      "X-SIGNATURE": signToken(config.clientId, timestamp, config.privateKey),
    },
    body: JSON.stringify({grantType: "client_credentials"}),
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok || !data.accessToken) {
    throw new Error(`Midtrans token failed: ${res.status} ` +
        `${data.responseCode} ${data.responseMessage}`);
  }
  const lifetime = Math.max(0, Number(data.expiresIn || 900) -
      TOKEN_MARGIN_SECONDS);
  cachedToken = {
    token: data.accessToken,
    expiresAt: Date.now() + lifetime * 1000,
  };
  return data.accessToken;
};

// Ask Midtrans for a QRIS code. Returns {qrContent, qrUrl, qrImage,
// referenceNo}. orderId doubles as partnerReferenceNo and X-EXTERNAL-ID
// (a UUID: 36 characters, unique; Midtrans wants the two to be equal).
const generateQris = async ({orderId, amount, validUntil}) => {
  const config = getConfig();
  const token = await getAccessToken(config);
  const timestamp = isoJakarta();
  const payload = {
    partnerReferenceNo: orderId,
    amount: {value: `${amount}.00`, currency: "IDR"},
    validityPeriod: isoJakarta(validUntil),
    additionalInfo: {acquirer: "GOPAY"},
  };
  if (config.merchantId) payload.merchantId = config.merchantId;
  const body = JSON.stringify(payload);

  const res = await fetch(config.baseUrl + QR_GENERATE_PATH, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      "Authorization": `Bearer ${token}`,
      "X-TIMESTAMP": timestamp,
      "X-SIGNATURE": signTransaction({
        method: "POST", path: QR_GENERATE_PATH, token, body, timestamp,
        secret: config.clientSecret}),
      "X-PARTNER-ID": config.partnerId,
      "X-EXTERNAL-ID": orderId,
      "CHANNEL-ID": config.channelId,
    },
    body,
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok || !String(data.responseCode).startsWith("200") ||
      !data.qrContent) {
    throw new Error(`Midtrans QRIS failed: ${res.status} ` +
        `${data.responseCode} ${data.responseMessage}`);
  }
  return {
    qrContent: data.qrContent,
    qrUrl: data.qrUrl || "",
    qrImage: data.qrImage || "",
    referenceNo: data.referenceNo || "",
  };
};

module.exports = {
  NOTIFY_PAID, QR_NOTIFY_PATH, getConfig, isConfigured, isoJakarta,
  signToken, signTransaction, notificationStringToSign, verifyNotification,
  generateQris,
};
