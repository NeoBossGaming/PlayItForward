// Unit tests for the Midtrans helpers. No emulator or network needed:
//   node --test test/midtrans.test.js
const test = require("node:test");
const assert = require("node:assert/strict");
const crypto = require("node:crypto");
const midtrans = require("../midtrans");

const KEY = "SB-Mid-server-test";
const signed = (fields) => {
  const body = {order_id: "o1", status_code: "200", gross_amount: "15000.00",
    transaction_status: "settlement", ...fields};
  body.signature_key = crypto.createHash("sha512").update(
      `${body.order_id}${body.status_code}${body.gross_amount}${KEY}`)
      .digest("hex");
  return body;
};

test("a notification signed with the server key verifies", () => {
  assert.equal(midtrans.verifyNotification(signed({}), KEY), true);
});

test("tampered, unsigned or wrongly keyed notifications are rejected", () => {
  const body = signed({});
  assert.equal(
      midtrans.verifyNotification({...body, gross_amount: "1000.00"}, KEY),
      false);
  assert.equal(midtrans.verifyNotification({...body, order_id: "o2"}, KEY),
      false);
  assert.equal(midtrans.verifyNotification({...body, signature_key: "x"}, KEY),
      false);
  assert.equal(midtrans.verifyNotification({...body, signature_key: 5}, KEY),
      false);
  assert.equal(midtrans.verifyNotification(body, "other-key"), false);
  assert.equal(midtrans.verifyNotification(body, ""), false);
  assert.equal(midtrans.verifyNotification(null, KEY), false);
});

test("the signed gross_amount is read as written, not as a number", () => {
  const body = signed({});
  // 15000.00 parsed as a JSON number would read 15000 and break the signature
  const raw = JSON.stringify(body);
  const numeric = {...body, gross_amount: 15000};
  assert.equal(midtrans.verifyNotification(numeric, KEY, raw), true);
  assert.equal(midtrans.verifyNotification(numeric, KEY, ""), true);
});

test("the reason a notification was rejected is reported", () => {
  assert.match(midtrans.checkNotification({}, KEY, "").reason, /signature_key/);
  assert.match(midtrans.checkNotification(signed({}), "", "").reason,
      /server key/);
  assert.match(midtrans.checkNotification(
      {...signed({}), order_id: "other"}, KEY, "").reason, /does not match/);
});

test("a pasted key with spaces or quotes is cleaned", () => {
  process.env.MIDTRANS_SERVER_KEY = " \"SB-Mid-server-x\" ";
  assert.equal(midtrans.getConfig().serverKey, "SB-Mid-server-x");
  delete process.env.MIDTRANS_SERVER_KEY;
});
