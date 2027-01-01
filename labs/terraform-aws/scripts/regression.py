"""Make deliberately unsafe changes only inside a new temporary fixture."""
import re
import shutil
from pathlib import Path

# Each mutation must trip its own named Terraform assertion.
CASES = {
    "private_compute": ("ec2/main", "http_tokens", '"required"', '"optional"'),
    "database_boundary": ("rds/main", "publicly_accessible", "false", "true"),
    "private_control_plane": ("eks/main", "endpoint_public_access", "false", "true"),
    "private_versioned_artifacts": ("s3/main", "block_public_acls", "true", "false"),
    "separate_trust_and_release_read_access": ("iam/main", "Action", '"s3:GetObject"', '"s3:*"'),
    "private_artifact_path": ("vpc/access", "to_port", "443", "444"),
    "private_dns": ("vpc/main", "enable_dns_hostnames", "true", "false"),
    "isolated_route_tables": ("vpc/routes", "route_table_id", 'aws_route_table.tier["db"].id', 'aws_route_table.tier["app"].id'),
    "release_gateway_identity": ("vpc/access", "Action", '"s3:GetObject"', '"s3:PutObject"'),
    "artifact_transport_and_recovery": ("s3/main", "bucket_key_enabled", "false", "true"),
    "database_recovery": ("rds/main", "copy_tags_to_snapshot", "true", "false"),
}


def make_fixture(target: Path):
    for file in [*Path().glob("*.tf"), Path(".terraform.lock.hcl")]:
        shutil.copyfile(file, target / file.name)
    for folder in ["tests", "modules"]:
        shutil.copytree(folder, target / folder)
    for name, (module, field, before, after) in CASES.items():
        path = target / "modules" / f"{module}.tf"
        pattern = rf"(?m)^([ \t]*{field}[ \t]*=[ \t]*){re.escape(before)}$"
        changed, count = re.subn(pattern, lambda match: match[1] + after, path.read_text())
        if count != 1:
            raise SystemExit(f"{name}: expected one mutation target, found {count}")
        path.write_text(changed)
