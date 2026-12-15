const {setGlobalOptions} = require("firebase-functions");
setGlobalOptions({maxInstances: 10});

const orders = require("./orders");
const leaderboard = require("./leaderboard");

exports.createOrder = orders.createOrder;
exports.checkOrder = orders.checkOrder;
exports.markPaid = orders.markPaid;
exports.startSession = leaderboard.startSession;
exports.submitScore = leaderboard.submitScore;
exports.getLeaderboard = leaderboard.getLeaderboard;
