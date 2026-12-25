#!/bin/bash
# SMS -> Telegram forwarder via ModemManager. Token/chat from /etc/mous-mi9/secrets.env (NOT in image).
set -u
[ -f /etc/mous-mi9/secrets.env ] && . /etc/mous-mi9/secrets.env
if [ -z "${TELEGRAM_BOT_TOKEN:-}" ] || [ -z "${TELEGRAM_CHAT_ID:-}" ]; then
  echo "secrets.env missing TELEGRAM_BOT_TOKEN/CHAT_ID; idling"; sleep 3600; exit 0
fi
SEEN=/var/lib/mous-mi9/sms-seen; mkdir -p "$(dirname $SEEN)"; touch "$SEEN"
while true; do
  for sms in $(mmcli -m 0 --messaging-list-sms 2>/dev/null | grep -oE "SMS/[0-9]+" ); do
    id=${sms#SMS/}
    grep -qx "$id" "$SEEN" && continue
    body=$(mmcli -s "$id" 2>/dev/null)
    text=$(echo "$body" | sed -n 's/.*text: //p' | head -1)
    number=$(echo "$body" | sed -n 's/.*number: //p' | head -1)
    code=$(echo "$text" | grep -oE '[0-9]{4,8}' | head -1)
    msg="SMS from $number: $text"
    [ -n "$code" ] && msg="[CODE $code] $msg"
    curl -s "https://api.telegram.org/bot$TELEGRAM_BOT_TOKEN/sendMessage" -d "chat_id=$TELEGRAM_CHAT_ID" --data-urlencode "text=$msg" >/dev/null && echo "$id" >> "$SEEN"
  done
  sleep 20
done
