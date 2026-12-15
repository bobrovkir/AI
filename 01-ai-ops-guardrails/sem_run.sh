#!/usr/bin/env bash
# Safe single-run launcher for Ansible Semaphore templates with CLI --limit enforcement.
#
# Usage:
#   ./sem_run.sh 8  --limit 101                    # run template #8 on host 101
#   ./sem_run.sh 20 --limit 101,102                # run template #20 on two hosts
#   ./sem_run.sh 21 --limit 101 -e report_push=false
#
# Why this wrapper exists:
#   1. Passing "limit" via Semaphore API task payload can silently run against the entire
#      inventory. This script temporarily sets CLI arguments (e.g., ["--limit","101"])
#      on the template, triggers the task, and ALWAYS restores original arguments in finally.
#   2. Token and parameters are piped over stdin — never exposed in remote CLI process args.
#
# Required env:
#   SEMAPHORE_API_TOKEN  - Semaphore API bearer token
#   SEMAPHORE_SSH_HOST   - SSH target for the Semaphore host (e.g. ops@10.10.2.20)
#   SEMAPHORE_SSH_KEY    - Path to SSH private key (default: ~/.ssh/ops_auto)
#   SEMAPHORE_PROJECT_ID - Project ID in Semaphore (default: 1)
set -euo pipefail

[ $# -ge 1 ] || { sed -n '2,18p' "$0"; exit 1; }
TPL="$1"; shift

SEM_HOST="${SEMAPHORE_SSH_HOST:?Set SEMAPHORE_SSH_HOST (e.g. ops@10.10.2.20)}"
KEY="${SEMAPHORE_SSH_KEY:-$HOME/.ssh/ops_auto}"
PROJ_ID="${SEMAPHORE_PROJECT_ID:-1}"
TOK="${SEMAPHORE_API_TOKEN:-}"

if [ -z "$TOK" ] && command -v powershell >/dev/null 2>&1; then
  TOK=$(powershell -NoProfile -Command '[Environment]::GetEnvironmentVariable("SEMAPHORE_API_TOKEN","User")' | tr -d '\r\n')
fi
[ -n "$TOK" ] || { echo "Error: SEMAPHORE_API_TOKEN is not set" >&2; exit 1; }

ARGS_JSON=$(printf '%s\n' "$@" | awk 'BEGIN{printf "["} {gsub(/\\/,"\\\\");gsub(/"/,"\\\""); printf "%s\"%s\"", (NR>1?",":""), $0} END{printf "]"}')
[ $# -gt 0 ] || ARGS_JSON=""

{
  echo "$TOK"
  echo "$PROJ_ID"
  echo "$TPL"
  echo "$ARGS_JSON"
} | ssh -i "$KEY" -o BatchMode=yes -o IdentitiesOnly=yes -o ConnectTimeout=8 \
  -o ServerAliveInterval=30 -o StrictHostKeyChecking=accept-new "$SEM_HOST" 'python3 -u -c "
import json, re, sys, time, urllib.request, urllib.error

tok = sys.stdin.readline().strip()
proj_id = int(sys.stdin.readline())
tpl = int(sys.stdin.readline())
args = sys.stdin.readline().strip()
base = \"http://127.0.0.1:3000/api/project/%d\" % proj_id

def req(method, path, body=None):
    data = json.dumps(body).encode() if body is not None else None
    request = urllib.request.Request(
        base + path,
        data=data,
        method=method,
        headers={\"Authorization\": \"Bearer \" + tok, \"Content-Type\": \"application/json\"},
    )
    try:
        with urllib.request.urlopen(request) as resp:
            raw = resp.read().decode()
            return json.loads(raw) if raw else None
    except urllib.error.HTTPError as exc:
        sys.exit(\"API %s %s: %s\" % (method, path, exc.read().decode()[:200]))

template_obj = req(\"GET\", \"/templates/%d\" % tpl)
orig_args = template_obj.get(\"arguments\")
print(\"template #%d %s (%s) args: %s\" % (tpl, template_obj[\"name\"], template_obj[\"playbook\"], args or \"(default)\"))

if args:
    template_obj[\"arguments\"] = args
    req(\"PUT\", \"/templates/%d\" % tpl, template_obj)

try:
    task_id = req(\"POST\", \"/tasks\", {\"template_id\": tpl})[\"id\"]
    t0 = time.time()
    print(\"task #%d started\" % task_id)
    while True:
        status = req(\"GET\", \"/tasks/%d\" % task_id).get(\"status\")
        if status in (\"success\", \"error\", \"stopped\"):
            break
        time.sleep(3)
finally:
    if args:
        cur_tpl = req(\"GET\", \"/templates/%d\" % tpl)
        cur_tpl[\"arguments\"] = orig_args
        req(\"PUT\", \"/templates/%d\" % tpl, cur_tpl)

out = [re.sub(r\"\x1b\[[0-9;]*m\", \"\", item.get(\"output\", \"\")) for item in req(\"GET\", \"/tasks/%d/output\" % task_id)]
hosts = sorted(
    {
        m.group(2)
        for line in out
        for m in [re.match(r\"(changed|ok|fatal|unreachable|failed): \[([^\]\s]+)\", line)]
        if m
    },
    key=lambda h: (not h.isdigit(), int(h) if h.isdigit() else 0, h),
)
print(\"status: %s (%ds) hosts(%d): %s\" % (status, time.time() - t0, len(hosts), \" \".join(hosts[:40]) + (\" ...\" if len(hosts) > 40 else \"\")))

current_task = None
for line in out:
    m = re.match(r\"TASK \[(.*?)\]\", line)
    if m:
        current_task = m.group(1)
    if \"\\\"msg\\\": \\\"\" in line or re.search(r\"(SUMMARY|REPORT_|NO_REPLY|NOT_CHECKED|SAVED|SENSITIVE|FAILED)\", line):
        print(\"  \", line.strip()[:220])
    elif line.startswith(\"fatal\"):
        print(\"   FATAL [%s]: %s\" % (current_task, line[:160]))

recap = [line for line in out if re.match(r\"^\S+\s+:\s+ok=\", line)]
bad = [line.split()[0] for line in recap if \"unreachable=0\" not in line or \"failed=0\" not in line]
print(\"recap: %d hosts, problems: %s\" % (len(recap), \" \".join(bad) or \"none\"))
"'
