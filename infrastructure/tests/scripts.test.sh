#!/bin/bash
# Tests for scripts/terraform-init.sh and scripts/terraform-run.sh with fake `aws` and `terraform`
# commands on PATH: no AWS credentials needed, nothing is created.
# Run from anywhere: bash infrastructure/tests/scripts.test.sh

set -uo pipefail

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS="$(cd "$TESTS_DIR/../scripts" && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

failures=0
pass() { echo "ok   - $1"; }
fail() { echo "FAIL - $1" >&2; failures=$((failures + 1)); }

# --- Fakes ------------------------------------------------------------------------------------
mkdir -p "$WORK/bin"

# aws: head-bucket fails with 404 when FAKE_BUCKET_MISSING=1; sts prints a fake account.
cat > "$WORK/bin/aws" <<'EOF'
#!/bin/bash
echo "aws $*" >> "$FAKE_LOG"
case "$*" in
  *head-bucket*) [ "${FAKE_BUCKET_MISSING:-0}" = "1" ] && { echo "An error occurred (404) when calling the HeadBucket operation: Not Found" >&2; exit 254; } ;;
  *get-caller-identity*) echo "123456789012" ;;
esac
exit 0
EOF

# terraform: records its arguments and copies the backend config file before the script removes it.
cat > "$WORK/bin/terraform" <<'EOF'
#!/bin/bash
echo "terraform $*" >> "$FAKE_LOG"
for arg in "$@"; do
  case "$arg" in -backend-config=*) cp "${arg#-backend-config=}" "$FAKE_BACKEND_COPY" ;; esac
done
case "$1 ${2:-}" in
  "workspace select") echo "${@: -1}" > "$FAKE_WORKSPACE" ;;
  "workspace show") cat "$FAKE_WORKSPACE" ;;
esac
exit 0
EOF
chmod +x "$WORK/bin/aws" "$WORK/bin/terraform"

# Runs a script in a clean environment: only the variables given, the fakes first on PATH, and an
# empty ENV_FILE so a developer's own infrastructure/.env can't affect the result.
run_script() {
  : > "$WORK/log"
  : > "$WORK/empty.env"
  rm -f "$WORK/backend.hcl" "$WORK/workspace"
  env -i PATH="$WORK/bin:/usr/bin:/bin" HOME="$WORK" ENV_FILE="$WORK/empty.env" \
    FAKE_LOG="$WORK/log" FAKE_BACKEND_COPY="$WORK/backend.hcl" FAKE_WORKSPACE="$WORK/workspace" \
    "$@" > "$WORK/out" 2>&1
}

DEV_VARS=(
  DEV_REMOTE_STORAGE_AWS_S3_BUCKET=dev-bucket
  DEV_REMOTE_STORAGE_AWS_REGION=us-east-1
  DEV_REMOTE_STORAGE_AWS_S3_KEY=aurora-pg/terraform.tfstate
  PROD_REMOTE_STORAGE_AWS_S3_BUCKET=prod-bucket
  PROD_REMOTE_STORAGE_AWS_REGION=us-east-1
  PROD_REMOTE_STORAGE_AWS_S3_KEY=aurora-pg/terraform.tfstate
)

# --- Tests ------------------------------------------------------------------------------------

if run_script "${DEV_VARS[@]}" ENVIRONMENT=development bash "$SCRIPTS/terraform-init.sh" &&
  grep -q 'bucket = "dev-bucket"' "$WORK/backend.hcl" &&
  ! grep -q prod-bucket "$WORK/backend.hcl" &&
  grep -q 'key    = "aurora-pg/terraform.tfstate"' "$WORK/backend.hcl" &&
  grep -q '^terraform workspace select -or-create=true -no-color development$' "$WORK/log"; then
  pass "init uses the environment's own bucket and selects its workspace"
else
  fail "init uses the environment's own bucket and selects its workspace"; cat "$WORK/out" >&2
fi

if ! run_script DEV_REMOTE_STORAGE_AWS_S3_BUCKET=dev-bucket ENVIRONMENT=staging bash "$SCRIPTS/terraform-init.sh" &&
  grep -q 'STAGING_REMOTE_STORAGE_AWS_S3_BUCKET is required' "$WORK/out" &&
  ! grep -q '^terraform init' "$WORK/log"; then
  pass "init never falls back to another environment's bucket"
else
  fail "init never falls back to another environment's bucket"; cat "$WORK/out" >&2
fi

if ! run_script "${DEV_VARS[@]}" ENVIRONMENT=qa bash "$SCRIPTS/terraform-init.sh" &&
  grep -q "unsupported ENVIRONMENT 'qa'" "$WORK/out"; then
  pass "init rejects unknown environments"
else
  fail "init rejects unknown environments"; cat "$WORK/out" >&2
fi

if ! run_script "${DEV_VARS[@]}" FAKE_BUCKET_MISSING=1 ENVIRONMENT=development bash "$SCRIPTS/terraform-init.sh" &&
  grep -q 'bootstrap-state-bucket.sh' "$WORK/out" &&
  ! grep -q '^terraform init' "$WORK/log"; then
  pass "init explains how to create a missing state bucket"
else
  fail "init explains how to create a missing state bucket"; cat "$WORK/out" >&2
fi

if run_script "${DEV_VARS[@]}" ENVIRONMENT=development \
  REMOTE_STORAGE_AWS_S3_ENDPOINT=http://localhost:4566 REMOTE_STORAGE_AWS_ACCESS_KEY_ID=test-key \
  REMOTE_STORAGE_AWS_SECRET_ACCESS_KEY=test-secret bash "$SCRIPTS/terraform-init.sh" &&
  grep -q 's3 = "http://localhost:4566"' "$WORK/backend.hcl" &&
  grep -q 'use_path_style              = true' "$WORK/backend.hcl" &&
  grep -q 'secret_key = "test-secret"' "$WORK/backend.hcl" &&
  ! grep -q 'test-secret' "$WORK/log"; then
  pass "credentials and endpoint go to the backend file, not the command line"
else
  fail "credentials and endpoint go to the backend file, not the command line"; cat "$WORK/out" >&2
fi

if run_script "${DEV_VARS[@]}" ENVIRONMENT=production bash "$SCRIPTS/terraform-run.sh" plan -out=tfplan &&
  grep -q '^terraform plan -out=tfplan$' "$WORK/log" &&
  grep -q 'Target: real AWS account 123456789012' "$WORK/out"; then
  pass "run initializes, checks the workspace and runs the command"
else
  fail "run initializes, checks the workspace and runs the command"; cat "$WORK/out" >&2
fi

if [ "$failures" -gt 0 ]; then
  echo "$failures test(s) failed" >&2
  exit 1
fi
echo "All script tests passed."
