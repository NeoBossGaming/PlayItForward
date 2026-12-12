// Import functions. We are using the CJS (Common JS) method.

// Library to set settings globaly
const {setGlobalOptions} = require("firebase-functions");
// Library for functions that run on command (APIs)
const {onRequest} = require("firebase-functions/https");

// Library to run this app as an admin to bypass rules
const {initializeApp} = require("firebase-admin/app");
// Library for accessing Firestore
const {getFirestore, FieldValue} = require("firebase-admin/firestore");

// const {logger} = require("firebase-functions/logger");

initializeApp(); // Run this app
const db = getFirestore(); // Get the database

// const logger = require("firebase-functions/logger");

// Maximum instances that can run per function.
// An instance can handle multiple requests
setGlobalOptions({maxInstances: 10});

const MINIMUM_PAYMENT = 15000; // Minimum payment/session: Rp 15k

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
        status: "pending",
        createdAt: FieldValue.serverTimestamp(),
      });

      response.json({
        order_id: orderId,
        machine_id: machineId,
        amount: payAmount,
        qr: "QR_CODE_PLACEHOLDER",
        status: "pending",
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
