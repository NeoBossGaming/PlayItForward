const {setGlobalOptions} = require("firebase-functions");
setGlobalOptions({maxInstances: 10});

const orders = require("./orders");
const leaderboard = require("./leaderboard");
const giving = require("./giving");

exports.createOrder = orders.createOrder;
exports.checkOrder = orders.checkOrder;
exports.cancelOrder = orders.cancelOrder;
exports.extendOrder = orders.extendOrder;
exports.markPaid = orders.markPaid;
exports.midtransNotify = orders.midtransNotify;

exports.startSession = leaderboard.startSession;
exports.submitScore = leaderboard.submitScore;
exports.getLeaderboard = leaderboard.getLeaderboard;

exports.getSharedTotal = giving.getSharedTotal;
exports.getTopPayers = giving.getTopPayers;
