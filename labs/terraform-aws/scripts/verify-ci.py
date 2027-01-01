"""Black-box check of CI exit behavior, using only the lab's cached binaries."""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

lab = Path(__file__).resolve().parents[1]
cache = lab.parents[1] / ".tools/terraform"


def check(label, success, expected):
    result = subprocess.run(["./scripts/check.sh"], cwd=clone, capture_output=True, text=True)
    log = result.stdout + result.stderr
    if (result.returncode == 0) != success or expected not in log:
        raise SystemExit(f"Unexpected outcome for {label}\n{log}")
    print(f"PASS  {label} (exit {result.returncode})", flush=True)


with tempfile.TemporaryDirectory(dir=cache) as directory:
    workspace = Path(directory)
    tools = workspace / ".tools/terraform"
    tools.mkdir(parents=True)
    for item in ["bin", "mirror"]:
        (tools / item).symlink_to(cache / item, target_is_directory=True)
    clone = workspace / "labs/terraform-aws"
    clone.mkdir(parents=True)
    for folder in ["modules", "scripts", "tests", "evidence"]:
        shutil.copytree(lab / folder, clone / folder)
    for file in [*lab.glob("*.tf"), lab / ".terraform.lock.hcl", lab / "REFERENCE.md"]:
        shutil.copyfile(file, clone / file.name)
    tests = clone / "tests/platform.tftest.hcl"
    original = tests.read_text()
    tests.write_text(original.replace("command = plan", "command = apply", 1))
    check("non-plan test stopped before initialization", False, "explicit mock plan")
    tests.write_text(original.replace('mock_provider "aws"', 'provider "aws"', 1))
    check("missing default mock stopped before initialization", False, "AWS plan mock")
    tests.write_text(original.replace("command = plan", "providers = { aws = aws.other }\n  command = plan", 1))
    check("provider remapping stopped before initialization", False, "overrides are not permitted")
    tests.write_text(original)
    if (clone / ".terraform").exists():
        raise SystemExit("Preflight failures must occur before initialization")
    db = clone / "modules/rds/main.tf"
    original = db.read_text()
    db.write_text(re.sub(r"(publicly_accessible\s*=\s*)false", r"\g<1>true", original))
    check("public database blocked by scan", False, "AWS-0180")
    db.write_text(original)
    inventory = clone / "tests/expected-resources.txt"
    approved = inventory.read_text()
    inventory.write_text(approved.split("\n", 1)[1])
    check("unreviewed resource blocked", False, "unexpected resource inventory")
    inventory.write_text(approved)
    reference = clone / "REFERENCE.md"
    content = reference.read_text()
    reference.write_text(content + "\nStale\n")
    check("stale module documentation blocked", False, "Stale REFERENCE.md")
    reference.write_text(content)
    evidence = clone / "evidence/verified.json"
    reviewed = evidence.read_text()
    evidence.write_text("{}\n")
    check("stale portfolio evidence blocked", False, "Stale evidence/verified.json")
    evidence.write_text(reviewed)
    check("restored lab passed without refresh", True, "Local CI passed.")
    if any(clone.rglob("*.tfstate*")):
        raise SystemExit("Unexpected state file from a mock plan")
    print("PASS  plan-only run left no Terraform state")
