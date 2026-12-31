# Terminal Testing Reference (srsRAN + UERANSIM + n3iwue + coresimrunner)

## Chain Assets & Image

- Image `docker_srslte:v23.11` = **srsRAN_4G 23.11**: binaries `srsepc`, `srsenb`, `srsue` only
  (no standalone srsGNB/nr-ue binary — the `gnb_zmq` component runs `srsenb` with an integrated NR cell).
- Entrypoint `/mnt/srslte/srslte_init.sh` copies the config for `COMPONENT_NAME` into `/etc/srsran/`
  and substitutes placeholders from container env:

| Component | Binary / role | Substituted vars |
|---|---|---|
| `enb_zmq` | srsenb, LTE eNB (S1AP) | `MME_IP`, `MCC`/`MNC`, `SRS_ENB_IP`, `SRS_UE_IP` |
| `gnb_zmq` | srsenb + integrated NR cell | `AMF_IP` (var name!), `MCC`/`MNC`, `SRS_*_IP` |
| `ue_zmq` | srsue, LTE/ENDC UE | `UE1_IMSI/KI/OP`, `SRS_UE_IP`, `SRS_GNB_IP` |
| `ue_5g_zmq` | srsue, NR-only UE (`[rat.eutra] nof_carriers=0`) | same as `ue_zmq` |

- ZMQ RF transport: eNB `tx tcp://<ENB>:2000`, `rx tcp://<UE>:2001`; UE mirrored (`base_srate=23.04e6` both ends).
- Runtime logs (both chains): `5gc-deployments/srslte/config/enb.log` and `ue.log` (mounted `./config:/mnt/srslte`).

## Per-Target Chain Parameters

| | T2: 4G LTE chain | T4: ENDC/5G chain | T3: srsepc chain |
|---|---|---|---|
| Compose + env | `docker-compose-srsran-4g.yaml` + `env/open5gs-4g.env` | `docker-compose-srsran-endc.yaml` + `env/open5gs-endc.env` | `docker-compose-srsepc-4g.yaml` (self-contained defaults; `env/srsepc.env` optional override) |
| Components | `enb_zmq` + `ue_zmq` | `gnb_zmq` + `ue_5g_zmq` | `enb_zmq` + `ue_zmq` (dedicated compose, same image/init as T2) |
| Containers | `srsenb_zmq` / `srsue_zmq` | `srsenb_gnb` / `srsue_5g` | `srsenb_zmq` / `srsue_zmq` ⚠ same names as T2 |
| CP anchor | MME `172.22.0.9` (S1AP) | `MME_IP` env (fed to init var `AMF_IP`) | srsepc `172.23.0.10` (S1AP) |
| Network | `docker_open5gs_default` (external) | same | `srs_epc_net` (created by the core-only srsepc stack) |
| PLMN | 460/09 | 460/09 | 001/01 |
| IPs | eNB `.22`, UE `.34`, gNB `.37` | same (shared) | eNB `.25`, UE `.26` |
| UE creds | `UE1_*` from env | same | `srsepc/.env` → `user_db.csv` ue2 row |
| UE IP / pool | open5gs pool `172.28.0.x` (gw `.1`) | — | SPGW-allocated `10.60.0.2` (gw `.1`) |

`env/open5gs-4g.env` ≡ `env/open5gs-endc.env` core params: `CORE_NET_NAME=docker_open5gs_default`,
`MCC=460`, `MNC=09`, `MME_IP=172.22.0.9`, `SRS_ENB_IP=172.22.0.22`, `SRS_UE_IP=172.22.0.34`,
`SRS_GNB_IP=172.22.0.37`, `UE1_IMSI=460090000000001`, `UE1_KI=12341234123412341234123412340000`,
`UE1_OP=71a121bb69baf3c0cc53fb5038a0131f` (this is the **OPc** from WebUI/Mongo).
`env/srsepc.env`: `CORE_NET_NAME=srs_epc_net`, `MCC=001`, `MNC=01`, `MME_IP=172.23.0.10`,
`SRS_ENB_IP=172.23.0.25`, `SRS_UE_IP=172.23.0.26`, ue2 credentials (IMSI `001010123456780`,
Ki `00112233445566778899aabbccddeeff`, OPc `63bfa50ee6523365ff14c1f45f88737d`) — mirror of
`srsepc/.env` + the `user_db.csv` ue2 row. Chain env profiles exist for Open5GS and srsepc;
free5GC/OAI chains would need new profiles (their network names + reserved IPs).
`docker-compose-srsepc-4g.yaml` carries the same values as inline `${VAR:-default}` so the srsEPC
chain needs no `--env-file` (the root-level `srsenb_zmq.yaml`/`srsue_zmq.yaml` are open5GS-hardcoded
and cannot target srsEPC).

## UERANSIM (NR) per-target parameters

Standalone chains per core: `ueransim/<core>/nr-gnb.yaml` (container `nr_gnb`) + `nr-ue.yaml`
(`nr_ue`), image `docker_ueransim:v3.2.8`; template configs in `config/` rendered by the
`*_init.sh` scripts (MCC/MNC, `NR_GNB_IP`, `AMF_IP`, `UE1_IMSI/KI/OP/AMF/IMEI`). The UE usim uses
`opType: OPC` — the OPC value goes in directly (no srslte `op=`/`opc=` pitfall here).

| Target | Network / endpoints | PLMN / slice | Subscriber (provision first, T1) |
|---|---|---|---|
| open5gs vonr | `docker_open5gs_default`; gNB 172.22.0.23 → AMF 172.22.0.10 | 460/09, SST 1 | imsi-460090000000001 |
| free5gc | `430_privnet` 10.100.200.0/24; gNB 10.100.200.204 → AMF 10.100.200.16 | 208/93, SST 1 SD 010203 | imsi-208930000000001 (Ki `8baf47...`, OPc `8e27b6...`) |
| oai | `demo-oai-public-net`; single compose `ueransim/oai/docker-compose-ueransim-vpp.yaml` (VPP UE) | 208/95, SST 222 SD 00007B, DNN `oai` | imsi-208950000000031..034 (MySQL seed) |

free5gc alternative: the compose's built-in `ueransim` container — `docker exec -it ueransim
./nr-ue -c config/uecfg.yaml`.
Pass evidence: gNB log `UE connected (total: 1)`; UE log `Registration complete` (NAS);
PDU-session IP on `uesimtun`; `ping -I uesimtun <pool-gw>`. None of the UERANSIM chains has a
verified pass on this host yet — treat the first T5 run as evidence-gathering.

## n3iwue (N3IWF / VoWiFi UE) per-target parameters

`n3iwue` is a container in the free5GC compose itself (`container_name: n3iwue`, image
`free5gc/n3iwue:latest`, `cap_add: NET_ADMIN`, `/dev/net/tun`, `WorkingDir=/n3iwue`, default route
`via 10.100.200.1 dev eth0 metric 203`, PID 1 = `sleep infinity`). There is no chain compose to bring
up — run the binary inside that idle container. Container tools present: `bash`, `ip`, `sudo`,
`pkill`/`pgrep` (`procps`), `awk`, `cut`, and `/n3iwue/{n3iwue,clean.sh,run.sh}`.

| Target | Config file on host → container mount | N3IWF / UE outer addressing | `SmPolicy` in host YAML | Served DNNs / pools (SMF+UPF) |
|---|---|---|---|---|
| `free5gc/4.3.0-vowifi` | `5gc-deployments/free5gc/4.3.0-vowifi/config/n3uecfg.yaml` → `/n3iwue/config/n3ue.yaml` | N3IWF `10.100.200.15` (tunnel `10.0.0.1`, inner pool `10.0.0.0/24`); UE `10.100.200.203` on `eth0` | `internet` (`SST:1, SD:010203`) + **`ims`** (`SST:1, SD:010203`) — **already has both, do not edit** | slice `1-010203`: `internet` `10.60.0.0/16` (DNS `8.8.8.8`) + `ims` `10.62.0.0/16` (DNS `10.100.200.21`); `1-112233` `internet` `10.61.0.0/16` |
| `free5gc/4.2.3-n3iwf` | shared `5gc-deployments/free5gc/config/n3uecfg.yaml` (`../config/n3uecfg.yaml`) → `/n3iwue/config/n3ue.yaml` | same (`10.100.200.15` / `10.0.0.1` / UE `10.100.200.203`) | `internet` (`010203`) + `internet2` (`112233`) — **leave unchanged, never add `ims`** | DNN `internet` only (`1-010203` `10.60.0.0/16`, `1-112233` `10.61.0.0/16`); no `ims` DNN in SMF/UPF |

Credentials in both `n3uecfg.yaml` files: IMSI `208930000000001` (`MCC:208, MNC:93`, `MSIN:0000000001`),
`K: 8baf473f2f8fd09487cccbd7097c6862`, `OPC: 8e27b6af0e692e750f32667a3b14605d`, `AMF: 8000`, `AMFID: cafe00`.
Must match the provisioned subscriber (T1 for UDM `smData` — `ims` DNN on `1-010203` is already present for
`imsi-208930000000001`/`002` on `4.3.0-vowifi`). pyHSS (`10.100.200.24:8080`, currently empty by default)
is only needed for SIP REGISTER — **not** for PDU session establishment.

### Run, verify, clean up

Prefer running `./n3iwue` directly over `/n3iwue/run.sh`: `run.sh` backgrounds `./n3iwue` plus its own
`tcpdump` with a hardcoded filter (`N3UE_IPSec_iface_addr=10.0.1.2`) and traps only `SIGINT`. Use
`capture.sh` on the host for pcaps instead.

```bash
# pre-check: no stale process or leftover GRE/XFRM/VRF links (see clean sequence below)
docker exec n3iwue pgrep -x n3iwue
docker exec n3iwue ip -o link

# run (config path ./config/n3ue.yaml is hardcoded — -c and -h are IGNORED, never test with -h)
docker exec -d -w /n3iwue n3iwue ./n3iwue

# progress — logs go to /n3iwue/n3ue.log (logrus text), NOT docker logs
docker exec n3iwue sh -c 'grep "level=\"info\"" /n3iwue/n3ue.log | tail -30'
docker logs amf --since 5m 2>&1 | grep -E 'Non3GPP|Create smContext|Select SMF' | tail -20
docker logs smf --tail 40 2>&1 | grep -E 'Allocated PDUAdress|PDUSession|PDU Session' | tail -20

# interfaces / VRFs / routes
docker exec n3iwue ip -o link
docker exec n3iwue ip vrf show
docker exec n3iwue ip route show table all

# data-path checks — bind by GRE interface name (NEVER ip vrf exec: cgroup2 mount is read-only)
docker exec n3iwue ping -I <internet-gre-iface> -c 3 8.8.8.8
# 4.3.0-vowifi ims session only (P-CSCF has route 10.62.0.0/16 via UPF 10.100.200.3, UPF does not NAT it):
docker exec n3iwue ping -I <ims-gre-iface> -c 3 10.100.200.27

# cleanup — SIGTERM first (graceful NAS deregistration + IKE DELETE), then clean.sh for kernel links
docker exec n3iwue pkill -TERM -x n3iwue
for _ in $(seq 10); do docker exec n3iwue pgrep -x n3iwue >/dev/null || break; sleep 1; done
docker exec n3iwue bash /n3iwue/clean.sh
```

Notes on those commands:

- Never use `pkill -f n3iwue` inside `docker exec ... sh -c` — `-f` matches the `sh -c` command line
  itself and kills the shell mid-cleanup. `pkill -TERM -x n3iwue` is exact and safe.
- `SIGTERM` handler logs `Shutdown signal received, starting graceful shutdown...` → sends NAS
  Deregistration Request (`Sending deregistration request...`) →
  `Deregistration complete event received` and exits cleanly, **but leaves GRE/XFRM/VRF kernel links
  behind** — hence `clean.sh` after
  exit. `SIGKILL` skips deregistration (AMF keeps non-3GPP UE context until release, IKE SA until DPD)
  and also leaves links. `clean.sh` flushes xfrm policy/state and deletes GRE/XFRM/VRF links (it also
  deletes kernel fallback `gre0`, which the kernel recreates on demand — harmless).

### Link / VRF naming and pass evidence (source-verified)

- IKE initial Child SA creates XFRMi `ipsec-<XfrmiId>` (config `XfrmiId: 1`), then `pkg/ike/handler.go`
  increments `XfrmiId` (`1→2`) and creates the user-plane XFRMi `ipsec-2` (`TemporaryXfrmiName`) with
  `UEInnerAddr` (`INTERNAL_IP4_ADDRESS` from N3IWF, e.g. `10.0.0.2`), saving `UP_IP4_ADDRESS` notify into
  `TemporaryUPIPAddr` (N3IWF `10.0.0.1`) and `Vendor3GPPNotifyType5G_QOS_INFO` into `TemporaryQosInfo`.
  The TCP NWu NAS connection (`NWuCP`) binds to source IP `UEInnerAddr` (`10.0.0.2`) → N3IWF inner NAS
  port (`20000`). Container `eth0` default route (compose sets `via 10.100.200.1` metric 203) stays in
  place for IKE/ESP over `eth0`; inner PDU traffic uses the per-session GRE/VRF routing tables.
- On each `PDUSessionEstablishmentAccept` (`internal/nwucp/handler.go` `handleDLNASTransport`):
  - Logs `PDU Address: <pdu-ip>` and sets `N3ueInfo.DnIPAddr = <pdu-ip>` (overwritten by each new session).
  - Creates VRF `vrf-pdu-<PduSessionCount>` with table `100+<PduSessionCount>` (`PduSessionCount`
    starts at `1` → first is `vrf-pdu-1` table `101`; incremented after each session).
  - GRE name = `<GreIfaceName>-id-<XfrmiId>` (`gretun-id-2`), and `gre.SetupGreTunnels` appends `-<qfi>`
    → **`gretun-id-2-1`** for QFI 1 (default): MTU 1438, `IKey=OKey=qfi<<24`, `/32` PDU IP on the GRE
    link, GRE master = VRF, local `UEInnerAddr` → remote `TemporaryUPIPAddr` over parent `ipsec-2`.
  - Routes added in `Table: vrfTableID`: `0.0.0.0/0` (`priority 7`) for QFI 1, plus QFI target prefixes
    from PCO/QoS (`qfiToTargetMap`) for non-default QFIs. Logs `Interface <gre> bound to VRF vrf-pdu-N`,
    then `Procedure` logs `PduSession Created`.
  - `TestConnectivity` then runs `ip vrf exec vrf-pdu-<n> ping -c 5 -I <DnIPAddr> {9.9.9.9,1.1.1.1,8.8.8.8}`
    — always fails with `mkdir failed for /sys/fs/cgroup/vrf: Read-only file system`. Non-fatal (process
    stays up); judge pass with manual `ping -I <gre-iface>` instead.
- **Pass check summary**:
  - `4.3.0-vowifi` full pass = TWO `PduSession Created` events with PDU IPs in **both** `10.60.0.0/16`
    and `10.62.0.0/16`, two distinct GRE interfaces in two VRFs (`vrf-pdu-1`/`vrf-pdu-2`), both pings OK
    (`8.8.8.8` via internet GRE, `10.100.200.27` via ims GRE), SMF logs two `Allocated PDUAdress[...]`.
  - `4.2.3-n3iwf` pass = ONE `PduSession Created` with IP in `10.60.0.0/16` on `gretun-id-2-1`
    (`vrf-pdu-1` table `101`) and `ping -I gretun-id-2-1 -c 3 8.8.8.8` 0% loss; no `ims` session.

### Why stock n3iwue ignores `ims` in SmPolicy (and how an image fix must handle it)

Verified against upstream `free5gc/n3iwue` `main` source (matches `free5gc/n3iwue:latest` binary in this
compose — md5 `3fb19b9e9bcf19995f895fc71526ea78`):

- **Config path / flags**: `pkg/factory/factory.go` `Initialize()` hardcodes
  `InitConfigFactory("./config/n3ue.yaml")` — no `flag` parsing. `-c` and `-h` are silently ignored;
  `./n3iwue -h` performs a full IKE + NAS attach. Compose header comment (`./n3ue -c ...`) is stale.
- **Hardcoded DNN + first entry only**: `internal/nwucp/send.go` `SendPduSessionEstablishmentRequest`
  reads `SmPolicy[0].SNSSAI` only and calls `GetUlNasTransport_PduSessionEstablishmentRequest` with DNN
  literal `"internet"` and that `sNssai` — DNN is `"internet"` regardless of YAML.
- **Single session per registration**: `pkg/procedure/Procedure.go` `SuccessRegistrationEvt` fires one
  `NewStartPduSessionEstablishmentEvt()`. `PduSessionEstablishedEvt` only logs `PduSession Created` +
  `TestConnectivity` and holds the connection — it never requests another `SmPolicy` entry.
  `handleStartPduSessionEstablishmentEvt` passes `n3ueSelf.PduSessionCount` as `pduSessionId`.
- **SQN write-back**: `internal/security/ranUe.go` `checkSqn` calls `factory.SyncConfigSQN`, rewriting
  `Security.SQN` in `/n3iwue/config/n3ue.yaml` = the **bind-mounted host YAML**. After every run, host
  `n3uecfg.yaml` is dirty on the `SQN:` line (expected runtime state — do not blindly `git checkout`
  user files, and keep SQN monotonic per subscriber or AKA resync handles it).
- **`Unknown NAS Message Type: 84` is benign**: `internal/nwucp/service.go` `serveConn` handles only
  `0x42` (Registration Accept), `0x68` (DL NAS Transport) and UE-terminated Deregistration Request.
  `84` = `0x54` = `nas.MsgTypeConfigurationUpdateCommand` (verified in `nas@v1.2.3/nas_generated.go`),
  which AMF sends immediately after `Handle Registration Complete`. PDU session reject/accept arrive
  encapsulated in `DLNASTransport` (`0x68`), which IS decoded — `84` is unrelated to PDU rejects.

**Patch scope for a dual-session `n3iwue` image** (image build only — build a tagged image from a
separate patched checkout of `free5gc/n3iwue` and point `n3iwue.image` at it via a compose override or
explicit user-approved compose edit; never edit source inside repos or hot-patch a running NF):

1. `internal/nwucp/send.go`: iterate `SmPolicy` (all entries, or the entries selected for the target),
   pass `policy.DNN` (not `"internet"`) and `policy.SNSSAI` per entry.
2. **Serialize session establishment** (`pkg/procedure/Procedure.go` + `internal/nwucp/handler.go`):
   request entry `i+1` only after entry `i` has BOTH its `PDUSessionEstablishmentAccept` processed
   AND its user-plane `CREATE_CHILD_SA` completed (trigger from the child-SA-created / established
   completion point rather than back-to-back on registration). Reason: N3IWF creates the UP IPsec
   Child SA per PDU session via IKE `CREATE_CHILD_SA` (UDP) while NAS `PDUSessionEstablishmentAccept`
   arrives over NWu TCP — `pkg/ike/handler.go` `handleCREATECHILDSA` overwrites global
   `TemporaryQosInfo` / `TemporaryUPIPAddr` / `TemporaryXfrmiName` and increments global `XfrmiId`.
   Concurrent requests race on those globals and on `newGREName` (`XfrmiId` read in
   `handleDLNASTransport`). Key per-session mapping by **PDU Session ID**
   (`PDUSessionEstablishmentAccept.PDUSessionID`, embedded field) so each GRE interface binds to its
   own session's `TemporaryXfrmiName`/`TemporaryUPIPAddr`/QFI set and VRF (`1`, `2`, ... via distinct
   `pduSessionId` instead of `PduSessionCount` double-duty), and capture `XfrmiId` per session (or
   include session ID in the GRE name) so two sessions never both produce `gretun-id-2-1`.
3. Leave `TestConnectivity` non-fatal and `AutoReRegistration: false`; validate on `4.3.0-vowifi` with
   the two-pool + two-VRF + two-ping pass criteria above.

## SD-Core 6.2.0 Kubernetes (T10 — UERANSIM K8s pods)

### Manifest, topology and image

- **Manifest**: `5gc-deployments/ueransim/sdcore/ueransim.yaml` (owned by `ue-test`; `sdcore/6.2.0/` is core-only).
  Holds `ConfigMap ueransim-config` (`gnb.yaml`, `ue.yaml`), bare Pod `ueransim` (`gnb`+`ue` containers sharing one
  netns) and bare Pod `dn` in namespace `sdcore-5g`. Apply AFTER Helm created NADs `access-net`/`core-net`, from repo root:
  ```bash
  kubectl -n sdcore-5g delete pod ueransim dn --ignore-not-found --wait=true   # required after any YAML/ConfigMap edit
  kubectl apply -f 5gc-deployments/ueransim/sdcore/ueransim.yaml
  kubectl -n sdcore-5g wait --for=condition=Ready pod/ueransim pod/dn --timeout=120s
  ```
  Bare Pods cannot change `args` or Multus annotations in place (`kubectl apply` leaves them unchanged), and mounted
  ConfigMaps refresh only on pod restart — always recreate pods via delete + apply. Do NOT start Docker UERANSIM chains.
- **Pod `ueransim`** (image `docker.io/library/docker_ueransim:v3.2.8`, `IfNotPresent`; `ue` container `privileged: true`):
  - `eth0` (Flannel IP from `status.podIP` via downward API `POD_IP`) carries N2 to Service `amf:38412`; container start
    runs `sed "s/__POD_IP__/$POD_IP/g"` on ConfigMap `gnb.yaml`/`ue.yaml` so `linkIp`, `ngapIp`, `gnbSearchList` use pod IP.
  - `net1` on NAD `access-net` (`172.22.0.11/24`, MAC `02:00:00:00:fc:0b`, `gtpIp` in `gnb.yaml`): macvlan `bridge` on host
    `n3-dummy`, L2-adjacent to UPF `access` `172.22.0.3/24`. `gnb` runs `/UERANSIM/build/nr-gnb`, `ue` runs `nr-ue`.
- **Pod `dn`** (same image, `NET_ADMIN` capability): external Data Network on N6 — `net1` on NAD `core-net` with
  `172.22.1.1/24` (= UPF `core.gateway`) and MAC `02:00:00:00:fa:01`, then `sleep infinity`. Its `args` run:
  `ip route replace 10.60.0.0/24 via 172.22.1.3 dev net1 && iptables -t nat -A POSTROUTING -s 10.60.0.0/24 -o eth0 -j MASQUERADE`.
  - Return route `10.60.0.0/24 via 172.22.1.3` lives in `dn` (external DN), NOT in UPF; UPF uses BESS `route_control.py`.
  - **MASQUERADE on `dn` `eth0` is required for Internet (`8.8.8.8`)**: without it `dn` forwards un-NATed `10.60.0.x` out
    `eth0` and host K8s/WAN drops it (N3/N6 still pass while Internet ping is 100% loss). With it: UE → GTP-U → UPF `core`
    → `dn` `net1` → SNAT to `dn` Flannel IP on `eth0` → host/Flannel NAT → Internet, replies reverse. SimApp
    `dns-primary: 8.8.8.8` only advertises a DNS IP in PCO — SD-Core itself does no NAT.
- **Pinned MACs and `values.yaml` consistency**: BESS `route_control.py` never updates a learned MAC for an unchanged IP,
  so keep pinned MACs `02:00:00:00:fc:0b` (gNB `net1`) and `02:00:00:00:fa:01` (`dn` `net1`) — recreating `dn`/`ueransim`
  then never requires `upf-0` restart. Keep IPs/MACs/pool consistent with `5gc-deployments/sdcore/6.2.0/values.yaml`
  (`access.gateway` `172.22.0.11`, `core.gateway` `172.22.1.1`, UPF `core` `172.22.1.3`, UE pool `10.60.0.0/24`).
- **Fresh containerd image load**: `docker_ueransim:v3.2.8` is not on Docker Hub; anonymous SWR pull into `k8s.io` (no Docker):
  ```bash
  ctr -n k8s.io images pull swr.cn-north-4.myhuaweicloud.com/cn_5gc/docker_ueransim:v3.2.8
  ctr -n k8s.io images tag --force swr.cn-north-4.myhuaweicloud.com/cn_5gc/docker_ueransim:v3.2.8 docker.io/library/docker_ueransim:v3.2.8
  ```

### Parameters and policy routing

- **`gnb.yaml` / `ue.yaml`** (full values in `ueransim.yaml` ConfigMap): PLMN `208`/`93`, TAC `1`, slice `sst 0x01, sd 0x010203`,
  `ignoreStreamIds: true`, NCI `0x000000010`; UE `supi: imsi-208930100007500` (SimApp provisions `...7500`–`...7509`),
  key/OPC matching `values.yaml` (`opType: OPC`), APN/DNN `internet`. Never run T1/T1d against SD-Core.
- **UE pool**: `ue-ip-pool: "10.60.0.1/24"` → SMF subnet `10.60.0.0/24` offset 1 (`10.60.0.1` first). `nr-ue` puts
  `10.60.0.x/16` on `uesimtun0` (normal UERANSIM `/16` behavior; DN routes `/24`). Offsets advance across unexpired
  sessions (`10.60.0.29` etc.) — pass does not depend on getting `.1` (SMF-only restart resets to `.1`, approval required).
- **Why `-I uesimtun0` is mandatory**: `nr-ue` leaves main default via `eth0` and adds rule `from <ue-ip> lookup rt_uesimtun0`
  (`default dev uesimtun0 scope link`). Plain `ping 8.8.8.8` uses source `eth0` → Flannel → Internet (`ttl=102`, false
  positive with 0% 5G involvement). `ping -I uesimtun0` binds source `<ue-ip>` (`from <ue-ip> uesimtun0`, `ttl=101`) →
  `rt_uesimtun0` → GTP-U → UPF → DN NAT. Route check: `kubectl -n sdcore-5g exec ueransim -c ue -- ip route get 8.8.8.8 from <ue-ip>`.

### Diagnostics (only when main ping fails), capture and verified baseline

- **Logs on failure**: `kubectl -n sdcore-5g logs ueransim -c gnb --tail=20` (expect `NG Setup procedure is successful`) and
  `-c ue --tail=30` (expect `Initial Registration is successful`, `PDU Session establishment is successful PSI[1]`).
  `PDU Session Establishment Reject ... REQUEST_REJECTED_UNSPECIFIED` + SMF `cause [72]` / `pfcp-agent` `no association found`
  = lost PFCP association → use `core-deploy` reference.md PFCP recovery (`smf` first, `upf-adapter` last, user approval
  required), then recreate `ueransim`/`dn` pods.
- **Hop isolation** (run only after `ping -I uesimtun0 -c 5 8.8.8.8` fails; MTU check uses `-s 1372 -M do` for 1400B DF):
  - N3 L2 direct: `kubectl -n sdcore-5g exec ueransim -c gnb -- ping -I 172.22.0.11 -c 3 172.22.0.3`
  - Tunnel to DN only (skips DN NAT/WAN): `kubectl -n sdcore-5g exec ueransim -c ue -- ping -I uesimtun0 -c 3 172.22.1.1`
  - Reverse DN→UE: `kubectl -n sdcore-5g exec dn -- ping -c 3 <ue-ip>`
  - N6 OK but `8.8.8.8` fails → DN MASQUERADE missing or host/WAN NAT issue; N6 fails with N3 OK → SMF/UPF PFCP session issue.
- **Packet capture**: host `scripts/capture.sh start` (`tcpdump -i any`) captures Flannel N2 SCTP `38412` / SBI, but **misses N3
  GTP-U `2152`**: gNB↔UPF macvlan `bridge` peers on `n3-dummy` switch frames in-kernel without host NIC transmission. Neither
  `docker_ueransim` nor `upf-bess` ships `tcpdump` — prove N3 via `-I uesimtun0` ping + gNB/UE/SMF logs, not host `2152` pcap.
- **Verified baseline (2026-12-31, Helm rev 4, K8s `v1.38.0`)**: UE registered on `10.60.0.1`, `ping -I uesimtun0 -c 5 8.8.8.8`
  `5/5` `0% loss` (`from 10.60.0.1 uesimtun0`, `ttl=101`, avg `188.7 ms`); N3, N6, 1400B DF and DN→UE pings also `0% loss`;
  `detect-env.sh entry` → `sdcore/6.2.0` exit `0`.

## Provisioning (T1 / T1d — coresimrunner)

**Full CLI only.** Every parameter is passed on the command line; omitted flags fall back to
built-in defaults.

Install (the repo moved to the NextCoreAI-Lab org):

```bash
sudo apt-get install libsctp-dev   # needed to build pysctp when no matching wheel exists
pip3 install git+https://github.com/NextCoreAI-Lab/coresimrunner.git@v1.4.0
```

Run on python3.10 — a stale egg-link for a removed python3.8 can shadow the CLI. Deps (`requests`,
`pycrate`, `pysctp`, `loguru`, `tqdm`, `pycryptodome`, `CryptoMobile`) install automatically.

Version / upgrade gotchas (all observed on this host):

- **The version string lies.** Upstream pins `setup.py version="1.0.0"` even on the v1.4.0 branch, so
  `coresimrunner --version` and `pip3 show` both report 1.0.0 regardless of the actual code. Judge by
  capability: `coresimrunner --help` must list `volte` in the mode choices.
- **There are no git tags** — `@v1.4.0` resolves to the *branch* `v1.4.0`. That branch and `main` were
  byte-identical when checked (`git diff --stat origin/v1.4.0 origin/main` empty), both carrying `volte`.
- **Offline / GitHub-blocked hosts**: `setup.py` declares `CryptoMobile @ git+https://github.com/...`
  as a hard requirement, so a plain install hangs on that fetch. With the deps already present, clone
  through a mirror and install without deps:
  ```bash
  git clone https://gh-proxy.com/https://github.com/NextCoreAI-Lab/coresimrunner.git
  cd coresimrunner && git checkout v1.4.0
  pip3 install --no-deps --force-reinstall .
  ```
  This is a normal (non-editable) install — `dist-info`, no egg-link — so the clone can be discarded.

### Parameter set per target

| Flag | open5gs 5G VoNR / 4G | open5gs volte-2.8.0-kamailio-6.1.6 | free5gc |
|---|---|---|---|
| `--core-network` | `open5gs` | `open5gs` | `free5gc` |
| `--core-address` | `172.22.0.1` | `172.22.0.1` | `10.100.200.1` |
| `--webui-port` | `9999` | `9999` | **`5000` — mandatory** |
| `--username` / `--password` | `admin` / `1423` | `admin` / `1423` | `admin` / `free5gc` |
| `--plmn` | `46009` | `46099` | `20893` |
| `--ki` | `12341234123412341234123412340000` | same | `8baf473f2f8fd09487cccbd7097c6862` |
| `--opc` | `71a121bb69baf3c0cc53fb5038a0131f` | same | `8e27b6af0e692e750f32667a3b14605d` |
| `--initial-imsi-index` | `1` | `1` | `1` |
| `--count` | `5` | `2` | `5` |
| `--enable-ims` | yes (pyHSS) | yes (pyHSS) | no |

`--core-address` is the host IP on the core bridge (the docker gateway), because WebUI, pyHSS and
NGAP/S1AP are host-published. `--pyhss-address` defaults to `--core-address`; the pyHSS **port** is
still only settable via the legacy `PYHSS_PORT` env key (8080 in these stacks).

Gotchas:

- `--webui-port` defaults to **9999** (the Open5GS port). Omitting it for free5GC silently targets the
  wrong port — always pass `5000`.
- `--count` defaults to 2 and `--core-network` to `free5gc`; pass both explicitly.
- The IMSI is always a full 15-digit value: `--plmn` + `--initial-imsi-index` expand to
  `<plmn><zero-padded index>`; `--start-imsi` takes precedence over the index.
- `--delete-all` is **open5gs only** and ignores `--count`. `--delete` needs the same
  `--count`/`--initial-imsi-index` range that was provisioned.
- **OAI and srsEPC have no WebUI provisioning** — subscribers come from the seeded `oai_db2.sql`
  (`imsi-208950000000031..034`) and `srsepc/user_db.csv`. Never run `provision` against them.

### Packaged base env (keys with no CLI flag)

A pip install ships a base `.env.example` supplying the few keys that have **no CLI flag**:
`AMF=8000`, `OP_VALUE=` (empty — these stacks use OPc), and the subscription template paths.
`--ki`/`--opc` override the template's `${PERMANENT_KEY}`/`${OPC_VALUE}` placeholders, and
`free5gc_impl` overwrites `plmnID`/`ueId` explicitly — so nothing lands literal in Mongo.
No env file is needed for normal provisioning.

### Verify subscribers

- Open5GS (reads MongoDB directly): `docker exec mongo mongosh open5gs --eval "db.subscribers.find({},{imsi:1,_id:0})"`
- free5GC (different schema, and the image ships `mongo`, not `mongosh`):
  `docker exec mongodb mongo --quiet free5gc --eval 'db.subscriptionData.identityData.find({},{ueId:1,_id:0}).forEach(printjson)'`
- **Benign failure**: the tool prints `Failed: N/N` (pyHSS cross-check) while WebUI/Mongo provisioning
  succeeds; duplicate IMSIs also report Failed. Do not treat as a test failure.

### Verified evidence (2026-12-27, free5gc `4.2.3-tngf`, full CLI)

`--mode provision --core-network free5gc --count 1 --core-address 10.100.200.1 --webui-port 5000
--username admin --password free5gc --plmn 20893 --initial-imsi-index 99 --ki 8baf… --opc 8e27…`
→ `Successfully authenticated with Free5GC` → `Provisioned 1/1 subscriptions successfully`;
`subscriptionData.identityData` count 1 → 2 with `imsi-208930000000099`. The same parameter set plus
`--delete` → `Deleteed 1/1 subscriptions successfully`, count back to 1 (environment left as found).
Re-run after upgrading to the v1.4.0 code with index 98 → `Provisioned 1/1`, then `--delete` →
`Deleteed 1/1`, count back to 1.

## IMS Testing (T6 VoNR / T7 VoLTE / T8 SMS — coresimrunner)

coresimrunner simulates the **whole chain in one host process**: gNB/eNB + UE + NAS + GTP-U +
SIP/RTP client. No terminal container, no compose file, no ZMQ. Consequences:

- Run it **on the docker host**, never inside a container. `--gnb-address` / `--enb-address` is the
  **local host IP** the simulated RAN binds and the core must be able to reach back on.
- Do **not** start the srslte/UERANSIM chains for T6/T7/T8 — they are not used, and a running
  `srsenb_zmq`/`nr_gnb` only competes for the same NGAP/S1AP identity.
- **One IMSI per run** (`--imsi`, else `--initial-imsi-index`). Provision it first (T1) with the
  *same* PLMN/Ki/OPc; on open5gs add `--enable-ims` so pyHSS also gets the IMS subscriber.
- Nothing is torn down automatically — the process exits and the core keeps the UE context until
  its own purge timer fires. Re-running immediately may hit "already registered".

### Learned from the network vs. must be passed

| Endpoint | VoNR (`--mode vonr`) | VoLTE (`--mode volte`) |
|---|---|---|
| AMF / MME | `--core-address`, NGAP/SCTP 38412 | `--core-address`, S1AP/SCTP 36412 (`--mme-port`) |
| UPF / SGW-U GTP-U | **learned from NGAP** PDU-session setup IE | **learned from S1AP** |
| P-CSCF | ⚠️ **not learned** — falls back to `172.22.0.21` | **learned from NAS PCO**; `--pcscf-ip` only overrides |
| IMS domain | auto-derived `ims.mnc<MNC padded to 3>.mcc<MCC>.3gppnetwork.org` | same |

⚠️ The VoNR P-CSCF fallback is an **open5gs** address. On free5gc you MUST pass
`--pcscf-ip 10.100.200.27`, otherwise the REGISTER goes to a black hole (sent, never answered).
`--pcscf-port` is **5060** (SIP) — *not* the `PCSCF_BIND_PORT=3871` in the stack `.env`, which is
Diameter/Rx. Both stacks expose 3871 and 5060; only 5060 carries SIP.

### Per-target IMS parameters

| Flag | open5gs `vonr-*`/`master` | open5gs `volte-2.8.0-kamailio-6.1.6` | open5gs `vowifi-2.8.1` | free5gc `4.3.0-vonr` |
|---|---|---|---|---|
| `--mode` | `vonr` | `volte` | `volte` | `vonr` |
| `--core-network` | `open5gs` | `open5gs` | `open5gs` | `free5gc` |
| `--plmn` | `46009` | `46099` | `46009` | `20893` |
| `--core-address` | `172.22.0.1` | `172.22.0.1` | `172.22.0.1` | `10.100.200.1` |
| `--gnb-address` / `--enb-address` | host `192.168.55.53` | host `192.168.55.53` | host `192.168.55.53` | host on `10.100.200.0/24` |
| `--ki` / `--opc` | `1234…0000` / `71a1…131f` | same | same | `8baf47…6862` / `8e27b6…605d` |
| `--pcscf-ip` | optional (PCO); else `172.22.0.21` | optional (PCO) | optional (PCO) | **`10.100.200.27` — mandatory** |
| `--pcscf-port` | `5060` | `5060` | `5060` | `5060` |
| `--tac` | `000001` | `0001` | `0001` | `000001` |
| `--apn` / `--ims-apn` | `internet` / `ims` | `internet` / `ims` | `internet` / `ims` | — / `ims` (DNN) |
| `--enb-id` / `--enb-cell-id` | — | `1` / `1000000` | `1` / `1000000` | — |
| `--imeisv` | — | `4370816125816151` | `4370816125816151` | — |
| `--caller-phone` / `--callee-phone` | `13012345679` / `13012345678` | same | `13300000011` / `13300000011` (single-UE) | `13012345679` / `13012345678` |
| `--smsc` (T8 only) | `13012345600` | same | `sip:smsc.ims.mnc009.mcc460.3gppnetwork.org` | `13012345600` |

`--core-address` is the **docker bridge gateway** (host side), because NGAP/S1AP, WebUI and pyHSS
are host-published. `--gnb-address`/`--enb-address` is the **host's own routable IP** — on this host
`192.168.55.53` (ens3), which is also what `UPF_ADVERTISE_IP`/`SGWU_ADVERTISE_IP` point at in the
open5gs vonr/volte stacks. The two addresses are different on purpose; do not collapse them.

⚠️ **`--tac` is parsed as HEX** (`int(str(tac), 16)`), not decimal. The stacks use TAC 1, so the
defaults `0001` (VoLTE, 2 bytes) and `000001` (VoNR, 3 bytes) are already correct. Passing `--tac 10`
would mean TAC **16**.

### Phone numbers and SMSC

`13012345679` (caller) / `13012345678` (callee) / `13012345600` (SMSC) are the **upstream reference
numbers** — they are *not* in any repo config file. The MSISDNs actually usable are whatever pyHSS
holds for the provisioned IMSI, so confirm before a call:

```bash
# pyHSS REST (no auth), host-published 8080
curl -s 'http://<core-address>:8080/ims_subscriber/list?page=1&page_size=50'
curl -s 'http://<core-address>:8080/subscriber/list?page=1&page_size=50'
```

On open5gs, T1 with `--enable-ims` creates the `apn`/`auc`/`subscriber`/`ims_subscriber` rows and
derives the MSISDN from the template prefix (`13300000001` → `133000000<index>`), so the upstream
`130123456xx` numbers will **not** match a freshly provisioned subscriber — pass
`--caller-phone`/`--callee-phone` values that exist in pyHSS, or seed those numbers.

Verified on vowifi-2.8.1: caller = callee = `13300000011` (single-UE rule in SKILL.md), SMSC passed as
`sip:smsc.ims.mnc009.mcc460.3gppnetwork.org` (hostname alias, not a number).

### free5gc IMS provisioning gap (important)

**`--enable-ims` is a no-op on free5gc.** The pyHSS client is imported and used only by
`core_network/open5gs_impl.py`; `core_network/free5gc_impl.py` contains zero pyHSS/IMS references.
So on `free5gc/4.3.0-vonr`:

- T1 provisions the **5G** subscriber via the webconsole only.
- The **IMS** subscriber must already exist in that stack's pyHSS (`10.100.200.24`, API on host
  port 8080) with a matching IMSI/MSISDN and the same Ki/OPc. Verify with the `curl` calls above
  before T6/T8; if absent, add it through the pyHSS REST API (`/apn/`, `/auc/`, `/subscriber/`,
  `/ims_subscriber/`) — coresimrunner will not do it for you.
- The `ims` DNN is present in `4.3.0-vonr/config/smfcfg.yaml`, so the IMS PDU session itself is
  supported.

### Reading the tool's output

- register-only: `--skip-call` with no `--sms-text` → stop after REGISTER 200 OK (the upstream-verified
  free5GC flow: REGISTER → 401 → AKAv1-MD5 → 200 OK).
- Every outbound SIP message is printed as `SIP TX -->`, so a capture is not required to see whether
  the REGISTER left. `Phase 1 FAILED: PDU session establishment` / `Phase 2 FAILED: IMS SIP
  registration` are the tool's own stage markers — use them to locate the failure before triaging.

### Verification status — read before claiming a pass

**T7 (VoLTE) and T8 (SMS over IMS) are verified on `open5gs/vowifi-2.8.1` with coresimrunner
v1.4.0** (2026-12-28 — see Verified Evidence below). **T6 (VoNR) still has no verified coresimrunner
pass on this host**: the earlier VoNR success in this repo used the **Dialer `phone_sim`** terminal,
and upstream's verified free5GC 4.3.0 + Kamailio *register-only* run uses its own Ki/OPc
(`465B5CE8…`/`E8ED289D…`), which are **not** this repo's free5GC keys. Treat a first T6 run as
evidence-gathering and report exactly which phase was reached.

## vowifi-2.8.1 IMS bring-up notes (lessons from the verified run)

- **webui needs `DB_URI`.** The open5gs webui reads only `process.env.DB_URI` (default
  `mongodb://127.0.0.1/open5gs`); `MONGO_IP` feeds the NF init scripts, not the webui. Without
  `DB_URI=mongodb://${MONGO_IP}/open5gs` it crashes at startup (`ECONNREFUSED 127.0.0.1:27017`).
  This line is now present in every open5gs deploy yaml's webui service. free5gc's webui is different
  (reads `config/webuicfg.yaml`) and needs no `DB_URI`.
- **CSCF image auto-runs Kamailio — do not also exec the init.** The current SWR
  `docker_kamailio:v6.1.3` has `CMD=[/kamailio_init.sh]`, so pcscf/icscf/scscf/smsc start Kamailio on
  their own (logs via `docker logs <cscf>`). Manually `docker exec … /kamailio_init.sh` launches a
  *second* instance → `daemonize(): running process found in the pid file` → the container exits 255.
  (An older cached v6.1.3 image was `sleep infinity` and needed the manual exec; `pull_policy: always`
  replaced it.) If a CSCF is idle, `docker restart <cscf>` — never double-start.
- **Shared pyHSS MySQL + MSISDN collision.** The `docker_open5gs_dbdata` volume is shared across
  open5gs stacks and already held `46099` rows with MSISDN `13300000001/002`. coresimrunner's
  `create_ims_subscriber` treats a duplicate-key on **msisdn** as "already exists; reusing" and skips
  the row, so a new PLMN (`46009`) reusing those MSISDNs gets **no** `ims_subscriber` → REGISTER
  `403 Forbidden - HSS User Unknown`. Fix: use fresh MSISDNs (`13300000011/12`) and PUT
  `/ims_subscriber/` rows for the new IMSI with the `46009` realm/scscf.

## Packet Capture (automatic)

- `scripts/capture.sh start [iface]` before the test, `stop` after; pcap → `pcaps/cap-<ts>.pcap`
  (gitignored, created on demand). `iface` defaults to `any`; pass a bridge `br-<id>` to narrow.
- One filter for all test types, always `not port 22 and (…)`: NGAP/S1AP `sctp 38412/36412`, GTP-U
  `udp 2152`, PFCP `udp 8805`, IKEv2 `udp 500/4500` and IPsec ESP `ip proto 50` (NWu: same-subnet UE↔N3IWF
  uses ESP protocol 50, not UDP 4500 NAT-T), SBI `tcp 7777/8000/80`, Diameter `3868` (+`sctp 3868`) / Rx `3871`,
  SIP `5060/4060/6060/7090`, pyHSS REST `tcp 8080`.
- Read with `tshark -r <pcap>`; for NR/LTE the GTP-U inner IP/ICMP proves the bearer (a bare `ping 8.8.8.8`
  via `eth0` does not). For NWu (T9), GTP-U `2152` to/from UPF between N3IWF and UPF carries the inner
  PDU traffic — ESP on NWu itself is encrypted on the wire (IKE `500` + ESP `ip proto 50` proves SA).

## Verified Evidence

- **VoWiFi registration + internet PDU via n3iwue vs free5gc/4.3.0-vowifi** (2026-12-28, re-confirmed
  2026-12-29, `n3iwue` IMSI `208930000000001`, Kamailio v6.1.6 IMS): IKEv2/IPsec child SA up, NAS
  **Registration Accept** via N3IWF `10.100.200.15` (followed by benign `Unknown NAS Message Type: 84`
  Configuration Update Command); **PduSession Created** with `10.60.0.1` on `gretun-id-2-1`
  (`vrf-pdu-1` table `101`, parent XFRMi `ipsec-2`), SMF `Allocated PDUAdress[10.60.0.1]` + PFCP Session
  Establishment Accepted, and `ping -I gretun-id-2-1 8.8.8.8` 2/2 (~190 ms) through the tunnel (built-in
  VRF ping fails on read-only `/sys/fs/cgroup/vrf` as documented). Stock binary only created the
  `internet` PDU despite `ims` already in `n3uecfg.yaml` `SmPolicy` (DNN hardcoded `"internet"` — see
  T9/n3iwue section) → **`ims` PDU via `n3iwue` and simultaneous dual PDU remain unverified (need patched
  `n3iwue` image)**. Separately, Dialer's Python `NwuTunnel` (`nwu_tunnel.py`) did establish `dnn: ims`
  PDU sessions (`10.62.0.1`/`10.62.0.2` for IMSI `...001`/`...002`, released after test) on this core,
  proving SMF/UPF `ims` pool + slice `1-010203` provisioning work when the UE actually requests DNN `ims`.
  SIP REGISTER / VoWiFi call over the tunnel still unverified (`n3iwue` has no SIP client; pyHSS has
  no IMS subscribers by default).
- **T2 vs vowifi-2.8.1** (`v2.8.1-embedded`, MME `172.22.0.9`): `Found PLMN Id=46009, TAC=1` →
  `Network attach successful. IP: 172.28.0.3`; MME `Attach complete (imsi 460090000000001)`;
  `ping -I tun_srsue 172.28.0.1` 3/3, 0% loss.
- **T7 VoLTE vs vowifi-2.8.1** (v1.4.0, 2026-12-28, IMSI `460090000000001`, MSISDN `13300000011`):
  attach + IMS PDN (P-CSCF `172.22.0.21` via PCO, SGW-U `192.168.55.53`) → REGISTER `401`→`200 OK` →
  INVITE `100`/`183`/`200 OK - Call answered!` → ACK → BYE `200 OK`; summary `VoLTE Call: ESTABLISHED`.
  Single-UE loopback: caller = callee = `13300000011`.
- **T8 SMS vs vowifi-2.8.1** (same UE, `--skip-call --smsc sip:smsc.ims.mnc009.mcc460.3gppnetwork.org
  --sms-text "Hello VoWiFi SMS"`): MESSAGE (RP-DATA) → `202 Accepted`; MT RP-ACK → `200 OK`;
  summary `SMS over IMS: OK`.
- **T3 srsepc chain** (2026-12-26, `docker-compose-srsepc-4g.yaml`, no env file): `Found PLMN Id=00101`
  → `Network attach successful. IP: 10.60.0.2`; srsepc `SPGW Allocated IP … E-RAB id 5` →
  `Attach Complete`; `ping -I tun_srsue 10.60.0.1` 4/4, 0% loss. Bearer proven by host capture: UDP/2152
  GTP-U, TEID 1 uplink, inner `10.60.0.2 ⇄ 10.60.0.1`. ⚠️ bare `ping 8.8.8.8` is NOT evidence (eth0
  default route → docker NAT answers it).
- **T3 SGi egress** (automatic via two mounted hooks; no sidecar / host route / firewall): after a clean
  `down`/`up -d`, UE `ip route get 8.8.8.8` → `via 10.60.0.1 dev tun_srsue`; `ping -I tun_srsue
  10.60.0.1` 4/4 and `ping 1.1.1.1` 10/10, 0% loss; capture shows inner `10.60.0.2 > 8.8.8.8` (TEID 1)
  + reply (TEID 2). Control: removing only the srsepc-netns MASQUERADE rule → 100% loss, restoring → 0%
  (rule serves the bearer, doesn't bypass the tun); host nat/route tables never hold `10.60.0.0/24`.
  Hooks: `srsepc/sgi-nat-init.sh` entrypoint installs the netns MASQUERADE (apt-installs iptables once,
  non-fatal); `srsue_zmq` `post_start` sets the default route via `tun_srsue` (srsUE 23.11 `[gw]` won't).
  Rule dies with the container. ⚠️ judge loss with 1.1.1.1 (8.8.8.8 rate-limits ICMP), path with capture.
- **T4**: gNB NG-Setup only against a 5G AMF (gap 2); no end-to-end pass yet.

## Known Gaps & Constraints

1. **No IMS/SIP client in srsRAN/UERANSIM/n3iwue** — dial/SMS are N/A with those terminals (`n3iwue`
   establishes PDU sessions only); coresimrunner (T6/T7/T8) brings its own SIP/RTP client over NR gNB
   or 4G eNB RAN, not over N3IWF NWu.
2. **`gnb_zmq` speaks NGAP, not S1AP** — fails on a 4G MME (`Failed to initiate NG connection`);
   works on a vonr AMF `172.22.0.10` (`NG connection successful`). To experiment: run a vonr stack
   (one at a time) with a **scratch copy** of `env/open5gs-endc.env` setting `MME_IP=172.22.0.10`
   (fed to init var `AMF_IP`); keep the original unchanged.
3. **srslte NR UE attach blocked** — `ue_5g_zmq` loops `PBCH-MIB: CRC failed`; restart doesn't clear
   it. Use UERANSIM (T5) for 5G SA. Working radio params (band 3, sync raster 1805+n×0.2 MHz):
   - gNB: `n_prb=50` (100 → `Error deriving NR cell parameters`), `dl_arfcn=368480` (368500
     off-raster), `coreset0_idx=8` (≥6 for ≥48 RB; 10 overlaps SSB), PCI 500.
   - UE: `dl_nr_arfcn=368480`, `ssb_nr_arfcn=368450`, `nof_prb=52`.
4. **usim OP vs OPc** — `ue_zmq.conf` uses `opc = UE1_OP` (correct); `ue_5g_zmq.conf` uses
   `op = UE1_OP` (milenage derives OPc from OP → wrong for an OPc value). Switch to `opc =` before
   pursuing 5G SA.
5. **Image/scenario pairing** — `docker_open5gs:v2.8.0` lacks 4G NF configs →
   `mme/hss/sgwc/sgwu/pcrf` exit 127 under the volte yaml; use `vowifi-2.8.1` (`v2.8.1-embedded`)
   for 4G attach.
6. **4G user-plane reachability** — SGW-U advertises the host IP on GTP-U 2152; the vowifi yaml
   publishes `2152:2152/udp` (master/553bcc6 advertises bridge `172.22.0.6` instead). Without it:
   attach OK, ping 100% loss.
7. **One chain at a time** — T2/T3 share container names `srsenb_zmq`/`srsue_zmq`; T4 shares IPs/ZMQ
   ports (`.22:2000`, `.34:2001`) and the config dir. Cores start without terminal containers, so a
   running core never conflicts. srsUE is single-UE per container (multi-UE needs extra config copies).
8. **coresimrunner `4g-test` stalls on srsLTE** — its ESM INFORMATION RESPONSE lacks NAS integrity
   protection (`esm_information_transfer_flag=0`), srsLTE discards it → attach times out. Use the
   srslte chain (T2/T3) for 4G entry on srsEPC/srsLTE; never the tool for entry on OAI/srsEPC.
   T7/T8 unaffected (`--mode volte` attaches to a real Open5GS MME).
9. **free5gc VoWiFi PDU failure was a chain, not a n3iwue NAS mismatch** — missing gtp5g → UPF PFCP
   stuck `setting-up` → SMF `UE IP pool exhausted` → PDU 500; after loading gtp5g the SMF still held
   the leaked pool and panicked `invalid argument to Intn` (rand.Intn(0)) → 500. (Correction to an
   earlier note: the UE's `Unknown NAS Message Type: 84` is `0x54` Configuration Update Command, which
   AMF sends on every successful registration — NOT a PDU reject symptom; PDU rejects ride inside
   `DLNASTransport` `0x68`.) **Restart SMF after any UPF/gtp5g recovery** → PDU + PFCP + tunnel ping succeed. gtp5g: rebuild v0.9.5 from `/root/5gc/gtp5g` for the
   running kernel (`make clean` first, else insmod fails "Invalid module format"), `insmod gtp5g.ko`
   + `docker restart upf`. n3iwue's built-in VRF ping fails on read-only `/sys/fs/cgroup/vrf`; use
   `ping -I <gretun iface>`. coresimrunner `--mode vonr` on free5gc needs `--gnb-address <bindable
   host IP>` (default `192.168.100.10` → EADDRNOTAVAIL) **and** the SCTP PPID host-order patch
   (`ppid=socket.htonl(60)`) in the *installed* `integration/integrated_gnb.py` (else AMF discards
   `PPID != 60`); with both, NGAP connects but 5G AKA ends in `Send Authentication Reject` (UE
   K/OPc/SQN vs the provisioned subscription) → call/SMS still blocked at auth, not PDU.
   pyHSS fresh volume crash-loops on the `create_all` race (restart until API binds); create with
   **PUT**, not POST.
10. **Stock `n3iwue` multi-PDU & container constraints** — DNN hardcoded `"internet"` + `SmPolicy[0]`
    SNSSAI only + one session per registration (adding `ims` to `SmPolicy` in YAML has no effect on
    stock binary); config path `./config/n3ue.yaml` hardcoded (`-c`/`-h` ignored, `-h` runs a real
    attach); `Security.SQN` written back to mounted host YAML on AKA; built-in `TestConnectivity` and
    any `ip vrf exec` fail with read-only `/sys/fs/cgroup/vrf` (use `ping -I <gre-iface>`); `SIGTERM`
    deregisters cleanly but leaves GRE/XFRM/VRF links (follow with `/n3iwue/clean.sh`). Multi-PDU
    patch must also serialize `CREATE_CHILD_SA` vs NAS TCP accept or key per-PDU `Temporary*` state by
    PDU Session ID (see n3iwue section above).
