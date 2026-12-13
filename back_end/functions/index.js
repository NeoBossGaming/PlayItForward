// Import functions. We are using the CJS (Common JS) method.

// Library to set settings globaly
const {setGlobalOptions} = require("firebase-functions");
// Library for functions that run on command (APIs)
const {onRequest} = require("firebase-functions/https");

// Library to run this app as an admin to bypass rules
const {initializeApp} = require("firebase-admin/app");
// Library for accessing Firestore
const {getFirestore, FieldValue} = require("firebase-admin/firestore");

initializeApp(); // Run this app
const db = getFirestore(); // Get the database

// const logger = require("firebase-functions/logger");

// Maximum instances that can run per function.
// An instance can handle multiple requests
setGlobalOptions({maxInstances: 10});

const MINIMUM_PAYMENT = 15000; // Minimum payment/session: Rp 15k
const STATUS = {
  PEND: "pending",
  PAID: "paid",
  CONSUMED: "consumed",
  EXPIRED: "expired",
  FAILED: "failed",
};

// Function for creating a order
exports.createOrder = onRequest(
    {maxInstances: 5},
    async (request, response) => {
      const orderId = crypto.randomUUID();
      const machineId = request.body.machine_id;
      const payAmount = request.body.amount;

      // Minimum payment checker
      if (!Number.isInteger(payAmount) || payAmount < MINIMUM_PAYMENT) {
        response.status(400).json({
          error: "PAYMENT ERROR: INVALID TYPE OR AMOUNT"},
        );
        return;
      }

      if (typeof(machineId) !== "string" || machineId === "") {
        response.status(400).json({
          error: "MACHINE ERROR: INVALID MACHINE ID"},
        );
        return;
      }

      // Add order to firestore
      await db.collection("orders").doc(orderId).set({
        machine_id: machineId,
        amount: payAmount,
        status: STATUS.PEND,
        createdAt: FieldValue.serverTimestamp(),
      });

      response.json({
        order_id: orderId,
        machine_id: machineId,
        amount: payAmount,
        qr: "QR_CODE_PLACEHOLDER",
        status: STATUS.PEND,
      });
    });

exports.checkOrder = onRequest(
    {maxInstances: 5},
    async (request, response) => {
      const orderId = request.body.order_id;

      // orderID validation
      if (typeof(orderId) !== "string" || orderId === "") {
        response.status(400).json({
          error: "INVALID ORDER ID",
        });
        return;
      }

      // Retrieve order data from firestore based on id
      const snap = await db.collection("orders").doc(orderId).get();

      if (snap.exists) {
        response.json({
          order_id: orderId,
          status: snap.data().status,
        });
        return;
      }
      response.status(404).json(({
        error: "ORDERID NOT FOUND",
      }));
    });

// DEV ONLY: DELETE BEFORE DEPLOY
exports.markPaid = onRequest(
    {maxInstances: 2},
    async (request, response) => {
      try {
        const orderId = request.body.order_id;

        // Admin check: environment emulator?
        if (process.env.FUNCTIONS_EMULATOR !== "true") {
          response.status(403).json({
            error: "FORBIDDEN REQUEST: NOT RUN BY EMULATOR",
          });
          return;
        }

        // Error Check 1#: Valid request?
        if (typeof(orderId) !== "string" || orderId === "") {
          response.status(400).json({
            error: "REQUEST ERROR: INVALID ORDER ID FORMAT",
          });
          return;
        }

        // If order_id valid, retrieve information from that ID
        const snap = await db.collection("orders").doc(orderId).get();

        // Error Check 2#: Does order exist?
        if (!snap.exists) {
          response.status(404).json({
            error: "REQUEST ERROR: ORDER ID DOES NOT EXISTS",
          });
          return;
        }

        // Error Check 3#: Is status not pending?
        if (snap.data().status !== STATUS.PEND) {
          response.status(409).json({
            error: "STATUS ERROR: ORDER MUST BE PENDING",
          });
          return;
        }

        // If all errors pass, then we set the payment to paid
        await db.collection("orders").doc(orderId).update({
          status: STATUS.PAID,
        });

        response.json({
          order_id: orderId,
          status: STATUS.PAID,
        });
      } catch (error) {
        console.error(error);
        response.status(500).json({
          error: "INTERNAL SERVER ERROR",
        });
      }
    },
);
