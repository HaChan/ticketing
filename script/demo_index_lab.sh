#!/usr/bin/env bash
set -euo pipefail

BASE=${BASE_URL:-http://localhost:3000}
cd "$(dirname "$0")/.."

curl -fsS "$BASE/up" >/dev/null 2>&1 || { echo "Server not reachable at $BASE. Start it with: bin/rails server"; exit 1; }
token=$(bin/rails runner 'puts Session.create!(user: User.find_by!(email: "lab-organizer@example.com")).token')
auth="Authorization: Bearer $token"
user_token=$(bin/rails runner 'puts Session.create!(user: User.find(1)).token')
user_auth="Authorization: Bearer $user_token"
curl -fsS -H "$auth" "$BASE/events/1/sales_report" >/dev/null
curl -fsS -H "$user_auth" "$BASE/orders" >/dev/null

step() { printf '\n== %s\n' "$1"; }

fetch() {
  local out
  out=$(curl -sS -H "$auth" -w $'\n%{http_code} %{time_total}' "$BASE$1")
  body=${out%$'\n'*}
  local meta=${out##*$'\n'}
  printf 'GET %s -> HTTP %s in %ss\n' "$1" "${meta% *}" "${meta#* }"
}

report() {
  fetch "$1"
  jq -c '{days: length, total_cents: ([.[]] | add), first_days: (to_entries[:3] | from_entries)}' <<<"$body"
}

page() {
  fetch "$1"
  jq -c '{ids: [.orders[].id], newest: .orders[0].created_at, next_cursor: (.next_cursor != null)}' <<<"$body"
  cursor=$(jq -r '.next_cursor // empty' <<<"$body")
}

step "Sales report, hot event 1 (~100k orders): Index Only Scan on the covering index"
report "/events/1/sales_report"

step "Sales report, cold event 1000 (338 orders)"
report "/events/1000/sales_report"

step "Sales report, event 1 in Vietnam time (days bucketed at local midnight)"
report "/events/1/sales_report?time_zone=Asia/Ho_Chi_Minh"

step "Sales report, unknown event and unknown time zone"
fetch "/events/0/sales_report"
fetch "/events/1/sales_report?time_zone=Mars/Olympus_Mons"

step "User 1 orders (21,536), first 3 pages by next_cursor"
auth=$user_auth
cursor=""
page "/orders"
page "/orders?cursor=$cursor"
page "/orders?cursor=$cursor"

step "Walk to row 10,000 (100 pages of 100), then one page of 10 there"
cursor=""
for _ in $(seq 100); do
  out=$(curl -sS -H "$auth" "$BASE/orders?per=100${cursor:+&cursor=$cursor}")
  cursor=$(jq -r '.next_cursor' <<<"$out")
done
page "/orders?cursor=$cursor"

step "Tampered cursor"
fetch "/orders?cursor=${cursor}x"
echo "$body"

step "Query plans (EXPLAIN ANALYZE, BUFFERS)"
bin/rails runner script/demo_index_lab_plans.rb
