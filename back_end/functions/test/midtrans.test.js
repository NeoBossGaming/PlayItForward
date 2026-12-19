// Unit tests for the Midtrans signing helpers. No emulator or network needed:
//   node --test test/midtrans.test.js
const test = require("node:test");
const assert = require("node:assert/strict");
const crypto = require("node:crypto");
const midtrans = require("../midtrans");

const {publicKey, privateKey} = crypto.generateKeyPairSync("rsa", {
  modulusLength: 2048,
  publicKeyEncoding: {type: "spki", format: "pem"},
  privateKeyEncoding: {type: "pkcs8", format: "pem"},
});

const body = JSON.stringify({
  originalPartnerReferenceNo: "o1", latestTransactionStatus: "00",
  amount: {value: "15000.00", currency: "IDR"},
});
const timestamp = "2026-12-19T23:00:00+07:00";
const sign = (text) => crypto.createSign("RSA-SHA256")
    .update(text).sign(privateKey, "base64");

test("a notification signed by Midtrans verifies", () => {
  const signature = sign(midtrans.notificationStringToSign(body, timestamp));
  assert.equal(
      midtrans.verifyNotification(body, timestamp, signature, publicKey), true);
  // whitespace in the body does not matter: it is minified before hashing
  const spaced = JSON.stringify(JSON.parse(body), null, 2);
  assert.equal(
      midtrans.verifyNotification(spaced, timestamp, signature, publicKey),
      true);
});

test("tampered, unsigned or wrongly keyed notifications are rejected", () => {
  const signature = sign(midtrans.notificationStringToSign(body, timestamp));
  const tampered = body.replace("15000", "1000");
  assert.equal(
      midtrans.verifyNotification(tampered, timestamp, signature, publicKey),
      false);
  assert.equal(midtrans.verifyNotification(
      body, "2026-12-19T23:00:01+07:00", signature, publicKey), false);
  assert.equal(midtrans.verifyNotification(body, timestamp, "", publicKey),
      false);
  assert.equal(midtrans.verifyNotification(body, timestamp, "junk", publicKey),
      false);
  assert.equal(midtrans.verifyNotification(body, timestamp, signature, ""),
      false);
  assert.equal(midtrans.verifyNotification("not json", timestamp, signature,
      publicKey), false);
});

test("access-token signature verifies against our public key", () => {
  const signature = midtrans.signToken("client1", timestamp, privateKey);
  assert.equal(crypto.createVerify("RSA-SHA256")
      .update(`client1|${timestamp}`).verify(publicKey, signature, "base64"),
  true);
});

test("transaction signature is the documented HMAC-SHA512", () => {
  const args = {method: "POST", path: "/v1.0/qr/qr-mpm-generate",
    token: "tok", body: "{\"a\":1}", timestamp, secret: "s3cret"};
  const hash = crypto.createHash("sha256").update(args.body).digest("hex");
  const expected = crypto.createHmac("sha512", "s3cret").update(
      `POST:/v1.0/qr/qr-mpm-generate:tok:${hash}:${timestamp}`)
      .digest("base64");
  assert.equal(midtrans.signTransaction(args), expected);
});

test("timestamps are Jakarta ISO-8601", () => {
  assert.equal(midtrans.isoJakarta(new Date("2026-12-19T16:05:30.123Z")),
      "2026-12-19T23:05:30+07:00");
});
