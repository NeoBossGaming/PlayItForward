// Import functions. We are using the CJS (Common JS) method.
const {setGlobalOptions} = require("firebase-functions"); // Library to set settings globaly
const {onRequest} = require("firebase-functions/https"); // Library for functions that run on command (APIs)

const {initializeApp} = require("firebase-admin/app"); // Library to run this app as an admin to bypass rules
const {getFirestore, FieldValue} = require("firebase-admin/firestore"); // Library for accessing Firestore

initializeApp(); // Run this app
const db = getFirestore(); // Get the database

// const logger = require("firebase-functions/logger");

// Maximum instances that can run per function. An instance can handle multiple requests
setGlobalOptions({maxInstances: 10}); 

const MINIMUM_PAYMENT = 15000; // Minimum payment/session: Rp 15k

exports.createOrder = onRequest({maxInstances: 5}, async (request, response) => { // Function for creating a order
  const orderId = crypto.randomUUID();
  const machineId = request.body.machine_id;
  const payAmount = request.body.amount;

  if (!Number.isInteger(payAmount) || payAmount < MINIMUM_PAYMENT) { // Minimum payment checker
    response.status(400).json({error: "PAYMENT ERROR: INVALID TYPE OR AMOUNT"});
    return;
  }

  if (typeof(machineId) != String || machineId === "")
  {
    response.status(400).json({error: "MACHINE ERROR: INVALID MACHINE ID"});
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
