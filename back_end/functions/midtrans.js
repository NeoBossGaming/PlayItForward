// Midtrans Core API (QRIS via GoPay). Docs: https://docs.midtrans.com
//
// Two directions:
//  - out: we ask Midtrans to charge a QRIS code (POST /v2/charge)
//  - in:  Midtrans tells us the QR was paid (an HTTP notification, which we
//         verify with the server key before believing it)
//
// The only secret is the server key, in back_end/functions/.env (never
// committed). See back_end/MIDTRANS_SETUP.md.
const crypto = require("node:crypto");

const SANDBOX_URL = "https://api.sandbox.midtrans.com";
const PRODUCTION_URL = "https://api.midtrans.com";
// Midtrans transaction_status meaning "money received" for QRIS
const STATUS_PAID = "settlement";

const getConfig = () => {
  const env = process.env;
  return {
    // Trim spaces and stray quotes: a pasted key often carries them
    serverKey: (env.MIDTRANS_SERVER_KEY || "").trim()
        .replace(/^["']|["']$/g, ""),
    baseUrl: env.MIDTRANS_BASE_URL || (env.MIDTRANS_IS_PRODUCTION === "true" ?
      PRODUCTION_URL : SANDBOX_URL),
  };
};

const isConfigured = () => Boolean(getConfig().serverKey);

// Midtrans signs a notification as SHA512(order_id + status_code +
// gross_amount + server_key), all as the strings Midtrans sent.
const notificationSignature = (body, serverKey, grossAmount) => crypto
    .createHash("sha512")
    .update(`${body.order_id}${body.status_code}` +
        `${grossAmount === undefined ? body.gross_amount : grossAmount}` +
        serverKey)
    .digest("hex");

// gross_amount exactly as written in the raw JSON ("15000.00"), because
// parsing it as a number would lose the ".00" the signature was made with.
const rawGrossAmount = (rawBody) => {
  const match = /"gross_amount"\s*:\s*"?([^",}\s]+)"?/.exec(rawBody || "");
  return match ? match[1] : undefined;
};

// Check a notification. Returns {valid, reason}; `reason` says why not, with
// no secrets in it, so it is safe to log.
const checkNotification = (body, serverKey, rawBody) => {
  if (!serverKey) return {valid: false, reason: "no server key configured"};
  if (!body || typeof(body.signature_key) !== "string") {
    return {valid: false, reason: "no signature_key in the body"};
  }
  const given = Buffer.from(body.signature_key);
  const candidates = [rawGrossAmount(rawBody), body.gross_amount,
    Number(body.gross_amount).toFixed(2), String(Number(body.gross_amount))]
      .filter((v) => v !== undefined && v !== "NaN");
  for (const gross of new Set(candidates.map(String))) {
    const expected = Buffer.from(notificationSignature(body, serverKey, gross));
    if (expected.length === given.length &&
        crypto.timingSafeEqual(expected, given)) {
      return {valid: true, reason: ""};
    }
  }
  return {valid: false, reason: "signature does not match (wrong server " +
      "key, or order_id/status_code/gross_amount differ from what was signed)"};
};

const verifyNotification = (body, serverKey, rawBody) =>
  checkNotification(body, serverKey, rawBody).valid;

const basicAuth = (serverKey) =>
  "Basic " + Buffer.from(`${serverKey}:`).toString("base64");

const post = async (config, path, payload) => {
  const res = await fetch(config.baseUrl + path, {
    method: "POST",
    headers: {
      "Accept": "application/json",
      "Content-Type": "application/json",
      "Authorization": basicAuth(config.serverKey),
    },
    body: JSON.stringify(payload),
  });
  const data = await res.json().catch(() => ({}));
  return {httpStatus: res.status, data};
};

// Ask Midtrans itself what happened to an order (GET /v2/{order_id}/status,
// authenticated with our server key). Midtrans recommends this as the way to
// confirm a notification: the answer comes from Midtrans over our own
// connection, so nobody else can fake it. Returns the parsed reply or null.
const fetchStatus = async (orderId) => {
  const config = getConfig();
  try {
    const res = await fetch(
        `${config.baseUrl}/v2/${encodeURIComponent(orderId)}/status`, {
          headers: {
            "Accept": "application/json",
            "Authorization": basicAuth(config.serverKey),
          },
        });
    return await res.json();
  } catch (error) {
    console.error("Midtrans status check failed", error);
    return null;
  }
};

// A short fingerprint of the server key, for comparing the deployed key with
// the one in the dashboard without revealing it.
const keyFingerprint = () => {
  const key = getConfig().serverKey;
  return {
    length: key.length,
    sha256_prefix: crypto.createHash("sha256").update(key).digest("hex")
        .slice(0, 8),
  };
};

// The QR picture as base64, or "" if it cannot be fetched (the cabinet then
// shows its placeholder; the QR string is still returned).
const qrImageUrl = (data) => {
  const action = (data.actions || [])
      .find((a) => a.name === "generate-qr-code");
  return action && action.url ? action.url : "";
};

const fetchQrImage = async (url) => {
  if (!url) return "";
  try {
    const res = await fetch(url);
    if (!res.ok) return "";
    return Buffer.from(await res.arrayBuffer()).toString("base64");
  } catch (error) {
    console.error("QR image fetch failed", error);
    return "";
  }
};

// Charge a QRIS code. orderId is our order id (a UUID, 36 characters, within
// Midtrans's 50). Returns {qrContent, qrImage, referenceNo}.
const generateQris = async ({orderId, amount, expirySeconds}) => {
  const config = getConfig();
  const payload = {
    payment_type: "qris",
    transaction_details: {order_id: orderId, gross_amount: amount},
    qris: {acquirer: "gopay"},
    custom_expiry: {expiry_duration: expirySeconds, unit: "second"},
  };
  let reply = await post(config, "/v2/charge", payload);
  if (reply.httpStatus >= 400 && reply.httpStatus < 500) {
    // Do not lose a sale over the optional expiry: try once without it.
    delete payload.custom_expiry;
    reply = await post(config, "/v2/charge", payload);
  }
  const data = reply.data;
  if (String(data.status_code) !== "201" || !data.qr_string) {
    throw new Error(`Midtrans charge failed: ${reply.httpStatus} ` +
        `${data.status_code} ${data.status_message}`);
  }
  return {
    qrContent: data.qr_string,
    qrUrl: qrImageUrl(data),
    qrImage: await fetchQrImage(qrImageUrl(data)),
    referenceNo: data.transaction_id || "",
  };
};

module.exports = {
  STATUS_PAID, getConfig, isConfigured, notificationSignature,
  checkNotification, verifyNotification, generateQris, fetchStatus,
  keyFingerprint,
};
