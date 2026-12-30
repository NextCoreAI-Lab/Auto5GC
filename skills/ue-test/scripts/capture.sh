#!/bin/bash
# ue-test packet capture. start before a terminal test, stop after; the pcap is
# the signaling/user-plane evidence. One filter keeps every core protocol and
# drops SSH (22). Captures land in pcaps/ (gitignored), created on demand.
#   capture.sh start [iface] | capture.sh stop
set -u
REPO=$(git rev-parse --show-toplevel 2>/dev/null) || REPO=$(cd "$(dirname "$0")/../../.." && pwd)
DIR="$REPO/pcaps"; mkdir -p "$DIR"; S="$DIR/.capture.state"
# NGAP/S1AP, GTP-U, PFCP, SBI, Diameter (Cx/Rx), SIP, pyHSS REST, IKEv2/NAT-T and ESP (NWu) — never SSH.
F='not port 22 and (sctp port 38412 or sctp port 36412 or udp port 2152 or udp port 8805 or udp port 500 or udp port 4500 or ip proto 50 or tcp port 7777 or tcp port 8000 or tcp port 80 or port 3868 or sctp port 3868 or port 3871 or port 5060 or port 4060 or port 6060 or port 7090 or tcp port 8080)'
case "${1:-}" in
  start)
    if [ -f "$S" ] && kill -0 "$(head -1 "$S")" 2>/dev/null; then
      echo "already running: $(sed -n 2p "$S")" >&2; exit 1
    fi
    P="$DIR/cap-$(date +%Y%m%d-%H%M%S).pcap"
    nohup tcpdump -i "${2:-any}" -U -w "$P" "$F" >/dev/null 2>&1 &
    printf '%s\n%s\n' "$!" "$P" > "$S"; echo "capturing -> $P";;
  stop)
    [ -f "$S" ] || { echo "no capture running"; exit 0; }
    { read -r pid; read -r P; } < "$S"
    kill "$pid" 2>/dev/null
    for _ in $(seq 10); do kill -0 "$pid" 2>/dev/null || break; sleep 0.3; done
    rm -f "$S"; echo "$P ($(tcpdump -r "$P" 2>/dev/null | wc -l) packets)";;
  *) echo "usage: $0 start [iface] | stop" >&2; exit 64;;
esac