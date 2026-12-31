#!/bin/bash
# ue-test Step 1 + Step 2: detect the RUNNING core(s) and decide whether they can
# run the requested TEST TYPE. The input is the test type, never the core network.
#
#   bash skills/ue-test/scripts/detect-env.sh [entry|vonr|volte|sms]
#
# Exit codes (the caller MUST honour them):
#   0  exactly one running core supports the test  -> its identity is on stdout
#   2  no running core supports the test           -> unsupported message printed, STOP
#   3  several running cores support the test      -> list printed, ASK the user
#   4  no core is running at all                   -> point at core-deploy, STOP
#
# Docker core identity comes from the compose working_dir label, which ends in
# 5gc-deployments/<vendor>/<dir> — the same target vocabulary core-deploy uses.
# Kubernetes SD-Core (namespace sdcore-5g) is also probed and reported as sdcore/6.2.0.
# Terminal containers (srslte / ueransim chains) are ignored, not treated as cores;
# n3iwue shares its core's compose working_dir and is kept for n3iwf/n3iwue probing.
set -u

TEST=${1:-entry}
case "$TEST" in
  entry|attach|registration) TEST=entry ;;
  vonr|VoNR)                 TEST=vonr ;;
  volte|VoLTE)               TEST=volte ;;
  sms|message|SMS)           TEST=sms ;;
  *) echo "unknown test type: $TEST (expected entry|vonr|volte|sms)" >&2; exit 64 ;;
esac

declare -A NFS=()
if command -v docker >/dev/null; then
  while read -r n; do
    [ -n "$n" ] || continue
    wd=$(docker inspect "$n" --format '{{index .Config.Labels "com.docker.compose.project.working_dir"}}' 2>/dev/null)
    # terminal chains are not cores. UERANSIM chains live in ueransim/<core>/, so the
    # working_dir ends in the CORE name, not in "ueransim" — match the path component.
    case "$wd" in */srslte|*/srslte/*|*/ueransim|*/ueransim/*) continue ;; esac
    case "$wd" in *5gc-deployments/*) core=${wd##*/5gc-deployments/} ;; *) continue ;; esac
    # vendors prefix NF names differently: oai-amf, free5gc-amf, amf
    nf=${n#oai-}; nf=${nf#free5gc-}
    NFS[$core]="${NFS[$core]:-} $nf"
  done < <(docker ps --format '{{.Names}}')
fi

# Kubernetes SD-Core (Helm release sdcore-5g in namespace sdcore-5g). Collect Ready
# Deployment and StatefulSet names (upf StatefulSet -> word "upf") so probe()/has() work;
# bare test pods ueransim/dn are Pods, not Deployments/StatefulSets, so never counted.
KUBECTL=""
if [ -x /usr/bin/kubectl ]; then KUBECTL=/usr/bin/kubectl
elif command -v kubectl >/dev/null; then KUBECTL=$(command -v kubectl); fi
if [ -n "$KUBECTL" ]; then
  if [ -z "${KUBECONFIG:-}" ]; then
    for kc in "${HOME:-/root}/.kube/config" /etc/kubernetes/admin.conf; do
      [ -r "$kc" ] && { export KUBECONFIG="$kc"; break; }
    done
  fi
  if [ -n "$($KUBECTL -n sdcore-5g get deploy smf -o jsonpath='{.metadata.name}' 2>/dev/null)" ]; then
    core=sdcore/6.2.0
    while read -r d ready; do
      [ "${ready:-0}" -ge 1 ] 2>/dev/null && NFS[$core]="${NFS[$core]:-} $d"
    done < <($KUBECTL -n sdcore-5g get deploy -o custom-columns='NAME:.metadata.name,READY:.status.readyReplicas' --no-headers 2>/dev/null)
    while read -r s ready; do
      [ "${ready:-0}" -ge 1 ] 2>/dev/null && NFS[$core]="${NFS[$core]:-} $s"
    done < <($KUBECTL -n sdcore-5g get statefulset -o custom-columns='NAME:.metadata.name,READY:.status.readyReplicas' --no-headers 2>/dev/null)
  fi
fi

if [ ${#NFS[@]} -eq 0 ]; then
  echo "⚠️ No core network is currently running"
  echo "Deploy and start a core with the core-deploy skill first, then run the test."
  exit 4
fi

has() { [[ " ${NFS[$1]:-} " == *" $2 "* ]]; }

# capability flags: c5 = 5G SA entry, c4 = 4G entry, ims = IMS voice, sms = SMS over IMS,
# n3 = N3IWF + n3iwue running, vowifi = free5gc/4.3.0-vowifi (entry via n3iwue over NWu only)
probe() {
  local c=$1
  c5=0; c4=0; ims=0; sms=0; n3=0; vowifi=0
  has "$c" amf && has "$c" smf && has "$c" upf && c5=1
  # srsEPC is monolithic: one container holds MME+HSS+SGW-C+SGW-U+PGW
  if { has "$c" mme && has "$c" hss && has "$c" sgwc && has "$c" sgwu; } || has "$c" srsepc; then
    c4=1
  fi
  has "$c" pcscf && has "$c" icscf && has "$c" scscf && has "$c" pyhss && ims=1
  [ $ims -eq 1 ] && has "$c" smsc && sms=1
  has "$c" n3iwf && has "$c" n3iwue && n3=1
  [ "$c" = "free5gc/4.3.0-vowifi" ] && vowifi=1
}

caps() {
  local r=""
  if [ $vowifi -eq 1 ]; then
    # CSCFs run, but n3iwue has no SIP/SMS client and coresimrunner voice uses NR RAN
    [ $c5 -eq 1 ] && [ $n3 -eq 1 ] && r="$r entry(n3iwue-vowifi internet+ims)"
  else
    [ $c5 -eq 1 ] && r="$r entry(5G)"
    [ $n3 -eq 1 ] && r="$r entry(n3iwue-internet)"
    [ $c4 -eq 1 ] && r="$r entry(4G)"
    [ $ims -eq 1 ] && r="$r IMS-voice"
    [ $sms -eq 1 ] && r="$r SMS"
  fi
  echo "${r# }"
}

# Report only what the REQUESTED test needs and this core lacks.
missing() {
  local r=""
  local no5="5G entry (no amf/smf/upf)"
  local no4="4G entry (no mme/hss/sgwc/sgwu, and no monolithic srsepc)"
  local noims="IMS voice (no pcscf/icscf/scscf/pyhss)"
  local nosms="SMS (no smsc)"
  if [ $vowifi -eq 1 ]; then
    case $TEST in
      entry)
        [ $c5 -eq 0 ] && r="$r; $no5"
        [ $n3 -eq 0 ] && r="$r; n3iwue NWu entry (no running n3iwf/n3iwue)" ;;
      vonr)  r="VoNR / SIP client over NWu (n3iwue is PDU-only; coresimrunner vonr uses NR RAN)" ;;
      volte) r="$no4; IMS voice over NWu (n3iwue has no SIP client)" ;;
      sms)   r="SMS over IMS on NWu (n3iwue has no SIP/SMS client; coresimrunner sms uses NR/4G RAN)" ;;
    esac
    echo "${r#; }"
    return
  fi
  case $TEST in
    entry)
      [ $c5 -eq 0 ] && [ $c4 -eq 0 ] && r="$r; $no5; $no4" ;;
    vonr)
      [ $c5 -eq 0 ] && r="$r; $no5"
      [ $ims -eq 0 ] && r="$r; $noims" ;;
    volte)
      [ $c4 -eq 0 ] && r="$r; $no4"
      [ $ims -eq 0 ] && r="$r; $noims" ;;
    sms)
      [ $sms -eq 0 ] && r="$r; $nosms"
      [ $c5 -eq 0 ] && [ $c4 -eq 0 ] && r="$r; $no5; $no4" ;;
  esac
  echo "${r#; }"
}

supports() {
  case $TEST in
    entry)
      if [ $vowifi -eq 1 ]; then [ $c5 -eq 1 ] && [ $n3 -eq 1 ]
      else [ $c5 -eq 1 ] || [ $c4 -eq 1 ]; fi ;;
    vonr)  [ $vowifi -eq 0 ] && [ $c5 -eq 1 ] && [ $ims -eq 1 ] ;;
    volte) [ $vowifi -eq 0 ] && [ $c4 -eq 1 ] && [ $ims -eq 1 ] ;;
    sms)   [ $vowifi -eq 0 ] && [ $sms -eq 1 ] && { [ $c5 -eq 1 ] || [ $c4 -eq 1 ]; } ;;
  esac
}

ok=()
for c in "${!NFS[@]}"; do
  probe "$c"
  supports && ok+=("$c")
done

if [ ${#ok[@]} -eq 0 ]; then
  echo "⚠️ The running environment does not support this test"
  echo "Requested test: $TEST"
  for c in "${!NFS[@]}"; do
    probe "$c"
    echo "Running environment: $c (${NFS[$c]# })"
    echo "Missing capability: $(missing)"
    echo "Available here: $(caps)"
  done
  exit 2
fi

if [ ${#ok[@]} -gt 1 ]; then
  echo "Several running cores support $TEST — specify one:"
  for c in "${ok[@]}"; do
    probe "$c"
    echo "  $c — $(caps)"
  done
  exit 3
fi

c=${ok[0]}
probe "$c"
echo "$c"
echo "capabilities: $(caps)" >&2
exit 0