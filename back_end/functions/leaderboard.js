// Dependencies
const {onRequest} = require("firebase-functions/https");
const {FieldValue} = require("firebase-admin/firestore");
const {db} = require("./firebase");
const {getLabels} = require("./giving");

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
const ADVENTURES = {
  sleepy_sun: ["wind_leaf", "acorn_storm", "hush_meadow", "riverstrike"],
};
const MAX_RAW_SCORE = 100000000;

// Which score field holds the label for each ranking period
const PERIODS = {
  daily: "day",
  weekly: "week",
  monthly: "month",
};

// Start a play session. Uses one run of a paid order. An order buys one or
// more runs (runs_total); it stays paid until its last run is used, then
// becomes consumed.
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
        if (!ADVENTURES[adventureId].includes(gameId)) {
          response.status(400).json({error: "INVALID GAME ID"});
          return;
        }

        const sessionId = crypto.randomUUID();
        const orderRef = db.collection("orders").doc(orderId);
        let runsLeft = 0;

        // A transaction makes the read and the writes happen together,
        // so one run can never start two sessions.
        const error = await db.runTransaction(async (transaction) => {
          const snap = await transaction.get(orderRef);

          if (!snap.exists) {
            return {code: 404, message: "ORDER ID NOT FOUND"};
          }
          if (snap.data().machine_id !== machineId) {
            return {code: 403, message: "MACHINE DOES NOT MATCH ORDER"};
          }
          const order = snap.data();
          if (order.status === ORDER_STATUS.CONSUMED) {
            return {code: 409, message: "NO RUNS LEFT"};
          }
          if (order.status !== ORDER_STATUS.PAID) {
            return {code: 409, message: "ORDER MUST BE PAID"};
          }

          // Orders made before multi-run orders have no run fields: 1 run
          const runsTotal = order.runs_total || 1;
          const runNumber = (order.runs_used || 0) + 1;
          runsLeft = runsTotal - runNumber;
          transaction.update(orderRef, {
            runs_used: runNumber,
            status: runsLeft === 0 ? ORDER_STATUS.CONSUMED :
              ORDER_STATUS.PAID,
          });
          transaction.set(db.collection("sessions").doc(sessionId), {
            order_id: orderId,
            run_number: runNumber,
            machine_id: machineId,
            adventure_id: adventureId,
            game_id: gameId,
            player_name: order.payer_name,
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
          runs_left: runsLeft,
        });
      } catch (error) {
        console.error(error);
        response.status(500).json({error: "INTERNAL SERVER ERROR"});
      }
    });

// Submit the score of a session. Only one score per session.
// The name on the board is the name the player typed when paying.
exports.submitScore = onRequest(
    {maxInstances: 5},
    async (request, response) => {
      try {
        const sessionId = request.body.session_id;
        const rawScore = request.body.raw_score;

        if (typeof(sessionId) !== "string" || sessionId === "") {
          response.status(400).json({error: "INVALID SESSION ID"});
          return;
        }
        if (!Number.isInteger(rawScore) || rawScore < 0 ||
            rawScore > MAX_RAW_SCORE) {
          response.status(400).json({error: "INVALID RAW SCORE"});
          return;
        }

        const sessionRef = db.collection("sessions").doc(sessionId);

        const error = await db.runTransaction(async (transaction) => {
          const snap = await transaction.get(sessionRef);

          if (!snap.exists) {
            return {code: 404, message: "SESSION ID NOT FOUND"};
          }
          const session = snap.data();
          if (session.status !== SESSION_STATUS.PLAYING) {
            return {code: 409, message: "SESSION ALREADY SUBMITTED"};
          }

          transaction.set(db.collection("scores").doc(sessionId), {
            adventure_id: session.adventure_id,
            game_id: session.game_id,
            machine_id: session.machine_id,
            player_name: session.player_name,
            raw_score: rawScore,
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

        response.json({session_id: sessionId, raw_score: rawScore});
      } catch (error) {
        console.error(error);
        response.status(500).json({error: "INTERNAL SERVER ERROR"});
      }
    });

// Read the ranking of one minigame, highest raw score first.
// period is daily, weekly, monthly (default) or all_time.
// limit is the most entries returned (default 10, at most 50).
exports.getLeaderboard = onRequest(
    {maxInstances: 5},
    async (request, response) => {
      try {
        const adventureId = request.body.adventure_id;
        const gameId = request.body.game_id;
        const period = request.body.period || "monthly";
        const limit = request.body.limit || 10;

        if (!ADVENTURES[adventureId]) {
          response.status(400).json({error: "INVALID ADVENTURE ID"});
          return;
        }
        if (!ADVENTURES[adventureId].includes(gameId)) {
          response.status(400).json({error: "INVALID GAME ID"});
          return;
        }
        if (period !== "all_time" && !PERIODS[period]) {
          response.status(400).json({error: "INVALID PERIOD"});
          return;
        }
        if (!Number.isInteger(limit) || limit < 1 || limit > 50) {
          response.status(400).json({error: "INVALID LIMIT"});
          return;
        }

        let query = db.collection("scores")
            .where("adventure_id", "==", adventureId)
            .where("game_id", "==", gameId);
        if (period !== "all_time") {
          const field = PERIODS[period];
          query = query.where(field, "==", getLabels()[field]);
        }
        const snap = await query.orderBy("raw_score", "desc")
            .limit(limit).get();

        const entries = snap.docs.map((doc, index) => {
          return {
            rank: index + 1,
            player_name: doc.data().player_name,
            raw_score: doc.data().raw_score,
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
