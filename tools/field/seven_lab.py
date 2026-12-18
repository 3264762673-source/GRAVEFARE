"""Build an offline, reviewable companion to the two impact captures."""
import argparse
import json
from pathlib import Path

from seven_ride import inspect, stats, window


def sample(run):
    data, records = inspect(run)
    if data["limit"] <= 0 or data["before"] or not records[0].get("bearing"):
        raise ValueError(f"Use an uncaptured, capped field run with live bearings: {run}")
    result = {key: data[key] for key in
              ("seconds", "device", "limit", "viewport", "camera", "tier", "zone")}
    result["all"] = window(records)
    result["rows"] = []
    for row in records:
        marks = {}
        for event in row["markers"]:
            marks.setdefault(event["what"], event["sample"])
        stamps = []
        for event in row["timing"]:
            if "post_draw" not in event:
                continue
            stamps.append([event["kind"], *(
                round((event[key]-event["input"])/1000., 3) for key in
                ("logic", "pose", "post_draw"))])
        result["rows"].append({
            "time": round(row["elapsed"], 2),
            "n": row["index"],
            "marks": marks,
            "ms": row["gaps"],
            "stats": stats(row["gaps"]),
            "inputs": stamps,
            "turn": round(row["turn"], 2),
            "drift": round(row["drift"], 3),
            "peak": round(row["peak"], 3),
            "hits": row["contacts"],
            "memory": round(row["memory"]/1048576., 2),
            "nodes": row["nodes"],
        })
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("runs", type=Path, nargs="+")
    args = parser.parse_args()
    results = [sample(p) for p in args.runs]
    js = json.dumps(results, separators=(",", ":"), allow_nan=False).replace("<", r"\u003c")
    template = Path(__file__).with_name("impact_lab.html").read_text(encoding="utf-8")
    if template.count("@@REHEARSALS@@") != 1:
        raise ValueError("Missing or duplicated data slot")
    args.output.write_text(template.replace("@@REHEARSALS@@", js), encoding="utf-8")
    print("SPANWATCH_LAB_RESULT", len(results), sum(len(r["rows"]) for r in results),
          args.output.stat().st_size)


if __name__ == "__main__":
    main()
