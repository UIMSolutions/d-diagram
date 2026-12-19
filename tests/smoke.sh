#!/usr/bin/env bash
# End-to-end smoke test: starts the server (in-memory, demo data) and checks pages, forms, htmx and REST.
# Usage: dub build && tests/smoke.sh
set -u
cd "$(dirname "$0")/.."
BIN=build/bin/diagramm
PORT=${PORT:-8187}
B=http://127.0.0.1:$PORT
FAIL=0

$BIN --storage memory --demo --port "$PORT" --log-level warn &
PID=$!
trap 'kill $PID 2>/dev/null' EXIT
for _ in $(seq 1 50); do curl -s -o /dev/null "$B/health" && break; sleep 0.1; done

check() { # expected-code url [curl args…]
  local want=$1 url=$2; shift 2
  local got; got=$(curl -s -o /dev/null -w '%{http_code}' "$@" "$B$url")
  if [ "$got" = "$want" ]; then echo "ok   $want $url"; else echo "FAIL $url: expected $want, got $got"; FAIL=1; fi
}
json() { python3 -c "import json,sys; d=json.load(sys.stdin); print($1)"; }

for u in / /projects /persons /diagrams /help "/help?lang=en" /projects/new /persons/new /health /metrics /api/v1/projects /api/v1/persons /api/v1/activity /css/app.css /js/editor.js /vendor/htmx/htmx.min.js; do check 200 "$u"; done
check 404 /does-not-exist
check 404 /projects/unknown

P=$(curl -s $B/api/v1/projects | json 'd[0]["id"]')
D=$(curl -s $B/api/v1/projects/$P/diagrams | json 'd[0]["id"]')
for u in /projects/$P /projects/$P/edit /projects/$P/diagrams/new /projects/$P/export.json /diagrams/$D /diagrams/$D/edit /diagrams/$D/preview.svg /diagrams/$D/export.svg /diagrams/$D/export.json; do check 200 "$u"; done

check 303 /persons -X POST --data-urlencode lastName=Smoke --data-urlencode firstName=Test
check 422 /persons -X POST -d lastName=
check 422 /projects -X POST -d name=X -d startDate=2027-01-01 -d endDate=2026-01-01
check 403 /persons -X POST -H "Origin: http://evil.example" -d lastName=X
check 303 /projects/$P/diagrams -X POST -d name=Neu -d templateName=flowchart
check 200 "/persons?q=berg" -H "HX-Request: true"
check 303 "/lang/en?back=/projects"

DOC=$(curl -s $B/api/v1/diagrams/$D | python3 -c 'import json,sys; d=json.load(sys.stdin); print(json.dumps({"revision": d["revision"], "document": d["document"]}))')
check 200 /diagrams/$D/content -X POST -H 'Content-Type: application/json' -d "$DOC"
check 409 /diagrams/$D/content -X POST -H 'Content-Type: application/json' -d "$DOC"
check 422 /diagrams/$D/content -X POST -H 'Content-Type: application/json' -d '{"revision":1,"document":{"shapes":[{"id":"a"},{"id":"a"}]}}'

check 200 /api/v1/persons -X POST -H 'Content-Type: application/json' -d '{"lastName":"Api"}'
check 400 /api/v1/persons -X POST -H 'Content-Type: application/json' -d '{"lastName":""}'
check 200 /diagrams/$D/delete -X POST -H "HX-Request: true"
check 404 /api/v1/diagrams/$D

[ $FAIL = 0 ] && echo "All smoke tests passed." || echo "Smoke tests FAILED."
exit $FAIL
