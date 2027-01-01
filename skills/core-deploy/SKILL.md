---
name: core-deploy
description: Deploy 5G/4G core network test environments from the curated assets under the repository's 5gc-deployments/ tree - OAI CN5G, free5GC, Open5GS 5G VoNR, Open5GS 4G VoLTE, Open5GS 4G VoWiFi, srsEPC (Docker compose), and SD-Core 6.2.0 (Kubernetes Helm, K8s bring-up via install-k8s.sh when needed). Use when the user asks to deploy, start, bring up, switch, or tear down a 5G/4G core, deploy or bring up K8s (standalone K8s-only or before SD-Core), or pin a version/scenario (e.g. open5gs 2.7.7, free5gc 4.3.0, vowifi 2.8.1, sdcore 6.2.0).
---

# 5G/EPC Core Environment Deployment

## Ground Rules

1. **Only use curated assets from `5gc-deployments/<vendor>/<dir>/`** (compose files for Docker stacks;
   official Helm chart plus the version dir's `values.yaml`/manifests for SD-Core). Write every path **relative to the
   repository root** — this tree gets cloned to different locations, so never hard-code an absolute clone
   path (no `/root/...`, no `/home/<user>/...`). When an absolute form is unavoidable (a tool that will not
   take a relative path), resolve it at run time: `REPO=$(git rev-parse --show-toplevel)` and then
   `"$REPO/5gc-deployments/..."`. Never improvise with compose files or Helm values found elsewhere on the host.
2. **One stack per family at a time.** All Open5GS scenarios share the network name `docker_open5gs_default`
   (172.22.0.0/24); all free5GC versions share bridge `br-free5gc` + subnet 10.100.200.0/24; OAI shares
   `demo-oai-public-net` (172.20.0.0/16). free5GC versions additionally share container names.
3. **AMF/MME NGAP ports (38412/36412 SCTP) are host-published** by free5GC, Open5GS, and OAI alike, so two
   different families cannot run simultaneously either. Bring a stack down before starting another one.
4. **Switching Open5GS scenarios requires `down -v`** — the compose files use fixed volume names
   (`mongodbdata`, `dbdata`, `grafana_data`), so subscriber/MongoDB data leaks between scenarios unless
   volumes are removed. Only plain `down` keeps data (useful to preserve subscribers for re-testing).
5. Open5GS configs are **baked into the SWR `-embedded` images** (env-driven via `.env` + `COMPONENT_NAME`);
   do NOT bind-mount or edit NF configs. Only `./pcf`, `./log`, `./pyhss/logs` are local directories.
6. Never restart/repair already-running NFs on your own; report degradation and wait for explicit request.
7. **Deployment only — terminal testing lives in `ue-test`.** Never inline UE/RAN simulator bring-up
   commands, attach verification or data-path tests here, even "for convenience". Core stacks start
   WITHOUT terminal containers (some free5GC stacks ship an idle UE container — leave it idle); state
   that boundary and point at the `ue-test` item (T2/T3/T5/T9, or T10 for SD-Core on Kubernetes)
   instead of naming or invoking the terminal chains/manifests or UE commands.

## Invocation Inputs

A deployment request resolves via two inputs: **vendor** (+ optional **scenario**) and **version**.
The version picks the `<dir>` under `5gc-deployments/<vendor>/`; the catalog row below then fixes
the compose file, `.env`, and command pattern. If the requested version has no directory, list what
exists (`ls 5gc-deployments/<vendor>/`) and ask — never guess or improvise a path.

| Requested (vendor + version; scenario optional) | Resolves to `<vendor>/<dir>` |
|---|---|
| `open5gs 2.7.7` | `open5gs/vonr-2.7.7` |
| `open5gs 2.8.1-beta` / `2.8.1-gamma` | `open5gs/vonr-2.8.1-beta` / `open5gs/vonr-2.8.1-gamma` |
| `open5gs opensips 2.8.1` | `open5gs/vonr-opensips-2.8.1` |
| `open5gs volte 2.8.0` (variant `asan`) | `open5gs/volte-2.8.0` / `open5gs/volte-2.8.0-asan` |
| `open5gs vowifi 2.8.1` | `open5gs/vowifi-2.8.1` |
| `open5gs master` | `open5gs/master/553bcc6` |
| `oai 2.2.0` / `2.2.1` / `2.2.1-tls` / `develop` | `oai/<version>` |
| `free5gc 4.2.2` / `4.2.3` (variants `-n3iwf`/`-ulcl`) / `4.3.0` (variants `-vonr`/`-vowifi`) / `latest` | `free5gc/<version>` |
| `srsepc` | `srsepc/` (versionless) |
| `sdcore 6.2.0` | `sdcore/6.2.0` (Kubernetes Helm — see SD-Core workflow below) |
| `k8s` / `kubernetes` alone (no core requested) | standalone K8s only — run Kubernetes Bring-Up below and STOP there (no vendor dir, no SD-Core) |

Scenario keywords may come first or last (`vowifi 2.8.1` ≡ `open5gs vowifi 2.8.1`). Teardown/switch
requests accept the same inputs.

## Deployment Catalog

Work from the scenario directory (`cd` first). WebUI URLs are host-published.

| Target | Dir | Compose file | Up command | Key endpoints |
|---|---|---|---|---|
| Open5GS 5G VoNR (stable) | `open5gs/vonr-2.7.7` | `sa-vonr-deploy-2.7.7-embedded.yaml` | `docker compose --env-file .env -f <yaml> up -d` | WebUI `:9999` (admin/1423), AMF NGAP `38412`, pyHSS `:8080`, P-CSCF `172.22.0.21:5060` |
| Open5GS 5G VoNR (dev, docker_open5gs Kamailio) | `open5gs/vonr-2.8.1-beta` | `sa-vonr-deploy-2.8.1-beta.yaml` | same pattern | same as above |
| Open5GS 5G VoNR (dev, official Kamailio v6.1.3) | `open5gs/vonr-2.8.1-gamma` | `sa-vonr-deploy-2.8.1-gamma.yaml` | same pattern | same as above |
| Open5GS 5G VoNR (OpenSIPS IMS) | `open5gs/vonr-opensips-2.8.1` | `sa-vonr-opensips-deploy-2.8.1.yaml` | same pattern | same as above |
| Open5GS 5G (master build) | `open5gs/master/553bcc6` | `sa-vonr-deploy-master-553bcc6.yaml` | same pattern | same as above |
| Open5GS 4G VoLTE | `open5gs/volte-2.8.0` | `4g-volte-deploy.yaml` | same pattern | WebUI `:9999`, MME S1-MME `36412`, pyHSS `:8080` (Osmocom CS core incl.). ⚠️ the local `docker_open5gs:v2.8.0` image lacks 4G NF configs (NFs exit 127) — use `vowifi-2.8.1` for 4G attach testing |
| Open5GS 4G VoLTE (ASAN build) | `open5gs/volte-2.8.0-asan` | `4g-volte-deploy-asan.yaml` | same pattern | memory-fault testing only (ASAN overhead) |
| Open5GS 4G VoWiFi | `open5gs/vowifi-2.8.1` | `4g-vowifi-deploy-2.8.1.yaml` **then** `swu-client-deploy.yaml` | run main stack first; swu_client joins external network `docker_open5gs_default` | ePDG `172.22.0.41`, SWu client `172.22.0.42`; sgwu publishes `2152/udp` (host-advertised GTP-U) — the working 4G attach stack for UE tests |
| OAI CN5G 2.2.0 / 2.2.1 | `oai/2.2.0`, `oai/2.2.1` | `docker-compose-basic-nrf.yaml` | `docker compose -f docker-compose-basic-nrf.yaml up -d` | AMF NGAP host `38412/sctp`, net `demo-oai-public-net` 172.20.0.0/16 |
| OAI CN5G 2.2.1 TLS | `oai/2.2.1-tls` | `docker-compose-basic-nrf-tls.yaml` | `./generate_certs.sh` first, then up | HAProxy SBI-TLS proxy fronts NRF/AUSF/UDM |
| OAI CN5G develop | `oai/develop` | `docker-compose-basic-nrf.yaml` | `docker compose -f docker-compose-basic-nrf.yaml up -d --pull always` | core only (no RAN containers); UE chain → ue-test T5 |
| free5GC 4.3.0 (baseline) | `free5gc/4.3.0` | `docker-compose.yaml` | `docker compose up -d` | WebUI `:5000` (admin/free5gc), AMF NGAP `10.100.200.16` host `38412` |
| free5GC 4.3.0 VoNR (Kamailio v6.1.3 IMS) | `free5gc/4.3.0-vonr` | `docker-compose.yaml` | `docker compose up -d` | WebUI `:5000`, pyHSS `10.100.200.24:8080`, P-CSCF `10.100.200.27:5060`; UERANSIM gNB/UE |
| free5GC 4.3.0 VoWiFi (N3IWF + Kamailio v6.1.6) | `free5gc/4.3.0-vowifi` | `docker-compose.yaml` | `docker compose up -d` | WebUI `:5000`, N3IWF `10.100.200.15` (IKE 500/4500), P-CSCF `10.100.200.27:5060`, pyHSS `10.100.200.24:8080` (no host publish); pools `internet` `10.60.0.0/16` + `ims` `10.62.0.0/16`; host `gtp5g` module required; `n3iwue` testing → `ue-test` T9 |
| free5GC other versions | `free5gc/4.2.2`, `free5gc/4.2.3`, `free5gc/4.2.3-n3iwf`, `free5gc/4.2.3-ulcl`, `free5gc/latest` | `docker-compose.yaml` | `docker compose up -d` | see reference.md |
| srsEPC (standalone 4G EPC) | `srsepc/` | `docker-compose.yaml` (EPC core ONLY — no RAN containers) | `docker compose up -d` | MME `172.23.0.10:36412`, net `srs_epc_net` 172.23.0.0/24; UE pool `10.60.0.0/24`; RAN/UE chain → ue-test T3 |

## Kubernetes Bring-Up (standalone K8s-only or before SD-Core)

Installs K8s (containerd CRI, no Docker) + Flannel + Multus + Helm only — no core NF. Used for a standalone K8s request or as SD-Core's prerequisite. Details: [reference.md](reference.md).

- **Cluster already Ready**: node `Ready`, `kube-flannel` and `kube-multus` DaemonSets Running, `helm version` OK → skip `install-k8s.sh` (never re-run `kubeadm init`). Use `/usr/bin/kubectl` with `KUBECONFIG=/etc/kubernetes/admin.conf` if a stale `/usr/local/bin/kubectl` shadows apt's client.
- **Empty host**: bring down running Docker core stacks first (free ports/resources), then `sudo 5gc-deployments/orchestrator/install-k8s.sh <node-ip>` — containerd, K8s v1.38, Flannel `10.244.0.0/16`, local patched Multus `5gc-deployments/orchestrator/multus-daemonset-thick.yml` (never upstream Multus) and Helm v4.3.3.
- **Verify K8s**: `kubectl get nodes` `Ready`, all `kube-flannel` and `kube-system` pods (incl. `kube-multus-ds`) Running, `helm version` OK (`/usr/bin/kubectl` + `KUBECONFIG=/etc/kubernetes/admin.conf` if shadowed).
- **Branch by request**: K8s-only (`k8s`/`kubernetes` without a core) → **STOP here** (no `host-n3-n6-dummy.sh`, MongoDB or Helm SD-Core). SD-Core requested → continue to SD-Core 6.2.0 below.

## Deployment Workflows

### Open5GS (5G/4G/VoWiFi)

```bash
cd 5gc-deployments/open5gs/<scenario-dir>
docker compose --env-file .env -f <deploy-yaml> up -d
# VoWiFi only — after the main stack is Up (needs its external network):
docker compose --env-file .env -f swu-client-deploy.yaml up -d
```

Teardown: `docker compose --env-file .env -f <deploy-yaml> down` (add `-v` when switching scenarios).

### OAI CN5G

```bash
cd 5gc-deployments/oai/<version>
# 2.2.1-tls only: generate certs first
./generate_certs.sh
docker compose -f <compose-yaml> up -d
```

All OAI variants are core-only — the UE/RAN simulator is a separate stack owned by `ue-test` (T5).

MySQL takes ~3 min to load `../database/oai_db2.sql` (subscribers `imsi-208950000000031..034` are seeded);
UDR waits on `mysql: service_healthy`. If port 38412/sctp is held by another core, remap via a compose
override (see reference.md).

### free5GC

```bash
cd 5gc-deployments/free5gc/4.3.0
docker compose up -d
```

Bring down ANY other running core first (shared bridge/container names). The `dbdata` MongoDB volume starts
EMPTY — provision subscribers before UE tests (WebConsole `http://<host>:5000`, admin/free5gc, or
coresimrunner's full-CLI `provision` mode — parameter set in `ue-test` T1). `tngf` container exits on
startup (hard-coded bind IP) — expected and not needed (absent in `4.3.0-vowifi`).

`4.3.0-vowifi` uses self-contained `./config` + `.env` (and `../cert`), brings up `430_vowifi_privnet`
on bridge `br-free5gc` with Kamailio v6.1.6 IMS sidecars, and ships an idle `n3iwue` container
(`sleep infinity`) — leave it idle; driving it is `ue-test` T9. Both `4.3.0-vowifi` and `4.2.3-n3iwf`
set `forwarder: gtp5g`, so load `gtp5g` on the host **before** `up -d`; after any UPF/`gtp5g` recovery,
restart SMF (`docker compose restart free5gc-smf` on `4.3.0-vowifi`) to clear stale
`UE IP pool exhausted` state. UDM `smData` for the UE must include DNN `ims` on slice `1-010203` (VoWiFi `ims` PDU);
pyHSS IMS subscribers (needed only for SIP, not PDU) are provisioned via pyHSS REST
`http://10.100.200.24:8080` because free5GC T1 `--enable-ims` is a no-op. Never add `ims` to shared
`free5gc/config/n3uecfg.yaml` — `4.2.3-n3iwf` keeps its standalone Internet-only setup.

### srsEPC

```bash
cd 5gc-deployments/srsepc
docker compose up -d   # srsepc core ONLY on srs_epc_net; image docker_srslte:v23.11
```

Core only — chain bring-up, attach and data-path are `ue-test` T3. PLMN 00101, TAC 1, MME
`172.23.0.10`, UE pool `10.60.0.0/24`. SGi egress is automatic (mounted `sgi-nat-init.sh` entrypoint,
one MASQUERADE rule in the srsepc netns — no host route/firewall/sidecar); deployment check
`docker logs srsepc` → `[sgi-nat] MASQUERADE ... installed`. Subscribers: `user_db.csv` (pre-seeded
`ue2`), append rows + `docker compose restart srsepc`. Mechanism and credentials: reference.md.

### SD-Core 6.2.0 (Kubernetes Helm — core only)

First run **Kubernetes Bring-Up above** (brings up K8s on an empty host via `install-k8s.sh`; skips `install-k8s.sh` when K8s is already Ready), then continue below. Run from `5gc-deployments/sdcore/6.2.0` (namespace MUST be `sdcore-5g` — MongoDB URL in `values.yaml`):

```bash
cd 5gc-deployments/sdcore/6.2.0
./host-n3-n6-dummy.sh   # n3-dummy/n6-dummy UPF macvlan parents (single-node); re-run after every host reboot
kubectl apply -f mongodb-external.yaml
kubectl -n sdcore-5g wait --for=condition=complete job/mongodb-rs-init --timeout=180s
kubectl -n sdcore-5g logs job/mongodb-rs-init   # must print: MongoDB rs0 is PRIMARY

helm upgrade --install sdcore-5g oci://ghcr.io/omec-project/sd-core \
  --version 6.2.0 -n sdcore-5g -f values.yaml
kubectl -n sdcore-5g rollout status statefulset/upf --timeout=300s
```

- **Core only, no terminal containers**: `values.yaml` already provisions SimApp subscribers and pool `10.60.0.1/24` — never apply terminal/DN manifests here; `entry` tests belong to `ue-test` T10.
- **Fresh containerd**: if Docker Hub `mongo:6.0` pull is slow/blocked, preload it from SWR via `ctr` before applying MongoDB (commands in reference.md). Helm OCI pull uses direct `ghcr.io` HTTPS (not the containerd mirror).
- **PFCP caution**: never restart NFs without user approval. If SMF loses PFCP (`no association found`, cause 72) after a restart/timeout, apply reference.md PFCP recovery (`smf` first, `upf-adapter` last).
- **Teardown (core only)**: `helm uninstall sdcore-5g -n sdcore-5g` and `kubectl delete -f mongodb-external.yaml` (from `5gc-deployments/sdcore/6.2.0`).

## Post-Deploy Verification

1. `docker compose -f <yaml> ps` — all services `Up` (free5GC `tngf` exited = OK where present; OAI mysql healthy).
2. Spot-check logs of the critical NFs: `docker logs amf --tail 20` / `docker logs mme --tail 20`
   (Open5GS NF logs also stream into the scenario `./log/` directory).
3. WebUI reachable: `curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:9999` (Open5GS) or `:5000` (free5GC).
4. NGAP/S1-MME listening on the host: `ss -lntp | grep -E '38412|36412'` (published by open5gs/OAI/
   free5GC; srsepc binds inside `srs_epc_net` only — check `docker logs srsepc`; SD-Core on K8s binds Service/pod
   IPs, not host — check `kubectl -n sdcore-5g get pods`: 12 Deployments `1/1`, `upf-0` `4/4`, `mongodb-0` `1/1`).
5. Hand over functional checks to the `ue-test` skill.

## Details & Troubleshooting

See [reference.md](reference.md) for per-scenario IP plans, image tags, known quirks (ULCL pre-seeded DB,
develop `pull_policy: always`, beta vs gamma Kamailio choice, ASAN usage guidance), and failure triage.
