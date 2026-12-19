class_name Pricing
extends RefCounted
## What a payment buys. One order buys N runs.
##
##   Rp 15.000  ->  1 run
##   Rp 25.000  ->  2 runs
##   Rp 35.000  ->  3 runs
##   custom     ->  the player picks 1..max_custom_runs() runs, where
##                  max = (amount - 15.000) / 10.000, rounded down
##
## Example from Neo: a custom Rp 55.000 allows at most 4 runs.
##
## The backend enforces its own limits (amount minimum 15.000, maximum
## 500.000); this class is the cabinet's copy so a screen can offer only
## choices the backend will accept.

const MIN_AMOUNT := 15000
const MAX_AMOUNT := 500000
const CUSTOM_RUN_STEP := 10000

const TIERS: Array[Dictionary] = [
	{"amount": 15000, "runs": 1},
	{"amount": 25000, "runs": 2},
	{"amount": 35000, "runs": 3},
]


## How many runs a custom amount may buy at most. 0 means the amount is too
## small to be a custom order (below Rp 25.000).
static func max_custom_runs(amount: int) -> int:
	if amount < MIN_AMOUNT or amount > MAX_AMOUNT:
		return 0
	return (amount - MIN_AMOUNT) / CUSTOM_RUN_STEP


## True when (amount, runs) is a fixed tier, or a custom order within its cap.
static func is_valid(amount: int, runs: int) -> bool:
	for tier in TIERS:
		if tier["amount"] == amount and tier["runs"] == runs:
			return true
	return runs >= 1 and runs <= max_custom_runs(amount)


## "Rp 15.000" -- whole rupiah, dots as thousands separators.
static func format_rupiah(amount: int) -> String:
	var digits := str(absi(amount))
	var out := ""
	for i in digits.length():
		if i > 0 and (digits.length() - i) % 3 == 0:
			out += "."
		out += digits[i]
	return "Rp %s%s" % ["-" if amount < 0 else "", out]
