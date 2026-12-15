// Dependencies
const {onRequest} = require("firebase-functions/https");
const {FieldValue} = require("firebase-admin/firestore");
const {db} = require("./firebase");

// Order statuses used here (the full list is STATUS in orders.js)
const ORDER_STATUS = {
  PAID: "paid",
  CONSUMED: "consumed",
};

const SESSION_STATUS = {
  PLAYING: "playing",
  SUBMITTED: "submitted",
};

// Each adventure (a Godot project) holds several games (its minigames).
// par = par time of the game in seconds (copied from PAR_SECONDS in the game).
// A run cannot last longer than MAX_SECONDS.
const ADVENTURES = {
  sleepy_sun: {
    wind_leaf: {par: 150},
    acorn_storm: {par: 75},
    hush_meadow: {par: 75},
    riverstrike: {par: 110},
  },
};
const MAX_SECONDS = 1800;
const MAX_SCORE_PER_SECOND = 300; // Placeholder: tune with real play
const GRACE_MS = 15000; // Allowed network delay

// Which score field holds the label for each ranking period
const PERIODS = {
  daily: "day",
  weekly: "week",
  monthly: "month",
  yearly: "year",
};

// Labels for "now" in Jakarta time (UTC+7), e.g. day "2026-12-15".
// The week label is the date of that week's Monday.
const getLabels = () => {
  const jakarta = new Date(Date.now() + 7 * 60 * 60 * 1000);
  const day = jakarta.toISOString().slice(0, 10);
  const sinceMonday = (jakarta.getUTCDay() + 6) % 7;
  const monday = new Date(jakarta.getTime() - sinceMonday * 86400000);
  return {
    day: day,
    week: monday.toISOString().slice(0, 10),
    month: day.slice(0, 7),
    year: day.slice(0, 4),
  };
};

// Same formula as the game: 500 at par, never reaches 1000
const getNormalised = (seconds, par) => {
  return Math.floor(1000 * (1 - Math.pow(2, -seconds / par)));
};

// Start a play session. Turns a paid order into a consumed one.
exports.startSession = onRequest(
    {maxInstances: 5},
    async (request, response) => {
      try {
        const orderId = request.body.order_id;
        const machineId = request.body.machine_id;
        const adventureId = request.body.adventure_id;
        const gameId = request.body.game_id;

        if (typeof(orderId) !== "string" || orderId === "") {
          response.status(400).json({error: "INVALID ORDER ID"});
          return;
        }
        if (typeof(machineId) !== "string" || machineId === "") {
          response.status(400).json({error: "INVALID MACHINE ID"});
          return;
        }
        if (!ADVENTURES[adventureId]) {
          response.status(400).json({error: "INVALID ADVENTURE ID"});
          return;
        }
        if (!ADVENTURES[adventureId][gameId]) {
          response.status(400).json({error: "INVALID GAME ID"});
          return;
        }

        const sessionId = crypto.randomUUID();
        const orderRef = db.collection("orders").doc(orderId);

        // A transaction makes the read and the writes happen together,
        // so one payment can never start two sessions.
        const error = await db.runTransaction(async (transaction) => {
          const snap = await transaction.get(orderRef);

          if (!snap.exists) {
            return {code: 404, message: "ORDER ID NOT FOUND"};
          }
          if (snap.data().machine_id !== machineId) {
            return {code: 403, message: "MACHINE DOES NOT MATCH ORDER"};
          }
          if (snap.data().status !== ORDER_STATUS.PAID) {
            return {code: 409, message: "ORDER MUST BE PAID"};
          }

          transaction.update(orderRef, {status: ORDER_STATUS.CONSUMED});
          transaction.set(db.collection("sessions").doc(sessionId), {
            order_id: orderId,
            machine_id: machineId,
            adventure_id: adventureId,
            game_id: gameId,
            status: SESSION_STATUS.PLAYING,
            startedAt: FieldValue.serverTimestamp(),
          });
          return null;
        });

        if (error) {
          response.status(error.code).json({error: error.message});
          return;
        }

        response.json({
          session_id: sessionId,
          adventure_id: adventureId,
          game_id: gameId,
          status: SESSION_STATUS.PLAYING,
        });
      } catch (error) {
        console.error(error);
        response.status(500).json({error: "INTERNAL SERVER ERROR"});
      }
    });

// Submit the score of a session. Only one score per session.
exports.submitScore = onRequest(
    {maxInstances: 5},
    async (request, response) => {
      try {
        const sessionId = request.body.session_id;
        const survivalMs = request.body.survival_ms;
        const rawScore = request.body.raw_score;
        const initials = request.body.initials || "???";

        if (typeof(sessionId) !== "string" || sessionId === "") {
          response.status(400).json({error: "INVALID SESSION ID"});
          return;
        }
        if (!Number.isInteger(survivalMs) || survivalMs < 0) {
          response.status(400).json({error: "INVALID SURVIVAL TIME"});
          return;
        }
        if (!Number.isInteger(rawScore) || rawScore < 0) {
          response.status(400).json({error: "INVALID RAW SCORE"});
          return;
        }
        if (!/^[A-Z]{3}$/.test(initials) && initials !== "???") {
          response.status(400).json({error: "INITIALS MUST BE 3 CAPITALS"});
          return;
        }

        const sessionRef = db.collection("sessions").doc(sessionId);
        let normalised = 0;

        const error = await db.runTransaction(async (transaction) => {
          const snap = await transaction.get(sessionRef);

          if (!snap.exists) {
            return {code: 404, message: "SESSION ID NOT FOUND"};
          }
          const session = snap.data();
          if (session.status !== SESSION_STATUS.PLAYING) {
            return {code: 409, message: "SESSION ALREADY SUBMITTED"};
          }

          // Cheat checks. The server's own clock decides what is possible.
          const elapsedMs = Date.now() - session.startedAt.toMillis();
          if (survivalMs > elapsedMs + GRACE_MS) {
            return {code: 422, message: "LONGER THAN THE SESSION"};
          }
          if (survivalMs > MAX_SECONDS * 1000) {
            return {code: 422, message: "SURVIVAL TIME TOO LONG"};
          }
          if (rawScore > MAX_SCORE_PER_SECOND * (survivalMs / 1000 + 1)) {
            return {code: 422, message: "SCORE TOO HIGH FOR TIME"};
          }

          // The server works out the score itself
          normalised = getNormalised(
              survivalMs / 1000,
              ADVENTURES[session.adventure_id][session.game_id].par);

          transaction.set(db.collection("scores").doc(sessionId), {
            adventure_id: session.adventure_id,
            game_id: session.game_id,
            machine_id: session.machine_id,
            initials: initials,
            survival_ms: survivalMs,
            raw_score: rawScore,
            normalised: normalised,
            createdAt: FieldValue.serverTimestamp(),
            ...getLabels(),
          });
          transaction.update(sessionRef, {
            status: SESSION_STATUS.SUBMITTED,
          });
          return null;
        });

        if (error) {
          response.status(error.code).json({error: error.message});
          return;
        }

        response.json({
          session_id: sessionId,
          normalised: normalised,
          initials: initials,
        });
      } catch (error) {
        console.error(error);
        response.status(500).json({error: "INTERNAL SERVER ERROR"});
      }
    });

// Read a ranking. adventure_id and game_id both default to "global":
//   neither given            all games of all adventures together
//   adventure_id only        every game of that adventure together
//   adventure_id + game_id   one minigame
// A game_id needs its adventure_id, since game ids belong to an adventure.
// period is daily, weekly, monthly (default), yearly or global (all time).
exports.getLeaderboard = onRequest(
    {maxInstances: 5},
    async (request, response) => {
      try {
        const adventureId = request.body.adventure_id || "global";
        const gameId = request.body.game_id || "global";
        const period = request.body.period || "monthly";
        const limit = request.body.limit || 10;

        if (adventureId !== "global" && !ADVENTURES[adventureId]) {
          response.status(400).json({error: "INVALID ADVENTURE ID"});
          return;
        }
        if (gameId !== "global" &&
            (adventureId === "global" || !ADVENTURES[adventureId][gameId])) {
          response.status(400).json({error: "INVALID GAME ID"});
          return;
        }
        if (period !== "global" && !PERIODS[period]) {
          response.status(400).json({error: "INVALID PERIOD"});
          return;
        }
        if (!Number.isInteger(limit) || limit < 1 || limit > 50) {
          response.status(400).json({error: "INVALID LIMIT"});
          return;
        }

        let query = db.collection("scores");
        if (adventureId !== "global") {
          query = query.where("adventure_id", "==", adventureId);
        }
        if (gameId !== "global") {
          query = query.where("game_id", "==", gameId);
        }
        if (period !== "global") {
          const field = PERIODS[period];
          query = query.where(field, "==", getLabels()[field]);
        }
        const snap = await query.orderBy("normalised", "desc")
            .limit(limit).get();

        const entries = snap.docs.map((doc, index) => {
          return {
            rank: index + 1,
            adventure_id: doc.data().adventure_id,
            game_id: doc.data().game_id,
            initials: doc.data().initials,
            normalised: doc.data().normalised,
            survival_ms: doc.data().survival_ms,
          };
        });

        response.json({
          adventure_id: adventureId,
          game_id: gameId,
          period: period,
          entries: entries,
        });
      } catch (error) {
        console.error(error);
        response.status(500).json({error: "INTERNAL SERVER ERROR"});
      }
    });
