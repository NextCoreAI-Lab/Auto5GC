---
name: ue-test
description: Run terminal/UE-level registration and data-path tests against deployed 4G/5G cores; the RAT in the request picks the terminal - 5G SA uses UERANSIM (preferred; free5gc/open5gs/oai NR chains), LTE/4G uses the srsRAN (srslte) ZMQ chain (attach, EPS bearer, E2E ping, srsEPC, ENDC/5G bring-up); subscription provisioning via coresimrunner. Outputs a per-item pass/fail checklist table with checkmarks and supports running any single item. Use when the user asks to test a core, run UE/terminal attach tests, verify network entry, or produce a test report. IMS dial/SMS is not covered (no IMS client in the simulators).
---

# Terminal Testing against 4G/5G Cores

## Prerequisites

1. Target core deployed and verified (use the `core-deploy` skill). Confirm with `docker ps` and
   `ss -lntp | grep -E '38412|36412'`.
2. Test-chain assets (in-repo): `5gc-deployments/srslte/docker-compose-srsran-{4g,endc}.yaml` +
   `5gc-deployments/srslte/env/<target>.env` (srsRAN) and `5gc-deployments/ueransim/<core>/`
   (UERANSIM). The srsRAN eNB/UE containers reuse the user's configs in
   `5gc-deployments/srslte/config/` (`enb_zmq.conf`, `ue_zmq.conf`, `gnb_zmq.conf`, `ue_5g_zmq.conf`)
   via the image entrypoint `srslte_init.sh` (substitutes MME_IP/AMF_IP, MCC/MNC, SRS_*_IP, UE1_*).
3. `coresimrunner` is used ONLY for subscription provisioning (T1): `coresimrunner --version`;
   if missing: `pip3 install git+https://github.com/hackeryounow/coresimrunner.git@v1.4.0`.
4. **One chain at a time (per family)**: srsRAN chains (4G, ENDC, srsepc) run from the srslte compose
   files and share container names `srsenb_zmq`/`srsue_zmq`, the config dir and the ZMQ ports — bring
   the running one down before starting another (`docker compose -f docker-compose-srsran-4g.yaml down`).
   UERANSIM chains use separate names/IPs (`nr_gnb`/`nr_ue`) but attach to the same core network —
   one terminal chain per core network. Core stacks start WITHOUT terminal containers, so a running
   core never blocks a chain.

Addressing model: the eNB/UE containers join the core's docker network with the static IPs reserved
in each stack's own `.env` plan (open5gs stacks: eNB 172.22.0.22, UE 172.22.0.34, gNB 172.22.0.37,
network `docker_open5gs_default`; srsepc: eNB 172.23.0.25, UE 172.23.0.26 on its own `srs_epc_net`).
Core stacks start WITHOUT terminal containers — srsRAN chains come from the srslte compose files,
UERANSIM chains from `ueransim/<core>/`.

## Invocation Inputs

A test request resolves via: **target** (vendor/scenario/version — same `<vendor>/<dir>` vocabulary
as core-deploy), optional **RAT/scope** (LTE / 5G SA / ENDC) and optional **item ID** (T1..T5).
Anything not named defaults as follows:

- **RAT decides the terminal**: 5G SA → **UERANSIM (preferred)**; LTE/4G → srsRAN (srslte) chain;
  ENDC → srsRAN chain (partial, T4 ⚠️). Naming a terminal explicitly overrides the RAT rule.
- No item named → run the RAT's regression (4G: T1 → T2, srsepc: T3; 5G: T1 → T5); one named → run
  only that one.

| Requested RAT / scenario | Terminal | Items |
|---|---|---|
| LTE / 4G (open5gs volte/vowifi, srsepc) | srsRAN (srslte) chain | T1 → T2; srsepc → T3 |
| 5G SA (open5gs vonr, free5gc, oai) | UERANSIM (preferred) | T1 → T5 |
| ENDC / NR bring-up via srslte | srsRAN chain | T4 (⚠️ known gaps) |
| dial / SMS | — | ⚠️ N/A (no IMS client) |

## Terminal Toolbox

| Terminal | Covers | Assets (in-repo) |
|---|---|---|
| srsRAN (srslte) ZMQ chain | **LTE/4G default** — attach, EPS bearer, E2E data; srsEPC attach; ENDC/5G bring-up (partial) | `srslte/docker-compose-srsran-{4g,endc}.yaml` + `srslte/env/<target>.env` |
| UERANSIM (NR) | **5G default** — 5G SA registration + PDU session + data path | `ueransim/<core>/nr-gnb.yaml` + `nr-ue.yaml` (containers `nr_gnb`/`nr_ue`, image `docker_ueransim:v3.2.8`); `ueransim/oai/docker-compose-ueransim-vpp.yaml`; free5gc also ships a built-in `ueransim` container |
| coresimrunner | Subscription provisioning only (T1/T1d) — never a terminal | `skills/ue-test/scripts/env/<target>.env` |

## Test Catalog

| ID | Item | Target stack | Command (from `5gc-deployments/srslte/`) | Pass criteria |
|----|------|--------------|------------------------------------------|---------------|
| T1 | Provision subscriptions (coresimrunner, Open5GS WebUI) | open5gs any | `coresimrunner --env-file /root/5gc/Auto5GC/skills/ue-test/scripts/env/open5gs-5g.env --mode provision --count 5 --core-network open5gs` | subscribers present: `docker exec mongo mongosh open5gs --eval "db.subscribers.find({},{imsi:1,_id:0})"` (a "Failed: N/N" from the tool's pyHSS cross-check is benign — Open5GS reads MongoDB directly; duplicates also report Failed) |
| T1d | Delete N / delete-ALL subscriptions | open5gs | `coresimrunner --env-file <p> --mode provision --count 5 --delete ...` / `--delete-all` | deletion confirmations; re-check with the mongosh one-liner |
| T2 | 4G LTE attach: EPS bearer + E2E data | open5gs 4G stacks (vowifi-2.8.1; MME 172.22.0.9) | `docker compose -f docker-compose-srsran-4g.yaml --env-file env/open5gs-4g.env up -d`, then the checks below | ✅ per checklist; UE tun_srsue gets an IP and pings the core pool gateway |
| T3 | srsEPC attach | srsepc (core-only stack) | core: `cd 5gc-deployments/srsepc && docker compose up -d` (see core-deploy); chain: `docker compose -f docker-compose-srsran-4g.yaml --env-file env/srsepc.env up -d` | `docker logs srsue_zmq` → "Network attach successful. IP: 172.16.0.2"; ping 172.16.0.1 |
| T4 | ENDC/5G chain bring-up (gnb_zmq + ue_5g_zmq) | any (see reference) | `docker compose -f docker-compose-srsran-endc.yaml --env-file env/open5gs-endc.env up -d` | ⚠️ NOT yet working end-to-end — see reference.md Known Gaps; report as ⚠️ with evidence |
| T5 | 5G SA registration + PDU session (UERANSIM) | open5gs vonr / free5gc / oai | from `5gc-deployments/ueransim/<core>/`: `docker compose -f nr-gnb.yaml up -d && docker compose -f nr-ue.yaml up -d`; free5gc alt (built-in container): `docker exec -it ueransim ./nr-ue -c config/uecfg.yaml`; oai: `docker compose -f ueransim/oai/docker-compose-ueransim-vpp.yaml up -d` | gNB log `UE connected (total: 1)`; UE log `Registration complete`; PDU-session IP on `uesimtun`; `ping -I uesimtun <pool-gw>` |
| — | VoNR/VoLTE dial / SMS | — | **N/A**: no IMS client in srsRAN/UERANSIM (no SIP dial/SMS) | mark ⚠️ N/A with the reason; do not substitute other tools without user request |

T2 attach checks (in order):

```bash
docker logs srsenb_zmq | tail -5        # eNodeB started; User 0x.. connected
docker logs srsue_zmq  | tail -8        # Found PLMN Id=46009, TAC=1 → RRC Connected → "Network attach successful. IP: <ue-ip>"
docker exec srsue_zmq ip -o addr | grep tun_srsue          # UE bearer IP (open5gs pool 172.28.0.x)
docker exec srsue_zmq ping -I tun_srsue -c 3 <pool-gw>     # E2E: UE→eNB GTP-U→SGW-U/UPF→SGi/pool gw (172.28.0.1 for vowifi)
docker logs mme | tail -5               # "Attach complete (imsi ...)"
```

## Running Items

- Run ONLY the requested item(s); mark every other row `➖ skipped`. Do not restart/redeploy NFs
  between items; if a stack is degraded, report and stop — repair only on explicit user request.
- Tear the chain down when done testing — srsRAN: `docker compose -f docker-compose-srsran-4g.yaml down`;
  UERANSIM: `docker compose -f nr-ue.yaml down && docker compose -f nr-gnb.yaml down` — and leave
  the core stack as the user left it.

## Result Checklist (mandatory output format)

```markdown
| # | Item | Result | Key evidence |
|---|------|--------|--------------|
| T1 | subscription provisioning | ✅ | mongo: imsi-460090000000001..005, K/OPc match |
| T2 | 4G LTE attach | ✅ | PLMN 46009/TAC 1, attach successful IP 172.28.0.3, ping 172.28.0.1 3/3 0% loss |
| T4 | ENDC chain | ⚠️ | gNB NG setup OK; UE PBCH-MIB CRC failed (sync unresolved) |
| — | SMS/dial | ⚠️ N/A | srsRAN has no IMS client |

**Summary**: 2 passed / 0 failed / 2 N-A / 0 skipped — target: open5gs/vowifi-2.8.1 @ MME 172.22.0.9
```

Verdicts: ✅ pass · ❌ fail (attach the deciding error) · ⚠️ N/A (unsupported/blocked — cite reason) ·
➖ skipped (not requested). Always end with the Summary line naming the target stack.

## Failure Triage (before declaring ❌)

| Signature | Meaning | Check / Fix |
|-----------|---------|-------------|
| `Conflict. The container name "/srsenb_zmq" is already in use` | another chain still up | bring the running chain down first — only chains own these names now (see Prerequisites) |
| UE stuck on `Attaching UE...`, no "Found Cell" | ZMQ link down or eNB dead | `docker logs srsenb_zmq` — eNB must print "eNodeB started"; check ports 2000/2001 listeners in both containers |
| `Found PLMN Id=xxxxx` ≠ expected | MCC/MNC in env profile ≠ core config | fix profile MCC/MNC (open5gs 460/09, srsepc 001/01) |
| Auth reject / `MAC failure` in MME log | UE1_KI/UE1_OP ≠ DB subscriber | compare with `mongosh open5gs` security block; milenage OPc values go to UE1_OP (configs use `opc=`) |
| Attach completes, ping 100% loss | SGW-U advertises host IP but 2152 not published | vowifi yaml now publishes `2152:2152/udp` on sgwu (see core-deploy reference); check `docker exec sgwu ss -lnup \| grep 2152` and the advertised address in sgwu.yaml |
| ENDC chain: `Error deriving NR cell parameters` | gnb_zmq radio params invalid | fixed in config (n_prb=50, raster arfcn 368480, coreset0_idx=8) — see reference.md Known Gaps |
| ENDC: `Failed to initiate NG connection` | gnb_zmq speaks NGAP — target must be a 5G AMF | the MME refuses NGAP; point AMF_IP at a vonr stack's AMF (172.22.0.10) for NG-Setup (see reference) |
| smsc `Exited (1)` right after deploy | raced mysql init | `docker restart smsc` |
| `mme/hss/sgwc/sgwu/pcrf Exited (127)` `/mnt/<nf>/... not found` | wrong image for the scenario | volte-2.8.0 yaml needs a v2.8.0 image WITH 4G NF configs baked (absent on this host) — use vowifi-2.8.1 (`v2.8.1-embedded`) |

## Notes

- UE credentials live in `env/<target>.env` (`UE1_IMSI/KI/OP`) and MUST match the provisioned
  subscriber / user_db.csv row; srsUE is single-UE per container — multi-UE needs extra config copies.
- UE/eNB runtime logs land in `5gc-deployments/srslte/config/ue.log` and `enb.log`.
- For per-target parameters, verified evidence and the ENDC/5G gap analysis, see [reference.md](reference.md).
