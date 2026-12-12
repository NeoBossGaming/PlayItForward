const {onRequest} = require("firebase-functions/https");

// For cost control, you can set the maximum number of containers that can be
// running at the same time. This helps mitigate the impact of unexpected
// traffic spikes by instead downgrading performance. This limit is a
// per-function limit. You can override the limit for each function using the
// `maxInstances` option in the function's options, e.g.
// `onRequest({ maxInstances: 5 }, (req, res) => { ... })`.
// NOTE: setGlobalOptions does not apply to functions using the v1 API. V1
// functions should each use functions.runWith({ maxInstances: 10 }) instead.
// In the v1 API, each function can only serve one request per container, so
// this will be the maximum concurrent request count.
setGlobalOptions({ maxInstances: 10 });
onRequest({maxInstances: 5});

// Create and deploy your first functions
// https://firebase.google.com/docs/functions/get-started

exports.createOrder = onRequest((request, response) => {
  const orderId = request.params[0];
  const machineId = request.params[1];
  const payAmount = request.params[2];
  // Code of QRIS generation
  response.send('QRCODE PLACEHOLDER')
});