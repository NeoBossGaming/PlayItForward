// Emulator tests. Run from back_end/ with: npm test
// (it starts the functions and Firestore emulators, then runs this file).
const test = require("node:test");
const assert = require("node:assert/strict");
const {initializeApp} = require("firebase-admin/app");
const {getFirestore, Timestamp} = require("firebase-admin/firestore");

const PROJECT = "playitforward-e61ce";
const BASE = `http://127.0.0.1:5001/${PROJECT}/us-central1`;
process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080";
initializeApp({projectId: PROJECT});
const db = getFirestore();

const call = async (name, body) => {
  const res = await fetch(`${BASE}/${name}`, {
    method: "POST",
    headers: {"Content-Type": "application/json"},
    body: JSON.stringify(body),
  });
  return {status: res.status, body: await res.json()};
};

const create = (fields) => call("createOrder",
    {machine_id: "m1", amount: 15000, ...fields});

test("createOrder: tiers give their runs", async () => {
  for (const [amount, runs] of [[15000, 1], [25000, 2], [35000, 3]]) {
    const res = await create({amount});
    assert.equal(res.status, 200);
    assert.equal(res.body.runs, runs);
    assert.equal(res.body.seconds_left, 120);
  }
});

test("createOrder: custom amounts and runs", async () => {
  assert.equal((await create({amount: 55000})).body.runs, 1);
  assert.equal((await create({amount: 55000, runs: 4})).body.runs, 4);
  assert.equal((await create({amount: 55000, runs: 5})).status, 400);
  assert.equal((await create({amount: 20000, runs: 1})).status, 200);
  assert.equal((await create({amount: 20000, runs: 2})).status, 400);
  // floor: never fewer runs than the highest tier reached
  assert.equal((await create({amount: 30000, runs: 2})).status, 200);
  assert.equal((await create({amount: 30000, runs: 3})).status, 400);
  assert.equal((await create({amount: 45000, runs: 3})).status, 200);
  assert.equal((await create({amount: 45000, runs: 4})).status, 400);
  assert.equal((await create({runs: 0})).status, 400);
  assert.equal((await create({runs: 1.5})).status, 400);
});

test("createOrder: amount limits and steps", async () => {
  assert.equal((await create({amount: 14000})).status, 400);
  assert.equal((await create({amount: 15500})).status, 400);
  assert.equal((await create({amount: 501000})).status, 400);
  assert.equal((await create({amount: 500000, runs: 48})).status, 200);
  assert.equal((await create({amount: 500000, runs: 49})).status, 400);
});

test("createOrder: rude names are blocked, normal ones pass", async () => {
  const blocked = ["fuck", "Sh1t", "a.n.j.i.n.g", "k o n t o l", "B4BI",
    "fuuuuck", "x_asu_x", "4nj1ng"];
  for (const name of blocked) {
    const res = await create({payer_name: name});
    assert.equal(res.status, 400, name);
    assert.equal(res.body.error, "NAME NOT ALLOWED", name);
  }
  for (const name of ["Neo", "Pasuruan", "Classic", "Budi 99", "Assassin",
    "Scunthorpe", "Sasuke"]) {
    assert.equal((await create({payer_name: name})).status, 200, name);
  }
  assert.equal((await create({})).body.payer_name, "Anonymous");
});

test("checkOrder, extendOrder, cancelOrder", async () => {
  const {order_id: id} = (await create({})).body;
  const check = await call("checkOrder", {order_id: id});
  assert.equal(check.body.status, "pending");
  assert.equal(check.body.extensions_left, 3);
  assert.ok(check.body.seconds_left > 110);

  const ext = await call("extendOrder", {order_id: id});
  assert.equal(ext.status, 200);
  assert.equal(ext.body.extensions_left, 2);
  assert.ok(ext.body.seconds_left > 170);
  await call("extendOrder", {order_id: id});
  await call("extendOrder", {order_id: id});
  const fourth = await call("extendOrder", {order_id: id});
  assert.equal(fourth.status, 409);
  assert.equal(fourth.body.error, "EXTENSION LIMIT REACHED");

  assert.equal((await call("cancelOrder", {order_id: id})).status, 200);
  assert.equal(
      (await call("checkOrder", {order_id: id})).body.status, "cancelled");
  assert.equal((await call("cancelOrder", {order_id: id})).status, 409);
  assert.equal((await call("extendOrder", {order_id: id})).status, 409);
  assert.equal((await call("markPaid", {order_id: id})).status, 409);
  assert.equal((await call("cancelOrder", {order_id: "nope"})).status, 404);
});

test("an overdue order expires and cannot be paid or extended", async () => {
  const {order_id: id} = (await create({})).body;
  await db.collection("orders").doc(id).update(
      {expires_at: Timestamp.fromMillis(Date.now() - 1000)});
  const late = await call("markPaid", {order_id: id});
  assert.equal(late.status, 409);
  assert.match(late.body.error, /EXPIRED/);
  const check = await call("checkOrder", {order_id: id});
  assert.equal(check.body.status, "expired");
  assert.equal(check.body.seconds_left, 0);
  assert.equal((await call("extendOrder", {order_id: id})).status, 409);

  // checkOrder alone also expires an overdue order
  const second = (await create({})).body.order_id;
  await db.collection("orders").doc(second).update(
      {expires_at: Timestamp.fromMillis(Date.now() - 1000)});
  assert.equal((await call("checkOrder", {order_id: second})).body.status,
      "expired");
});

test("a 3-run order starts 3 sessions, then no more", async () => {
  const {order_id: id} = (await create({amount: 35000})).body;
  const start = (gameId = "wind_leaf") => call("startSession", {
    order_id: id, machine_id: "m1", adventure_id: "sleepy_sun",
    game_id: gameId,
  });

  assert.equal((await start()).status, 409); // not paid yet
  assert.equal((await call("markPaid", {order_id: id})).status, 200);

  const first = await start();
  assert.equal(first.status, 200);
  assert.equal(first.body.runs_left, 2);
  assert.equal((await call("checkOrder", {order_id: id})).body.status, "paid");
  assert.equal((await start("riverstrike")).body.runs_left, 1);
  const third = await start();
  assert.equal(third.body.runs_left, 0);

  const check = await call("checkOrder", {order_id: id});
  assert.equal(check.body.status, "consumed");
  assert.equal(check.body.runs_left, 0);
  const fourth = await start();
  assert.equal(fourth.status, 409);
  assert.equal(fourth.body.error, "NO RUNS LEFT");

  const sessions = await db.collection("sessions")
      .where("order_id", "==", id).get();
  assert.deepEqual(sessions.docs.map((d) => d.data().run_number).sort(),
      [1, 2, 3]);
});

test("a payment is counted once however many runs it buys", async () => {
  const before = await db.collection("stats").doc("totals").get();
  const start = before.exists ? before.data().gross_paid : 0;
  const {order_id: id} = (await create({amount: 25000})).body;
  await call("markPaid", {order_id: id});
  await call("markPaid", {order_id: id});
  const after = await db.collection("stats").doc("totals").get();
  assert.equal(after.data().gross_paid - start, 25000);
});

test("concurrent startSession cannot use more runs than bought", async () => {
  const {order_id: id} = (await create({amount: 25000})).body;
  await call("markPaid", {order_id: id});
  const results = await Promise.all([1, 2, 3, 4].map(() =>
    call("startSession", {order_id: id, machine_id: "m1",
      adventure_id: "sleepy_sun", game_id: "acorn_storm"})));
  assert.equal(results.filter((r) => r.status === 200).length, 2);
});
