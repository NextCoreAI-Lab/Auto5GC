---
name: ue-test
description: Run terminal/UE-level tests against the CURRENTLY RUNNING 4G/5G core. The input is the TEST TYPE (entry / vonr / volte / sms), NOT the core network - detect the running environment from docker compose labels or Kubernetes namespace sdcore-5g, derive its capability from the running NFs, then route to the matching terminal. Standard network entry uses UERANSIM (5G SA Docker chains, or SD-Core Kubernetes T10), the srsRAN srslte ZMQ chain (LTE/4G, srsEPC), or n3iwue over N3IWF (free5gc N3IWF / 4.3.0-vowifi VoWiFi); VoNR/VoLTE voice and SMS over IMS use coresimrunner on free5gc/open5gs. Subscription provisioning also via coresimrunner (SD-Core SimApp self-provisions). If the running environment cannot support the requested test, print that it is unsupported and stop. Outputs a per-item pass/fail checklist table with checkmarks and supports running any single item. Use when the user asks to test network entry, attach, registration, VoNR, VoLTE, dial, voice, or SMS/message.
---

# Terminal Testing against 4G/5G Cores

## Prerequisites

- Core deployed and verified via the `core-deploy` skill: Docker cores via `docker ps` and
  `ss -lntp | grep -E '38412|36412'`; Kubernetes SD-Core via `kubectl -n sdcore-5g get pods`
  (`KUBECONFIG=/etc/kubernetes/admin.conf` + `/usr/bin/kubectl` if shadowed; no host 38412).
- Terminal chains: srsRAN from `5gc-deployments/srslte/` (compose + `env/<target>.env`; srsepc has a
  self-contained compose), UERANSIM from `5gc-deployments/ueransim/<core>/`. `n3iwue` runs in the core
  compose's own `n3iwue` container (no chain compose). Assets, configs and per-target IPs:
  [reference.md](reference.md).
- `coresimrunner` does provisioning (T1/T1d) **and** IMS (T6/T7/T8) on free5gc/open5gs only, always
  with full CLI flags. Install and version caveat: [reference.md](reference.md).
- One chain per family at a time (srsRAN chains share names/ports — `down` the running one first).
  Core stacks start without terminal containers, so a running core never blocks a chain.
- Paths are repository-root relative; resolve at run time with `REPO=$(git rev-parse --show-toplevel)`.

## Invocation Inputs

**The input is the TEST TYPE, not the core network.** Never ask which core to test — detect the running
environment first, then decide whether it can run the requested test.

| Test type | Accepted wording | What it does |
|---|---|---|
| `entry` | attach / registration / network entry / entry test | standard network entry + user-plane data path |
| `vonr` | VoNR / 5G voice / 5G dial / 5G call | IMS voice over 5G SA (SIP REGISTER + INVITE) |
| `volte` | VoLTE / 4G voice / 4G dial / 4G call | IMS voice over 4G (IMS PDN + SIP REGISTER + INVITE) |
| `sms` | message / SMS / MO SMS | SMS over IMS (TS 24.341), no voice call |

Optional modifiers: an **item ID** (T1..T10) to run a single step; an explicit **RAT or terminal** name
(overrides the routing below); an explicit **target** (honoured only when the user names one — otherwise
detect). No test type named → default to `entry`. ENDC/NR bring-up via srslte remains T4 (⚠️ known gaps).

### Step 1 — Detect the running environment (mandatory, before any test)

Run the detector with the **test type** as its only argument:

```bash
bash skills/ue-test/scripts/detect-env.sh <entry|vonr|volte|sms>
```

It probes Docker compose cores AND Kubernetes SD-Core (namespace `sdcore-5g` → identity `sdcore/6.2.0`),
prints the detected core identity on stdout, and exits with a code you MUST honour:

| Exit | Meaning | Action |
|---|---|---|
| `0` | exactly one running core supports the test | use it; its identity is on stdout |
| `2` | no running core supports it | it already printed the Step 3 unsupported message — **STOP** |
| `3` | several running cores support it | it printed the list — **ask** the user which one |
| `4` | no core running at all | point at `core-deploy` — **STOP**, never deploy a core yourself |

It reads Docker compose `working_dir` labels (`5gc-deployments/<vendor>/<dir>`), or Ready K8s Deployment/StatefulSet
NFs in `sdcore-5g` (`deploy/smf` required; bare test pods ignored) → `sdcore/6.2.0` — never guess from image names.
To inspect Docker candidates manually (`kubectl -n sdcore-5g get deploy,statefulset` for K8s):

```bash
docker ps --format '{{.Names}}' | while read -r n; do
  printf '%s\t%s\n' "$n" \
    "$(docker inspect "$n" --format '{{index .Config.Labels "com.docker.compose.project.working_dir"}}')"
done
```

- **Ignore terminal containers** (`srsenb_zmq`, `srsue_zmq`, `nr_gnb`, `nr_ue`, `ueransim`, `gnb*`).
  ⚠️ UERANSIM chains live in `ueransim/<core>/`, so their working_dir ends in the **core name**
  (`…/ueransim/open5gs`), not in `ueransim` — filter on the path *component*, not the suffix.
  srsRAN chains end in `…/srslte`.
- Group the remaining containers by working_dir → one candidate per running core.
- **Several cores running** is normal (srsepc keeps S1AP inside its own netns, so it coexists with a
  host-published free5GC/Open5GS). Keep only the cores that support the requested test — that is
  what turns exit 3 into exit 0. Never pick silently.

### Step 2 — Derive capability from the RUNNING containers

Probe container names, not directory names — an exited NF means the capability is genuinely absent.
Use `docker ps` (running only), never `docker ps -a`.

**Match by NF suffix, not by exact name.** Vendors prefix differently: open5gs/srslte use bare names
(`amf`), OAI uses `oai-amf`, free5gc `4.3.0-vonr` uses `free5gc-amf`. Strip a leading `oai-` /
`free5gc-` before comparing.

| Capability | Required running containers |
|---|---|
| 5G SA entry | `amf` + `smf` + `upf` |
| 4G entry | `mme` + `hss` + `sgwc` + `sgwu` — **or the single monolithic `srsepc`** |
| N3IWF / VoWiFi entry | 5G SA entry + `n3iwf` + `n3iwue` (in the core compose) |
| IMS voice | `pcscf` + `icscf` + `scscf` + `pyhss` |
| SMS over IMS | IMS voice + `smsc` |

⚠️ **srsEPC is monolithic**: one `srsepc` container runs MME + HSS + SGW-C + SGW-U + PGW internally,
so there are no separate `mme`/`hss`/`sgwc`/`sgwu` containers to find. A running `srsepc` **does**
satisfy 4G entry. It has no IMS at all, so `vonr`/`volte`/`sms` stay unsupported there.

| Test type | Needs | Terminal / tool | Item |
|---|---|---|---|
| `entry` on free5gc with `n3iwf` + `n3iwue` running (`4.3.0-vowifi`, `4.2.3-n3iwf`, or explicit `n3iwue` modifier) | N3IWF / VoWiFi entry | **n3iwue** (core compose container `n3iwue`) | T9 |
| `entry` on Kubernetes SD-Core (`sdcore/6.2.0`) | 5G SA entry in ns `sdcore-5g` | UERANSIM K8s bare pods (`ueransim/sdcore/`) | **T10** (no T1) |
| `entry` on a 5G core (NR RAN, no N3IWF route above) | 5G SA entry | UERANSIM (`ueransim/<core>/`) | T1 → T5 |
| `entry` on a 4G core | 4G entry | srsRAN srslte chain | T1 → T2 (open5gs) / T3 (srsepc) |
| `vonr` | 5G SA entry + IMS voice | **coresimrunner** `--mode vonr` | T6 |
| `volte` | 4G entry + IMS voice | **coresimrunner** `--mode volte` | T7 |
| `sms` | IMS voice + `smsc`, plus 5G or 4G entry | **coresimrunner** `--mode vonr`/`volte` + `--skip-call --sms-text …` | T8 |

`sms` is **not a separate coresimrunner mode** — it rides on vonr/volte and fires only when `--sms-text`
is set; `--skip-call` suppresses the voice call. Pick `vonr` on a 5G core, `volte` on a 4G core.
coresimrunner drives **free5gc and open5gs only** — never OAI or srsEPC (no WebUI, no IMS). `n3iwue` (T9)
drives NWu over N3IWF — never start srslte/UERANSIM chains for it, and never substitute coresimrunner
`vonr`/`sms` on `4.3.0-vowifi` (those use NR RAN, not NWu, and `n3iwue` has no SIP client).
On `sdcore/6.2.0` (K8s): `entry` goes straight to **T10** (skip T1/T1d and Docker UE chains — SimApp pre-provisions);
`vonr`/`volte`/`sms` are unsupported (no IMS) → exit 2 as `⚠️ N/A`.

Reference matrix (what the curated stacks actually contain — always re-confirm against Step 2):

| Environment | entry | vonr | volte | sms |
|---|---|---|---|---|
| `free5gc/4.3.0-vonr` | ✅ 5G | ✅ | ❌ no MME | ✅ via vonr |
| `free5gc/4.3.0-vowifi` | ✅ via n3iwue (T9: Internet + IMS; stock binary limited — see T9) | ❌ n3iwue has no SIP client | ❌ no MME / no NWu SIP | ❌ n3iwue has no SIP client |
| `free5gc/4.2.3-n3iwf` | ✅ via n3iwue (T9: standalone Internet) | ❌ no IMS | ❌ no MME | ❌ no IMS |
| `free5gc/` other (4.2.x, 4.3.0, `-tngf`, `-ulcl`, latest) | ✅ 5G | ❌ no IMS | ❌ | ❌ |
| `open5gs/vonr-*`, `open5gs/master/553bcc6` | ✅ 5G | ✅ | ❌ no MME | ✅ via vonr |
| `open5gs/volte-2.8.0`, `-asan`, `-kamailio-6.1.6` | ✅ 4G | ❌ no AMF | ✅ | ✅ via volte |
| `open5gs/vowifi-2.8.1` | ✅ 4G | ❌ no AMF | ✅ verified | ✅ via volte |
| `oai/*` | ✅ 5G (`oai-amf`/`oai-smf`/`oai-upf`) | ❌ | ❌ | ❌ |
| `srsepc` | ✅ 4G (monolithic `srsepc`) | ❌ | ❌ | ❌ |
| `sdcore/6.2.0` (K8s ns `sdcore-5g`) | ✅ 5G via T10 (K8s UERANSIM) | ❌ no IMS | ❌ | ❌ |

### Step 3 — Unsupported environment: print and STOP

If the detected core lacks a required capability, do **not** test, do **not** deploy another stack, do
**not** substitute a different test. `detect-env.sh` exits `2` and prints exactly this shape — relay
it verbatim and stop:

```
⚠️ The running environment does not support this test
Requested test: volte
Running environment: free5gc/4.2.3-tngf (amf smf upf nrf ausf udm udr nssf pcf chf nef tngf webui mongodb)
Missing capability: 4G entry (no mme/hss/sgwc/sgwu, and no monolithic srsepc); IMS voice (no pcscf/icscf/scscf/pyhss)
Available here: entry(5G)
```

In the result checklist this is `⚠️ N/A` with the reason — never `❌ fail`.

## Terminal Toolbox

| Terminal | Covers | Assets (in-repo) |
|---|---|---|
| srsRAN (srslte) ZMQ chain | **LTE/4G default** — attach, EPS bearer, E2E data; srsEPC attach; ENDC/5G bring-up (partial) | `srslte/docker-compose-srsran-{4g,endc}.yaml` + `srslte/env/<target>.env`; srsEPC target also has a self-contained `srslte/docker-compose-srsepc-4g.yaml` |
| UERANSIM (NR) | **5G default** — 5G SA registration + PDU session + data path | `ueransim/<core>/nr-gnb.yaml` + `nr-ue.yaml` (containers `nr_gnb`/`nr_ue`, image `docker_ueransim:v3.2.8`); `ueransim/oai/docker-compose-ueransim-vpp.yaml`; free5gc also ships a built-in `ueransim` container |
| coresimrunner | Provisioning (T1/T1d) **and IMS testing** — VoNR (T6), VoLTE (T7), SMS over IMS (T8). free5gc/open5gs only. Runs as a **host process**, no chain containers | full CLI flags (a packaged base env still supplies `AMF`/template keys); per-target parameter table in reference.md |
| n3iwue (free5GC NWu UE) | **N3IWF / VoWiFi entry over NWu** — T9: `4.3.0-vowifi` simultaneous Internet + IMS PDU sessions, `4.2.3-n3iwf` standalone Internet only. No SIP/RTP client | idle container `n3iwue` (`free5gc/n3iwue:latest`) in the core compose; binary `/n3iwue/n3iwue`, config `/n3iwue/config/n3ue.yaml` bind-mounted from `n3uecfg.yaml` |
| UERANSIM on Kubernetes (SD-Core) | **5G SA entry + data path on SD-Core K8s** — T10 only | `ueransim/sdcore/ueransim.yaml`: bare Pods `ueransim` (`gnb`+`ue`) and `dn` on NADs `access-net`/`core-net`, image `docker_ueransim:v3.2.8` |

## Test Catalog

**(T1) Provision subscriptions** (coresimrunner WebUI/Webconsole API) — open5gs any / free5gc.
  - open5gs: `coresimrunner --mode provision --core-network open5gs --count 5 --core-address 172.22.0.1 --webui-port 9999 --username admin --password 1423 --plmn 46009 --initial-imsi-index 1 --ki 12341234123412341234123412340000 --opc 71a121bb69baf3c0cc53fb5038a0131f --enable-ims`
  - free5gc: `coresimrunner --mode provision --core-network free5gc --count 5 --core-address 10.100.200.1 --webui-port 5000 --username admin --password free5gc --plmn 20893 --initial-imsi-index 1 --ki 8baf473f2f8fd09487cccbd7097c6862 --opc 8e27b6af0e692e750f32667a3b14605d` (no `--enable-ims`; `--webui-port 5000` mandatory — default is 9999).
  - Pass: `Provisioned N/N`. Provisioning is via the WebUI API — no MongoDB setup needed; the optional
    mongo cross-check and the benign `Failed: N/N` pyHSS note are in [reference.md](reference.md).

**(T1d) Delete N / delete-ALL subscriptions** — open5gs / free5gc.
  - Repeat the T1 parameters with `--delete` (same `--count`/`--initial-imsi-index` range);
    `--delete-all` empties everything and is **open5gs only** (ignores `--count`).
  - Pass: deletion confirmations; re-check with the T1 query.

**(T2) 4G LTE attach: EPS bearer + E2E data** — open5gs 4G stacks (vowifi-2.8.1; MME 172.22.0.9).
  - `docker compose -f docker-compose-srsran-4g.yaml --env-file env/open5gs-4g.env up -d`, then the checks below.
  - Pass: per checklist; UE `tun_srsue` gets an IP and pings the core pool gateway.

**(T3) srsEPC attach + user-plane** — srsepc (core-only stack).
  - Core: `cd 5gc-deployments/srsepc && docker compose up -d` (see core-deploy). Chain:
    `docker compose -f docker-compose-srsepc-4g.yaml up -d` (no `--env-file` needed; `env/srsepc.env`
    still overrides). SGi NAT + the UE default route are automatic (mounted hooks, no extra step).
  - Pass: `docker logs srsue_zmq` → "Network attach successful. IP: 10.60.0.2";
    `docker exec srsue_zmq ping -I tun_srsue -c 4 10.60.0.1` → 0% loss;
    `docker exec srsue_zmq ping -c 10 1.1.1.1` → 0% loss.

**(T4) ENDC/5G chain bring-up** (gnb_zmq + ue_5g_zmq) — any (see reference).
  - `docker compose -f docker-compose-srsran-endc.yaml --env-file env/open5gs-endc.env up -d`.
  - Pass: ⚠️ NOT yet working end-to-end (reference.md Known Gaps); report ⚠️ with evidence.

**(T5) 5G SA registration + PDU session** (UERANSIM) — open5gs vonr / free5gc / oai.
  - From `5gc-deployments/ueransim/<core>/`: `docker compose -f nr-gnb.yaml up -d && docker compose -f nr-ue.yaml up -d`.
    free5gc alt (built-in container): `docker exec -it ueransim ./nr-ue -c config/uecfg.yaml`.
    oai: `docker compose -f ueransim/oai/docker-compose-ueransim-vpp.yaml up -d`.
  - Pass: gNB `UE connected (total: 1)`; UE `Registration complete`; PDU-session IP on `uesimtun`;
    `ping -I uesimtun <pool-gw>`.

**(T6) VoNR — IMS voice over 5G SA** — open5gs `vonr-*`/`master`, free5gc `4.3.0-vonr`.
  - `coresimrunner --mode vonr --core-network <open5gs|free5gc> --plmn <PLMN> --imsi <15-digit IMSI> --ki <KI> --opc <OPc> --gnb-address <host routable IP> --core-address <core bridge gateway> --tac 000001 --pcscf-ip <PCSCF_IP> --pcscf-port 5060 --caller-phone <A> --callee-phone <B>`
  - Pass: REGISTER → 401 → AKAv1-MD5 → `SIP REGISTER successful!`; INVITE → 100/180/`200 OK - Call answered!` → ACK; summary `SIP REGISTER: OK`.

**(T7) VoLTE — IMS voice over 4G** — open5gs `volte-2.8.0*`, `vowifi-2.8.1`.
  - `coresimrunner --mode volte --core-network open5gs --plmn <PLMN> --imsi <IMSI> --ki <KI> --opc <OPc> --enb-address <host routable IP> --core-address <core bridge gateway> --enb-id 1 --enb-cell-id 1000000 --tac 0001 --apn internet --ims-apn ims --imeisv 4370816125816151 --pcscf-port 5060 --caller-phone <A> --callee-phone <B>`
  - Pass: attach + second IMS PDN; REGISTER → 200 OK; INVITE → `200 OK - Call answered!`; SGW-U S1-U endpoint learned from E-RAB.

**(T8) SMS over IMS** (MO, TS 24.341) — same as T6/T7, plus a running `smsc`.
  - The T6 or T7 command **plus** `--skip-call --smsc <SMSC number> --sms-text "<text>"` (optional `--sms-dest <number>`).
  - Pass: `Phase 4: SMS over IMS (SIP MESSAGE)` → RP-DATA → `SMS accepted by SMSC (200 OK)`; summary `SMS over IMS: OK`.

**(T9) N3IWF untrusted non-3GPP entry via n3iwue** — free5gc `4.3.0-vowifi` (VoWiFi: Internet + IMS) / `4.2.3-n3iwf` (standalone Internet only).
  - Prereqs: `amf`/`smf`/`upf`/`n3iwf`/`n3iwue` running (container `n3iwue` idles at `sleep infinity`), host `gtp5g` loaded; UE subscriber provisioned (T1, Ki/OPc matching `n3uecfg.yaml`; on `4.3.0-vowifi` UDM `smData` must include `ims` on slice `1-010203`). Never start srslte/UERANSIM chains.
  - Run: `docker exec -d -w /n3iwue n3iwue ./n3iwue` (cwd `/n3iwue`). Config is always `/n3iwue/config/n3ue.yaml` — `-c` and `-h` are **ignored** (never run `-h` to "check help": it attaches!). Logs go to `/n3iwue/n3ue.log`, NOT `docker logs`.
  - Pass — `4.3.0-vowifi` (needs **both** `internet` and `ims` PDU sessions up simultaneously):
    - NAS Registration Accept, then PDU sessions in both `10.60.0.0/16` (`internet`) and `10.62.0.0/16` (`ims`) on slice `1-010203` (`PDU Address:` + `PduSession Created` in `/n3iwue/n3ue.log`, two distinct GRE interfaces in two VRFs `vrf-pdu-*` — see `reference.md`).
    - `docker exec n3iwue ping -I <internet-gretun-iface> -c 3 8.8.8.8` → 0% loss; on the `ims` GRE interface check reachability to P-CSCF `docker exec n3iwue ping -I <ims-gretun-iface> -c 3 10.100.200.27` (use `ping -I <iface>`, never `ip vrf exec` — cgroup fs is read-only).
    - ⚠️ **Stock `n3iwue` limitation**: the stock binary hardcodes DNN `"internet"` and only requests `SmPolicy[0]` once — adding `ims` to `SmPolicy` (already present in `4.3.0-vowifi/config/n3uecfg.yaml`) is **not** enough. On the stock binary report `⚠️` partial (`internet` verified, `ims` blocked by stock `n3iwue`), never ✅. Full dual-session pass needs a patched `n3iwue` **image build only** (never edit source in repo — patch points in `reference.md`).
  - Pass — `4.2.3-n3iwf` (**standalone Internet only** — keep `ims` out of shared `free5gc/config/n3uecfg.yaml`):
    - NAS Registration Accept, **one** `internet` PDU session (`10.60.0.0/16`, slice `1-010203`) on `gretun-id-*-1` (`vrf-pdu-1`); `docker exec n3iwue ping -I <gretun-iface> -c 3 8.8.8.8` → 0% loss. No `ims` session expected (SMF/UPF have no `ims` DNN).
  - Exact parameters, log/link mapping, SQN write-back and cleanup: [reference.md](reference.md).

**(T10) SD-Core Kubernetes entry + 5G user-plane (single-ping pass)** — `sdcore/6.2.0` (`kubectl -n sdcore-5g`).
  - Prereq: SD-Core core Ready via `core-deploy` (`upf-0` `4/4`); skip T1 (SimApp pre-provisioned). On fresh containerd load `docker_ueransim:v3.2.8` via `ctr` first ([reference.md](reference.md)).
  - From repo root (NADs `access-net`/`core-net` must exist from Helm): `kubectl apply -f 5gc-deployments/ueransim/sdcore/ueransim.yaml && kubectl -n sdcore-5g wait --for=condition=Ready pod/ueransim pod/dn --timeout=120s`. After YAML/ConfigMap changes delete bare pods first (`kubectl -n sdcore-5g delete pod ueransim dn --ignore-not-found --wait=true`).
  - Pass — ONE command suffices (`-I uesimtun0` mandatory, unbound ping exits Flannel `eth0`): `kubectl -n sdcore-5g exec ueransim -c ue -- ping -I uesimtun0 -c 5 8.8.8.8` → `5 received`, `0% packet loss`. If it fails right after Ready, wait ~15 s and retry once; triage: [reference.md](reference.md).

IMS items (T6/T7/T8) run as a **host process** — do not start the srslte/UERANSIM chains for them.

- The IMS subscriber must already exist: open5gs via T1 `--enable-ims`; on free5gc `--enable-ims` is a
  no-op, so the stack's own pyHSS must already hold it.
- Single-UE model: the simulator answers the terminating leg in-process, so `--callee-phone` must equal
  `--caller-phone` (the UE's own MSISDN). A different, unregistered number gets `404 Not Found`.
- `--smsc` accepts a number or a full `sip:`/`tel:` URI; vowifi's SMSC alias is a hostname
  (`sip:smsc.ims.mnc009.mcc460.3gppnetwork.org`), not a number.
- Per-target PLMN/keys/IPs, P-CSCF discovery, hex `--tac`, MSISDN/SMSC values, host-vs-bridge addresses,
  failure signatures and the verification status: [reference.md](reference.md).

T2 attach checks (in order):

```bash
docker logs srsenb_zmq | tail -5        # eNodeB started; User 0x.. connected
docker logs srsue_zmq  | tail -8        # Found PLMN Id=46009, TAC=1 → RRC Connected → "Network attach successful. IP: <ue-ip>"
docker exec srsue_zmq ip -o addr | grep tun_srsue          # UE bearer IP (open5gs pool 172.28.0.x)
docker exec srsue_zmq ping -I tun_srsue -c 3 <pool-gw>     # E2E: UE→eNB GTP-U→SGW-U/UPF→SGi/pool gw (172.28.0.1 for vowifi)
docker logs mme | tail -5               # "Attach complete (imsi ...)"
```

## Running Items

- **Detect first.** Run `scripts/detect-env.sh <test type>` even when a target is named; report the
  detected environment in the Summary. Exit 2/4 → stop, 3 → ask.
- **Auto-capture.** `scripts/capture.sh start` before the test, `stop` after; the pcap lands in `pcaps/`
  (gitignored). One filter keeps NGAP/S1AP, GTP-U, PFCP, SBI, Diameter, SIP, pyHSS, IKEv2 (`500`/`4500`) and
  IPsec ESP (`ip proto 50`), and drops SSH (22). For T9 NWu traffic between containers on `br-free5gc`,
  capturing on that bridge (or `any`) sees both IKE/ESP and unencrypted N2/N3/PFCP.
- **Only requested items.** Mark the rest `➖ skipped`. Don't restart/redeploy NFs; if a stack is
  degraded, report and stop (repair only on request).
- **Tear down the chain afterwards**, leaving the core as found: srsRAN
  `docker compose -f docker-compose-srsran-4g.yaml down`; UERANSIM
  `docker compose -f nr-ue.yaml down && docker compose -f nr-gnb.yaml down`;
  T10: `kubectl -n sdcore-5g delete pod ueransim dn` (bare test/DN pods only — never `helm uninstall` or restart NFs unless asked).
- **T6/T7/T8 run on the host** (no chain containers) — nothing to tear down; keep provisioned
  subscribers unless asked to remove them.
- **T9 cleanup** (leave the core `n3iwue` container running idle at `sleep infinity`):
  `docker exec n3iwue pkill -TERM -x n3iwue` (SIGTERM triggers NAS deregistration; never `pkill -f`,
  which kills the invoking `sh -c` too), wait ~5 s until `pgrep -x n3iwue` is empty, then
  `docker exec n3iwue bash /n3iwue/clean.sh` to flush xfrm state/policy and delete GRE/XFRM/VRF links
  (SIGTERM alone does not remove links). Expect `Security.SQN` in the mounted host `n3uecfg.yaml` to
  advance — `n3iwue` writes it back on AKA; do not revert user's edits blindly.

## Result Checklist (mandatory output format)

```markdown
| # | Item | Result | Key evidence |
|---|------|--------|--------------|
| T1 | subscription provisioning | ✅ | mongo: imsi-460090000000001..005, K/OPc match |
| T2 | 4G LTE attach | ✅ | PLMN 46009/TAC 1, attach successful IP 172.28.0.3, ping 172.28.0.1 3/3 0% loss |
| T4 | ENDC chain | ⚠️ | gNB NG setup OK; UE PBCH-MIB CRC failed (sync unresolved) |
| T7 | VoLTE dial | ⚠️ N/A | running environment free5gc/4.2.3-tngf has no mme/pcscf/pyhss — volte unsupported |

**Summary**: 2 passed / 0 failed / 2 N-A / 0 skipped — detected environment: open5gs/vowifi-2.8.1 @ MME 172.22.0.9
```

Verdicts: ✅ pass · ❌ fail (attach the deciding error) · ⚠️ N/A (unsupported/blocked — cite reason) ·
➖ skipped (not requested). Always end with the Summary line naming the **detected** environment, and
state the requested test type. An unsupported environment is ⚠️ N/A, never ❌.

## Failure Triage (before declaring fail)

- `container name "/srsenb_zmq" already in use` — another chain is up; bring it down first.
- UE stuck at `Attaching UE...`, no "Found Cell" — ZMQ/eNB dead; `docker logs srsenb_zmq` must show
  "eNodeB started", check the 2000/2001 listeners.
- `Found PLMN Id` ≠ expected — env MCC/MNC wrong (open5gs 460/09, srsepc 001/01).
- Auth reject / `MAC failure` — UE1_KI/UE1_OP ≠ DB; compare the `mongosh open5gs` security block (OPc → UE1_OP).
- Attach OK but ping 100% loss — SGW-U advertises host IP, 2152 unpublished; vowifi yaml publishes
  `2152:2152/udp`; check `ss -lnup | grep 2152` inside sgwu.
- ENDC `Error deriving NR cell parameters` — radio params; fixed in config (n_prb=50, arfcn 368480,
  coreset0_idx=8), see reference.
- ENDC `Failed to initiate NG connection` — gnb_zmq needs a 5G AMF, not an MME; point AMF_IP at a vonr AMF.
- smsc `Exited (1)` at deploy — mysql init race; `docker restart smsc`.
- UE `ping 8.8.8.8` "works" — false positive via the eth0 default route; bind tests to the tunnel
  (`ping -I tun_srsue`) and prove the bearer with the auto-capture pcap (`capture.sh`, udp 2152).
- srsEPC attach + SGi ping OK but internet 100% loss — no MASQUERADE for the UE pool in the SPGW netns;
  check `docker logs srsepc` for `[sgi-nat] MASQUERADE ... installed`; never add host routes.
- `mme/hss/... Exited (127)` `/mnt/<nf> not found` — wrong image; volte-2.8.0 needs baked 4G configs
  (absent here); use vowifi-2.8.1 (`v2.8.1-embedded`).
- T6/T7 GTP-U recv shows our own REGISTER — UPF/SGW-U advertises host IP with nothing on 2152; fix
  `*_ADVERTISE_IP` or publish 2152/udp.
- T6/T7 REGISTER reaches P-CSCF but no 401 — pcscf lost its UE-subnet return route; add
  `172.28/29.0.0/16 via <UPF_IP>` inside pcscf.
- T6/T7 ICMP port-unreachable after REGISTER — P-CSCF not on 5060 (Kamailio down); `docker logs pcscf`.
- T7 attach + E-RAB OK but `ims_pdn=False` — ESM NAS rides inside E-RAB items (TS 36.413); needs v1.4.0
  (`--help` lists volte).
- T6/T7 free5gc REGISTER sent, no 401 — VoNR didn't learn P-CSCF (defaulted 172.22.0.21); pass
  `--pcscf-ip 10.100.200.27 --pcscf-port 5060`.
- T6/T8 free5gc never authenticates — pyHSS lacks the IMS subscriber (free5gc impl can't provision it);
  verify the stack's own pyHSS seeding.
- T9 `docker logs n3iwue` empty — normal: `n3iwue` logs to `/n3iwue/n3ue.log`; tail that file.
- T9 only `internet` comes up on `4.3.0-vowifi` — stock `n3iwue` hardcodes DNN `"internet"` and uses only
  `SmPolicy[0]` once; not a `n3uecfg.yaml` problem. `ims` is already in that file — see T9 / `reference.md`.
- T9 `Unknown NAS Message Type: 84` right after Registration Complete — benign: `84` = `0x54` 5GMM
  Configuration Update Command sent by free5GC AMF; stock `n3iwue` has no handler case for it. PDU
  establishment still proceeds — do not confuse it with a PDU session reject (those arrive inside
  `DLNASTransport` `0x68`, which IS handled).
- T9 `ping fail ... mkdir failed for /sys/fs/cgroup/vrf: Read-only file system` — built-in
  `TestConnectivity` runs `ip vrf exec`, which always fails in this container; `ip vrf exec` from a
  shell fails the same way. Test with `ping -I <gretun-iface>` (device bind needs no cgroup).
- T9 `SetupGreTunnel ... file exists`, duplicate `ipsec-*`/`vrf-pdu-*`, or IKE timeout on immediate re-run
  — previous `n3iwue` still running or links left from `SIGKILL`/abrupt exit; run the T9 cleanup sequence
  before restarting, and clean UDM/AMF stale non-3GPP registration only via normal deregistration.
- T9 PDU session rejected / `UE IP pool exhausted` in SMF — `gtp5g` missing on host or UPF restarted after
  SMF (`forwarder: gtp5g` on both `4.3.0-vowifi` and `4.2.3-n3iwf`); deployment-side fix is in `core-deploy`
  reference.md (`gtp5g` + UPF restart + SMF restart). Do not restart NFs without user approval.
- T10 plain `ping 8.8.8.8` works but `ping -I uesimtun0 8.8.8.8` fails — unbound ping uses `eth0` source IP
  and exits Flannel; judge ONLY `-I uesimtun0` pings (details in reference.md).
- T10 PDU Session Establishment Reject / SMF `cause [72]` — PFCP association lost (`pfcp-agent` 15 s idle timeout).
  Deployment-side fix in `core-deploy` reference.md (`smf` first, `upf-adapter` last, only with user approval), then recreate `ueransim`/`dn`.
- T10 `ContainerCreating` — NADs `access-net`/`core-net` missing (apply T10 manifest after Helm) or host
  `n3-dummy`/`n6-dummy` missing after reboot (`5gc-deployments/sdcore/6.2.0/host-n3-n6-dummy.sh`).

## Notes

- UE credentials live in `env/<target>.env` (`UE1_IMSI/KI/OP`) and MUST match the provisioned
  subscriber / user_db.csv row; srsUE is single-UE per container — multi-UE needs extra config copies.
- UE/eNB runtime logs land in `5gc-deployments/srslte/config/ue.log` and `enb.log`.
- For per-target parameters, verified evidence and the ENDC/5G gap analysis, see [reference.md](reference.md).
