#!/usr/bin/env bash
# Removes the Rayls stack, installs Paladin again, then runs paladin/stop.js. Run from anywhere.
cd "$(dirname "$0")/.." || exit 1
(cd ~/rayls-pn 2>/dev/null && ./rayls down -v >/dev/null 2>&1)
kind get clusters 2>/dev/null | grep -qx paladin || bash paladin/setup.sh || exit 1
echo "waiting for pods and contracts (up to 15 minutes)..."
for i in $(seq 90); do
  P=$(kubectl get pods -n paladin --no-headers 2>/dev/null); S=$(kubectl get scd -n paladin --no-headers 2>/dev/null)
  [ $(echo "$P" | grep -c "Running") -ge 7 ] && ! echo "$P" | grep -qE "0/|1/2" && [ -n "$S" ] && ! echo "$S" | grep -qvi success && break
  sleep 10
done
sleep 60; kubectl get pods -n paladin
npm ci >/dev/null 2>&1
node paladin/stop.js
rm -f stop-and-operator.sh
git add -A paladin results rayls; git add -u
git commit -qm "paladin stop-node test" && git push -q && echo "=== RESULTS PUSHED TO GITHUB ==="
