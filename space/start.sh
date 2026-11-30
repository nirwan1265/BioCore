#!/bin/bash
# the intent model on 127.0.0.1:8080 (only the app talks to it), then the app on 7860
THREADS=${THREADS:-$(nproc)}
llama-server -m /models/model.gguf -c 4096 -t "$THREADS" -np 1 --host 127.0.0.1 --port 8080 > /tmp/llama-server.log 2>&1 &
for i in $(seq 1 120); do curl -sf http://127.0.0.1:8080/health >/dev/null && break; sleep 1; done
curl -sf http://127.0.0.1:8080/health >/dev/null && echo "intent model ready" || { echo "intent model did not start; the app uses the rules"; tail -20 /tmp/llama-server.log; }
exec R -q -e "shiny::runApp('/opt/biocore/app', host = '0.0.0.0', port = 7860, launch.browser = FALSE)"
