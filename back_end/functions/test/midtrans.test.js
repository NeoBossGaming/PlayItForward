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
