// Dependencies
const {onRequest} = require("firebase-functions/https");
const {FieldValue} = require("firebase-admin/firestore");
const {db} = require("./firebase");

// 80% of gross revenue (everything players have paid) is given to people in
// need. The other 20% is for maintenance and the R&D reserve.
const SHARE_PERCENT = 80;
const DEFAULT_NAME = "Anonymous";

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
  };
};

// A player name is 1 to 20 letters, digits, spaces, dots, dashes or
// underscores (what a joystick keyboard can type). Missing means Anonymous.
const isValidName = (name) => {
  return name === undefined || (typeof(name) === "string" &&
    /^[A-Za-z0-9 ._-]{1,20}$/.test(name.trim()));
};
const cleanName = (name) => {
  return name === undefined ?
    DEFAULT_NAME : name.trim().replace(/ +/g, " ");
};

// "Neo Max" and "neo  max" are the same payer: the key is the name in
// lowercase, with every run of other characters turned into "_".
const getNameKey = (name) => {
  return name.toLowerCase().replace(/[^a-z0-9]+/g, "_");
};

// Count one payment. Call it inside the transaction that marks the order
// paid, so every payment is counted exactly once.
const recordPayment = (transaction, order) => {
  const name = order.payer_name || DEFAULT_NAME;
  const key = getNameKey(name);
  const week = getLabels().week;
  const amount = FieldValue.increment(order.amount);

  transaction.set(db.collection("stats").doc("totals"),
      {gross_paid: amount}, {merge: true});
  transaction.set(db.collection("payers").doc(key),
      {name: name, total_paid: amount}, {merge: true});
  transaction.set(db.collection("payer_weeks").doc(week + "_" + key),
      {name: name, week: week, total_paid: amount}, {merge: true});
};

// The counter: 80% of gross revenue, in whole rupiah (rounded down)
exports.getSharedTotal = onRequest(
    {maxInstances: 5},
    async (request, response) => {
      try {
        const snap = await db.collection("stats").doc("totals").get();
        const gross = snap.exists ? snap.data().gross_paid : 0;

        response.json({
          shared: Math.floor(gross * SHARE_PERCENT / 100),
        });
      } catch (error) {
        console.error(error);
        response.status(500).json({error: "INTERNAL SERVER ERROR"});
      }
    });

// Who has paid the most: the top 10 of all time, and this week's top payer
// (one name, or null if nobody has paid this week).
exports.getTopPayers = onRequest(
    {maxInstances: 5},
    async (request, response) => {
      try {
        const allTime = await db.collection("payers")
            .orderBy("total_paid", "desc").limit(10).get();
        const thisWeek = await db.collection("payer_weeks")
            .where("week", "==", getLabels().week)
            .orderBy("total_paid", "desc").limit(1).get();

        response.json({
          all_time: allTime.docs.map((doc, index) => {
            return {
              rank: index + 1,
              name: doc.data().name,
              total_paid: doc.data().total_paid,
            };
          }),
          this_week: thisWeek.empty ? null : {
            name: thisWeek.docs[0].data().name,
            total_paid: thisWeek.docs[0].data().total_paid,
          },
        });
      } catch (error) {
        console.error(error);
        response.status(500).json({error: "INTERNAL SERVER ERROR"});
      }
    });

module.exports = {...module.exports, getLabels, isValidName, cleanName,
  recordPayment};
