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

# templates: global and per project
P2=$(curl -s $B/api/v1/projects | json 'd[1]["id"]')
for u in /templates /templates/new "/templates/new?project=$P" /diagrams/$D/save-template; do check 200 "$u"; done
check 303 /diagrams/$D/save-template -X POST --data-urlencode name=Smoke-Vorlage --data-urlencode projectId=$P
T=$(curl -s $B/projects/$P | grep -o '/templates/[0-9a-f-]\{36\}/use' | head -1 | cut -d/ -f3)
G=$(curl -s -o /dev/null -w '%{redirect_url}' $B/templates -X POST -H "Origin: $B" -d name=Global -d projectId= -d base=orgchart | sed 's|.*/templates/||')
for u in /templates/$T /templates/$T/edit /templates/$T/preview.svg /templates/$G; do check 200 "$u"; done
check 303 /projects/$P/diagrams -X POST -d name=AusVorlage -d templateName=custom:$T
check 422 /projects/$P2/diagrams -X POST -d name=Fremd -d templateName=custom:$T
check 303 /projects/$P2/diagrams -X POST -d name=AusGlobal -d templateName=custom:$G
check 422 /templates -X POST -d name=Falsch -d projectId= -d base=custom:$T
check 200 /templates/$T/delete -X POST -H "HX-Request: true"
check 404 /templates/$T

# diagram type plugins (built-in UML and BPMN, upload, enable/disable, uninstall)
for u in /plugins /plugins/uml /plugins/bpmn /plugins/uml/plugin.json /plugins/uml/shapes/class/preview.svg \
	/plugins/bpmn/templates/order-process/preview.svg /api/v1/plugins /api/v1/plugins/bpmn; do check 200 "$u"; done
check 404 /plugins/nope
curl -s $B/diagrams/$D | grep -q '"uml.class"' && echo "ok   editor has plugin shapes" || { echo "FAIL editor plugin data"; FAIL=1; }
for t in uml/class-diagram bpmn/order-process erd/crowsfoot erd/chen c4/context c4/container archimate/layered archimate/motivation archimate/migration venn/two-sets venn/three-sets mindmap/planning ishikawa/six-m; do
	check 303 /projects/$P/diagrams -X POST -d name=$t -d templateName=plugin:$t
done
check 422 /projects/$P/diagrams -X POST -d name=X -d templateName=plugin:uml/nope
PLUG=$(mktemp)
cat > "$PLUG" <<'JSON'
{"format": "d-diagram-plugin/1", "id": "smoke", "name": "Smoke", "version": "1.0",
 "shapes": [{"id": "box", "paths": ["R 0 0 w h 8", {"d": "M 0 20 H w", "fill": false}], "text": {"h": 20}}],
 "connectors": [{"id": "dep", "endArrow": "triangle", "dashed": true}]}
JSON
check 303 /plugins -X POST -F "file=@$PLUG;type=application/json"
check 200 /plugins/smoke
echo '{"format": "d-diagram-plugin/1", "id": "uml", "name": "X", "connectors": [{"id": "c"}]}' > "$PLUG"
check 422 /plugins -X POST -F "file=@$PLUG;type=application/json"
echo 'kein json' > "$PLUG"
check 422 /plugins -X POST -F "file=@$PLUG;type=application/json"
rm -f "$PLUG"
check 303 /plugins/smoke/enabled -X POST -d enabled=0
curl -s $B/api/v1/plugins | json '[p["enabled"] for p in d if p["id"]=="smoke"][0]' | grep -q False && echo "ok   plugin disabled" || { echo "FAIL plugin disable"; FAIL=1; }
check 422 /projects/$P/diagrams -X POST -d name=X -d templateName=plugin:smoke/x
check 400 /plugins/uml/delete -X POST -H "HX-Request: true"
check 200 /plugins/smoke/delete -X POST -H "HX-Request: true"
check 404 /plugins/smoke

# tasks and comments (htmx panels and REST), attachments of diagram elements
for u in /projects/$P/tasks /projects/$P/comments /diagrams/$D/tasks /diagrams/$D/comments \
	/api/v1/projects/$P/tasks /api/v1/projects/$P/comments /api/v1/diagrams/$D/tasks /api/v1/diagrams/$D/attachments; do check 200 "$u"; done
check 200 /projects/$P/tasks -X POST -H "HX-Request: true" -d title=Smoke-Aufgabe -d priority=high -d dueDate=2026-01-31
check 200 /diagrams/$D/tasks -X POST -H "HX-Request: true" -d title=Diagramm-Aufgabe
check 303 /projects/$P/tasks -X POST -d title=Ohne-htmx
curl -s -X POST -H "HX-Request: true" -d title=X -d dueDate=morgen $B/projects/$P/tasks | grep -q 'is-invalid' && echo "ok   task validation" || { echo "FAIL task validation"; FAIL=1; }
TASK=$(curl -s $B/api/v1/projects/$P/tasks | json '[t["id"] for t in d if t["title"]=="Smoke-Aufgabe"][0]')
check 200 /tasks/$TASK/status -X POST -H "HX-Request: true" -d status=done -d scope=p
curl -s $B/api/v1/tasks/$TASK | json 'd["status"]' | grep -q done && echo "ok   task done" || { echo "FAIL task status"; FAIL=1; }
check 200 /api/v1/projects/$P/tasks -X POST -H 'Content-Type: application/json' -d '{"title":"Per API","diagramId":"'$D'"}'
check 400 /api/v1/projects/$P/tasks -X POST -H 'Content-Type: application/json' -d '{"title":"X","status":"egal"}'
check 200 /projects/$P/comments -X POST -H "HX-Request: true" --data-urlencode "text=Smoke-Kommentar"
check 200 /api/v1/projects/$P/comments -X POST -H 'Content-Type: application/json' -d '{"text":"Per API"}'
COMMENT=$(curl -s $B/api/v1/projects/$P/comments | json 'd[0]["id"]')
check 200 /comments/$COMMENT -X POST -H "HX-Request: true" --data-urlencode "text=Geändert" -d scope=p
check 200 /comments/$COMMENT/delete -X POST -H "HX-Request: true" -d scope=p
check 200 /tasks/$TASK/delete -X POST -H "HX-Request: true" -d scope=p
check 404 /api/v1/tasks/$TASK
EL=$(curl -s $B/api/v1/diagrams/$D | json 'd["document"]["shapes"][0]["id"]')
ATT=$(mktemp)
echo "Anhang" > "$ATT"
check 200 /diagrams/$D/attachments -X POST -H "Accept: application/json" -F elementId=$EL -F "file=@$ATT;filename=Notiz.txt"
check 422 /diagrams/$D/attachments -X POST -H "Accept: application/json" -F elementId=fehlt -F "file=@$ATT"
rm -f "$ATT"
AID=$(curl -s $B/api/v1/diagrams/$D/attachments | json 'd[0]["id"]')
check 200 /attachments/$AID
curl -s $B/attachments/$AID | grep -q Anhang && echo "ok   attachment content" || { echo "FAIL attachment content"; FAIL=1; }
check 200 /attachments/$AID/delete -X POST
check 404 /attachments/$AID
DOCN=$(curl -s $B/api/v1/diagrams/$D | python3 -c 'import json,sys; d=json.load(sys.stdin); d["document"]["shapes"][0]["notes"]="Notiz"; print(json.dumps({"revision": d["revision"], "document": d["document"]}))')
check 200 /diagrams/$D/content -X POST -H 'Content-Type: application/json' -d "$DOCN"
curl -s $B/api/v1/diagrams/$D | json 'd["document"]["shapes"][0]["notes"]' | grep -q Notiz && echo "ok   element notes" || { echo "FAIL element notes"; FAIL=1; }

check 200 /api/v1/persons -X POST -H 'Content-Type: application/json' -d '{"lastName":"Api"}'
check 400 /api/v1/persons -X POST -H 'Content-Type: application/json' -d '{"lastName":""}'
check 200 /diagrams/$D/delete -X POST -H "HX-Request: true"
check 404 /api/v1/diagrams/$D

[ $FAIL = 0 ] && echo "All smoke tests passed." || echo "Smoke tests FAILED."
exit $FAIL
