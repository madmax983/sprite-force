"""Monte Carlo forecast of an open sales pipeline.

Runs on a sprite. SpritesPipelineForecastExample uploads this script and a CSV file.

Usage: python3 forecast.py <input.csv> <output.json> <simulations>

Input columns: name, stage, amount, probability, close_date.
Each simulation run closes each deal with its probability. The script reports
the distribution of the won amount, and the expected amount by stage.
"""

import csv
import json
import random
import sys
import time


def read_deals(path):
    deals = []
    with open(path, newline="", encoding="utf-8") as handle:
        for row in csv.DictReader(handle):
            amount = float(row["amount"] or 0)
            probability = float(row["probability"] or 0) / 100.0
            deals.append((row["stage"], amount, max(0.0, min(1.0, probability))))
    return deals


def percentile(sorted_values, fraction):
    if not sorted_values:
        return 0.0
    index = min(len(sorted_values) - 1, int(round(fraction * (len(sorted_values) - 1))))
    return sorted_values[index]


def simulate(deals, simulations, seed):
    rng = random.Random(seed)
    totals = []
    for _ in range(simulations):
        total = 0.0
        for _stage, amount, probability in deals:
            if rng.random() < probability:
                total += amount
        totals.append(total)
    totals.sort()
    return totals


def by_stage(deals):
    stages = {}
    for stage, amount, probability in deals:
        item = stages.setdefault(stage, {"deals": 0, "amount": 0.0, "expected": 0.0})
        item["deals"] += 1
        item["amount"] += amount
        item["expected"] += amount * probability
    return {stage: {k: round(v, 2) for k, v in item.items()} for stage, item in stages.items()}


def main(argv):
    if len(argv) != 4:
        print(__doc__, file=sys.stderr)
        return 2
    input_path, output_path, simulations = argv[1], argv[2], int(argv[3])
    started = time.time()
    deals = read_deals(input_path)
    totals = simulate(deals, simulations, seed=len(deals))
    result = {
        "deals": len(deals),
        "simulations": simulations,
        "pipeline_amount": round(sum(amount for _s, amount, _p in deals), 2),
        "expected_amount": round(sum(amount * p for _s, amount, p in deals), 2),
        "won_amount": {
            "mean": round(sum(totals) / len(totals), 2) if totals else 0.0,
            "p10": round(percentile(totals, 0.10), 2),
            "p50": round(percentile(totals, 0.50), 2),
            "p90": round(percentile(totals, 0.90), 2),
        },
        "by_stage": by_stage(deals),
        "seconds": round(time.time() - started, 3),
    }
    with open(output_path, "w", encoding="utf-8") as handle:
        json.dump(result, handle, indent=2, sort_keys=True)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
