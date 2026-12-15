// Leaderboard: play sessions and scores.
//
// A score is accepted only for a session the server started from a paid
// order and timed itself. The cabinet is untrusted: it reports survival time
// and a raw score, and the server recomputes the normalised score.
const {onRequest} = require("firebase-functions/https");
const {FieldValue} = require("firebase-admin/firestore");
const {db} = require("./firebase");
const {STATUS: ORDER_STATUS} = require("./orders");

const SESSION_STATUS = {
  PLAYING: "playing",
  SUBMITTED: "submitted",
};

// Server-side copy of each minigame's PAR_SECONDS (see the game's .gd file).
// maxSeconds and maxScorePerSecond are plausibility ceilings; the score rate
// is a generous placeholder that must be tuned against real play.
const GAMES = {
  wind_leaf: {parSeconds: 150, maxSeconds: 1800, maxScorePerSecond: 300},
  acorn_storm: {parSeconds: 75, maxSeconds: 1800, maxScorePerSecond: 300},
  hush_meadow: {parSeconds: 75, maxSeconds: 1800, maxScorePerSecond: 300},
  riverstrike: {parSeconds: 110, maxSeconds: 1800, maxScorePerSecond: 300},
};

// Allowed gap between claimed survival and server-measured elapsed time
// (network delay, countdown before play).
const GRACE_MS = 15000;
const MAX_RAW_SCORE = 10000000;
const JAKARTA_OFFSET_MS = 7 * 60 * 60 * 1000;
const PERIOD_FIELD = {
  daily: "day_key",
  weekly: "week_key",
  monthly: "month_key",
  yearly: "year_key",
};
const DEFAULT_PERIOD = "monthly";
const DEFAULT_LIMIT = 10;
const MAX_LIMIT = 50;

const pad = (n) => String(n).padStart(2, "0");

/**
 * Period keys in Asia/Jakarta time, so "today" matches the cabinets' day.
 * Weeks follow ISO 8601 (Monday start).
 * @param {Date} date moment to key
 * @return {Object} day_key, week_key, month_key, year_key
 */
function periodKeys(date) {
  const d = new Date(date.getTime() + JAKARTA_OFFSET_MS);
  const year = d.getUTCFullYear();
  const month = d.getUTCMonth() + 1;
  const day = d.getUTCDate();
  const thursday = new Date(Date.UTC(year, month - 1, day));
  thursday.setUTCDate(
      thursday.getUTCDate() + 4 - (thursday.getUTCDay() || 7));
  const isoYear = thursday.getUTCFullYear();
  const yearStart = Date.UTC(isoYear, 0, 1);
  const week = Math.ceil(((thursday - yearStart) / 86400000 + 1) / 7);
  return {
    day_key: `${year}-${pad(month)}-${pad(day)}`,
    week_key: `${isoYear}-W${pad(week)}`,
    month_key: `${year}-${pad(month)}`,
    year_key: String(year),
  };
}

/**
 * Same formula as MiniGame.normalised_from_duration in the Godot project.
 * @param {number} seconds survival time
 * @param {number} parSeconds the game's par time
 * @return {number} integer from 0 to 1000
 */
function normalisedFromDuration(seconds, parSeconds) {
  const value = 1000 * (1 - Math.exp(-Math.LN2 * seconds / parSeconds));
  return Math.min(1000, Math.max(0, Math.floor(value)));
}

/** Fail with an HTTP status, including inside a transaction. */
class HttpError extends Error {
  /**
   * @param {number} status HTTP status code
   * @param {string} message error text sent to the client
   */
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

/**
 * Send an HttpError as its status, anything else as a 500.
 * @param {Error} error what was thrown
 * @param {Object} response the HTTP response
 */
function handleError(error, response) {
  if (error instanceof HttpError) {
    response.status(error.status).json({error: error.message});
    return;
  }
  console.error(error);
  response.status(500).json({error: "INTERNAL SERVER ERROR"});
}

const isNonEmptyString = (v) => typeof(v) === "string" && v !== "";

// Start a play session from a paid order. The order becomes consumed in the
// same transaction, so one payment can never start two sessions.
exports.startSession = onRequest(
    {maxInstances: 5},
    async (request, response) => {
      try {
        const {order_id: orderId, machine_id: machineId,
          game_id: gameId} = request.body;

        if (!isNonEmptyString(orderId)) {
          response.status(400).json({error: "INVALID ORDER ID"});
          return;
        }
        if (!isNonEmptyString(machineId)) {
          response.status(400).json({error: "INVALID MACHINE ID"});
          return;
        }
        if (typeof(gameId) !== "string" || !GAMES[gameId]) {
          response.status(400).json({error: "INVALID GAME ID"});
          return;
        }

        const sessionId = crypto.randomUUID();
        const orderRef = db.collection("orders").doc(orderId);
        const sessionRef = db.collection("sessions").doc(sessionId);

        await db.runTransaction(async (tx) => {
          const snap = await tx.get(orderRef);
          if (!snap.exists) {
            throw new HttpError(404, "ORDER ID NOT FOUND");
          }
          const order = snap.data();
          if (order.machine_id !== machineId) {
            throw new HttpError(403, "FORBIDDEN: MACHINE MISMATCH");
          }
          if (order.status !== ORDER_STATUS.PAID) {
            throw new HttpError(409, "STATUS ERROR: ORDER MUST BE PAID");
          }
          tx.update(orderRef, {status: ORDER_STATUS.CONSUMED});
          tx.set(sessionRef, {
            order_id: orderId,
            machine_id: machineId,
            game_id: gameId,
            status: SESSION_STATUS.PLAYING,
            startedAt: FieldValue.serverTimestamp(),
          });
        });

        response.json({
          session_id: sessionId,
          game_id: gameId,
          status: SESSION_STATUS.PLAYING,
        });
      } catch (error) {
        handleError(error, response);
      }
    });

// Submit the result of a session. One score per session, ever.
exports.submitScore = onRequest(
    {maxInstances: 5},
    async (request, response) => {
      try {
        const {session_id: sessionId, survival_ms: survivalMs,
          raw_score: rawScore} = request.body;
        let initials = request.body.initials;

        if (!isNonEmptyString(sessionId)) {
          response.status(400).json({error: "INVALID SESSION ID"});
          return;
        }
        if (!Number.isInteger(survivalMs) || survivalMs < 0) {
          response.status(400).json({error: "INVALID SURVIVAL TIME"});
          return;
        }
        if (!Number.isInteger(rawScore) || rawScore < 0 ||
            rawScore > MAX_RAW_SCORE) {
          response.status(400).json({error: "INVALID RAW SCORE"});
          return;
        }
        if (initials === undefined || initials === null) {
          initials = "???";
        } else if (typeof(initials) !== "string" ||
            !/^[A-Z]{3}$/.test(initials)) {
          response.status(400).json({error: "INVALID INITIALS"});
          return;
        }

        const sessionRef = db.collection("sessions").doc(sessionId);
        const scoreRef = db.collection("scores").doc(sessionId);
        const now = new Date();
        let result;

        await db.runTransaction(async (tx) => {
          const snap = await tx.get(sessionRef);
          if (!snap.exists) {
            throw new HttpError(404, "SESSION ID NOT FOUND");
          }
          const session = snap.data();
          if (session.status !== SESSION_STATUS.PLAYING) {
            throw new HttpError(409, "STATUS ERROR: SESSION NOT PLAYING");
          }
          const game = GAMES[session.game_id];
          const elapsedMs = now.getTime() - session.startedAt.toMillis();

          if (survivalMs > elapsedMs + GRACE_MS) {
            throw new HttpError(422, "IMPLAUSIBLE: LONGER THAN SESSION");
          }
          if (survivalMs > game.maxSeconds * 1000) {
            throw new HttpError(422, "IMPLAUSIBLE: SURVIVAL TOO LONG");
          }
          if (rawScore > game.maxScorePerSecond * (survivalMs / 1000 + 1)) {
            throw new HttpError(422, "IMPLAUSIBLE: SCORE TOO HIGH");
          }

          const normalised = normalisedFromDuration(
              survivalMs / 1000, game.parSeconds);
          const entry = {
            game_id: session.game_id,
            machine_id: session.machine_id,
            initials,
            survival_ms: survivalMs,
            raw_score: rawScore,
            normalised,
            createdAt: FieldValue.serverTimestamp(),
            ...periodKeys(now),
          };
          tx.set(scoreRef, entry);
          tx.update(sessionRef, {
            status: SESSION_STATUS.SUBMITTED,
            submittedAt: FieldValue.serverTimestamp(),
          });
          result = {game_id: session.game_id, normalised, initials};
        });

        response.json({session_id: sessionId, ...result});
      } catch (error) {
        handleError(error, response);
      }
    });

// Read a ranking. game_id omitted (or "global") ranks all games together by
// normalised score; period is daily, weekly, monthly (default), yearly or
// global (all time).
exports.getLeaderboard = onRequest(
    {maxInstances: 5},
    async (request, response) => {
      try {
        const body = request.body || {};
        const gameId = body.game_id === undefined ? "global" : body.game_id;
        const period = body.period === undefined ?
          DEFAULT_PERIOD : body.period;
        const limit = body.limit === undefined ? DEFAULT_LIMIT : body.limit;

        if (gameId !== "global" &&
            (typeof(gameId) !== "string" || !GAMES[gameId])) {
          response.status(400).json({error: "INVALID GAME ID"});
          return;
        }
        if (period !== "global" && !PERIOD_FIELD[period]) {
          response.status(400).json({error: "INVALID PERIOD"});
          return;
        }
        if (!Number.isInteger(limit) || limit < 1 || limit > MAX_LIMIT) {
          response.status(400).json({error: "INVALID LIMIT"});
          return;
        }

        let query = db.collection("scores");
        if (gameId !== "global") {
          query = query.where("game_id", "==", gameId);
        }
        if (period !== "global") {
          const field = PERIOD_FIELD[period];
          query = query.where(field, "==", periodKeys(new Date())[field]);
        }
        const snap = await query.orderBy("normalised", "desc")
            .limit(limit).get();

        const entries = snap.docs.map((doc, i) => {
          const s = doc.data();
          return {
            rank: i + 1,
            game_id: s.game_id,
            initials: s.initials,
            normalised: s.normalised,
            survival_ms: s.survival_ms,
          };
        });
        response.json({game_id: gameId, period, entries});
      } catch (error) {
        handleError(error, response);
      }
    });

exports.periodKeys = periodKeys;
exports.normalisedFromDuration = normalisedFromDuration;
