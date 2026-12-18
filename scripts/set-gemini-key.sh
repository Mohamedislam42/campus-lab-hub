#!/usr/bin/env bash
# Runs ON the EC2 instance. Asks for the Gemini API key without echoing it, stores it in .env
# (mode 600) and restarts the app. The key never appears in shell history, logs or the repo.
#   ssh -t -i <key> ec2-user@<ip> /opt/campus-lab-hub/set-gemini-key.sh
set -euo pipefail
cd /opt/campus-lab-hub
read -rsp "Paste the Gemini API key (input hidden), then Enter: " key; echo
# Clean up what terminals add when pasting: bracketed-paste markers, CR, spaces, tabs, quotes.
key=${key//$'\e[200~'/}; key=${key//$'\e[201~'/}
key=$(printf '%s' "$key" | tr -d '\r\n\t "'"'"'')
[ -n "$key" ] || { echo "empty key, nothing changed"; exit 1; }
bad=$(printf '%s' "$key" | tr -d 'A-Za-z0-9._-' | od -An -c | tr -s ' ')
if [ -n "$bad" ]; then
  echo "key still contains unexpected characters:$bad (length ${#key}); nothing changed"; exit 1
fi
[ "${#key}" -ge 30 ] || { echo "that is only ${#key} characters - probably not the key (check what was in the clipboard); nothing changed"; exit 1; }
code=$(curl -s -o /dev/null -w '%{http_code}' -H "x-goog-api-key: $key" https://generativelanguage.googleapis.com/v1beta/models)
[ "$code" = 200 ] || { echo "Google rejected this key (HTTP $code); nothing changed"; exit 1; }
echo "Google accepted the key."
umask 077
grep -v '^GEMINI_API_KEY=' .env > .env.tmp || true
printf 'GEMINI_API_KEY=%s\n' "$key" >> .env.tmp
mv .env.tmp .env
docker compose up -d app >/dev/null
echo "Saved. App restarted with the new key."
