class_name Pricing
extends RefCounted
## What a payment buys. One order buys N runs.
##
##   Rp 15.000  ->  1 run
##   Rp 25.000  ->  2 runs
##   Rp 35.000  ->  3 runs
##   custom     ->  the player picks 1..max_custom_runs() runs, where
##                  max = (amount - 15.000) / 10.000, rounded down, but never
##                  fewer than the highest fixed tier the amount reaches
##                  (so 25.000 -> 2, 35.000 and 45.000 -> 3)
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


## How many runs a custom amount may buy at most. 0 means the amount is outside
## Rp 15.000 - 500.000. Floored at the best fixed tier the amount reaches, so a
## custom amount is never worse value than a tier it could have bought.
static func max_custom_runs(amount: int) -> int:
	if amount < MIN_AMOUNT or amount > MAX_AMOUNT:
		return 0
	var runs: int = (amount - MIN_AMOUNT) / CUSTOM_RUN_STEP
	for tier in TIERS:
		if amount >= tier["amount"]:
			runs = maxi(runs, tier["runs"])
	return runs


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


## The part of a payment that goes out to people: 80%, whole rupiah, rounded
## down -- the same sum the backend uses for the shared total.
static func shared_part(amount: int) -> int:
	return amount * 80 / 100
