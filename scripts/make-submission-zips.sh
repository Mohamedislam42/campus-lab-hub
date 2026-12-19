#!/usr/bin/env bash
# make-submission-zips.sh - build the Milestone B and Milestone C submission packages.
#
#   bash scripts/make-submission-zips.sh
#
# Output: submissions/milestone-B-checkpoint.zip and submissions/milestone-C-final.zip (git-ignored).
# Only files Git tracks or would track are used, so .env, state.env, *.pem, data/, local.db, .venv and
# other ignored files can never end up in a zip. The script then checks every zip for secrets.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=submissions
rm -rf "$OUT" && mkdir -p "$OUT"
PY=python; [ -x .venv/Scripts/python ] && PY=.venv/Scripts/python; [ -x .venv/bin/python ] && PY=.venv/bin/python

# Every project file: tracked + new but not ignored, minus personal helper files
git ls-files --cached --others --exclude-standard | grep -vxE 'filter_msg\.py' | sort -u > "$OUT/.all"

# Milestone B: working multi-container system, Dockerfile/Compose, EC2/VPC evidence, vertical slice, risks
grep -E '^(app/|mcpserver/|Dockerfile$|compose\.yaml$|Caddyfile$|\.dockerignore$|\.env\.example$|requirements\.txt$|README\.md$|docs/(milestone-b-checkpoint\.md|architecture\.svg|test-results\.md|iam-matrix\.md)$|evidence/(01-network|02-s3|03-ec2|04-ebs|05-deploy)\.log$|evidence/checks-.*\.log$|evidence/tests-.*\.log$|evidence/docker-image-comparison\.md$|scripts/(lib\.sh|bootstrap\.sh|0[1-6]-.*\.sh)$)' \
  "$OUT/.all" > "$OUT/.B"

# Milestone C: the whole repository
cp "$OUT/.all" "$OUT/.C"

"$PY" - "$OUT" <<'EOF'
import re, sys, zipfile, pathlib
out = pathlib.Path(sys.argv[1])
secret = re.compile(rb"clh_[0-9a-f]{20}|AIza[0-9A-Za-z_-]{30}|AQ\.Ab[0-9A-Za-z_-]{30}|aws_secret_access_key\s*=\s*\S{20}|BEGIN [A-Z ]*PRIVATE KEY|X-Amz-Signature=[0-9a-f]{20}|154\.180\.245\.128")
for tag, name in (("B", "milestone-B-checkpoint.zip"), ("C", "milestone-C-final.zip")):
    files = [f for f in (out / f".{tag}").read_text().split("\n") if f and pathlib.Path(f).is_file()]
    hits = [f for f in files if secret.search(pathlib.Path(f).read_bytes())]
    if hits:
        sys.exit(f"STOP: possible secret in {hits}; nothing zipped for {name}")
    with zipfile.ZipFile(out / name, "w", zipfile.ZIP_DEFLATED) as z:
        for f in files:
            z.write(f, f"campus-lab-hub/{f}")
    size = (out / name).stat().st_size / 1024
    print(f"{name}: {len(files)} files, {size:.0f} KB, secret scan clean")
EOF
rm -f "$OUT"/.all "$OUT"/.B "$OUT"/.C
