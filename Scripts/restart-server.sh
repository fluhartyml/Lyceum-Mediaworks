#!/bin/zsh
# Line 044: restarts Mediaworks on the Mac this runs on, like the Restart Server button. Anything playing from it stops.
# On the server:        Scripts/restart-server.sh
# From another Mac:     ssh <server> 'zsh -s' < Scripts/restart-server.sh
# Afterward /status on the same port says whether the update arrived ("restart").
name=$(scutil --get ComputerName)
found=$(mktemp)
dns-sd -L "$name" _lyceum._tcp local > "$found" 2>&1 & finder=$!
for i in {1..20}; do sleep 0.5; grep -q "can be reached at" "$found" && break; done
kill $finder 2>/dev/null
port=$(sed -nE 's/.*can be reached at .*:([0-9]+) .*/\1/p' "$found" | head -1)
rm -f "$found"
[[ -n "$port" ]] || { echo "Mediaworks is not serving on $name."; exit 1; }
# The header keeps a web page open on this Mac from doing it.
curl -sS --fail --max-time 10 -H "Mediaworks: restart" "http://127.0.0.1:$port/restart" || { echo "Mediaworks on $name did not take the request."; exit 1; }
echo
