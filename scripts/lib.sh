# Shared helpers for the AWS CLI scripts. Sourced, not run directly.
#
# Every script records the IDs it creates in state.env (git-ignored), so later
# scripts and 99-cleanup.sh can find them without hard-coding anything.
# Credentials come only from the AWS CLI's default chain (~/.aws/credentials
# with Learner Lab temporary keys, or an instance profile). None are stored here.

set -euo pipefail

SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPTS_DIR/.." && pwd)"
STATE_FILE="${STATE_FILE:-$ROOT_DIR/state.env}"   # override to manage a separate stack
EVIDENCE_DIR="$ROOT_DIR/evidence"

PROJECT="${PROJECT:-campus-lab-hub}"           # tag/name prefix of every resource
export AWS_DEFAULT_REGION="${AWS_REGION:-us-east-1}"
# Path the AWS CLI can open: on Windows (Git Bash) convert /c/... to C:/...; elsewhere unchanged
native_path() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else echo "$1"; fi; }
AWS_BIN="${AWS_CLI:-aws}"        # override with AWS_CLI=/path/to/aws if aws is not on PATH
case "$AWS_BIN" in */*) AWS_BIN="$(native_path "$AWS_BIN")" ;; esac
# Git Bash on Windows rewrites arguments that look like paths (/dev/xvda -> C:/Program Files/Git/dev/xvda);
# switch that off for AWS CLI calls only (other tools such as curl need it for /dev/null, /tmp).
# Also strip Windows CR line endings from output (the AWS CLI on Windows prints \r\n, which breaks
# "while read" loops over IDs). pipefail (set above) keeps the CLI exit status.
aws_cmd() { MSYS_NO_PATHCONV=1 "$AWS_BIN" "$@" | tr -d '\r'; }
AWS=aws_cmd
KEY_FILE="${KEY_FILE:-$HOME/.ssh/${PROJECT}-key.pem}"

mkdir -p "$EVIDENCE_DIR"
touch "$STATE_FILE"
# shellcheck disable=SC1090
source "$STATE_FILE"

log()  { printf '\n==> %s\n' "$*" >&2; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

# save KEY VALUE  -> writes/overwrites KEY=VALUE in state.env and exports it
save() {
  local k="$1" v="$2"
  grep -v "^${k}=" "$STATE_FILE" > "$STATE_FILE.tmp" || true
  echo "${k}=${v}" >> "$STATE_FILE.tmp"
  mv "$STATE_FILE.tmp" "$STATE_FILE"
  export "$k=$v"
}

# need VAR... -> fail early with a clear message if an earlier script did not run
need() { for v in "$@"; do [ -n "${!v:-}" ] || die "$v is not set; run the earlier script first"; done; }

# Fail fast if credentials are missing or expired (Learner Lab keys last ~4 h)
check_aws() {
  "$AWS" sts get-caller-identity --query Account --output text >/dev/null 2>&1 \
    || die "AWS credentials missing or expired. Refresh ~/.aws/credentials from Learner Lab > AWS Details."
}

tags() { echo "ResourceType=$1,Tags=[{Key=Name,Value=$2},{Key=Project,Value=$PROJECT}]"; }

ssh_ec2() {
  need PUBLIC_IP
  ssh -i "$KEY_FILE" -o StrictHostKeyChecking=accept-new -o ConnectTimeout=15 "ec2-user@$PUBLIC_IP" "$@"
}

