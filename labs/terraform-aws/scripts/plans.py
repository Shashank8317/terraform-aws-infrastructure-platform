"""Validate Terraform's plan events in memory. Do not retain verbose provider data."""
from collections import Counter
import json
from pathlib import Path
import subprocess


def require(ok, message):
    if not ok:
        raise SystemExit(message)


def inspect_plans(command, names):
    inventory = Path("tests/expected-resources.txt").read_text().splitlines()
    require(inventory and inventory == sorted(set(inventory)), "Invalid resource inventory")
    expected = {name for name in names if not name.startswith("reject_")}
    seen = set()
    rejected = set()
    summaries = []
    # The verbose JSON includes provider schemas on each plan. Read one event
    # at a time so memory does not grow with the number of tests.
    with subprocess.Popen([*command, "-json", "-verbose"], text=True,
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT) as process:
        try:
            for line in process.stdout:
                event = json.loads(line)
                kind = event["type"]
                if kind == "diagnostic":
                    diagnostic = event["diagnostic"]
                    if diagnostic["severity"] == "error":
                        name = event.get("@testrun")
                        if (name in names and name not in expected and
                                diagnostic["summary"] == "Invalid value for variable"):
                            rejected.add(name)
                            continue
                        raise SystemExit(f'{event.get("@testrun")}: {diagnostic["summary"]} {diagnostic["detail"]}')
                elif kind == "test_summary":
                    summaries.append(event["test_summary"])
                elif kind == "test_plan":
                    name = event["@testrun"]
                    require(name in names and name not in seen, "Unexpected or duplicate plan")
                    seen.add(name)
                    if name not in expected:
                        continue  # Rejected inputs can produce partial plans.
                    changes = event["test_plan"]["resource_changes"]
                    actual = sorted(r["address"] for r in changes)
                    require(actual == inventory, f"{name}: unexpected resource inventory {set(actual) ^ set(inventory)}")
                    require(all(r["mode"] == "managed" and r["change"]["actions"] == ["create"]
                                for r in changes), f"{name}: unexpected resource operation")
        except BaseException:
            process.kill()
            raise
    require(process.returncode == 0, "Terraform mock test process failed")
    require(rejected == set(names) - expected, "Missing expected validation errors")
    require(seen == set(names), "Missing mock plan events")
    require(summaries == [dict(status="pass", passed=len(names), failed=0, errored=0, skipped=0)],
            "Missing, skipped or failed mock tests")
    modules = dict(sorted(Counter(item.split(".")[1] for item in inventory).items()))
    return dict(passed=len(names), valid=len(expected), rejected=len(names) - len(expected),
                resources=len(inventory), modules=modules)
