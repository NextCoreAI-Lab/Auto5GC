# Terminal Testing Reference (srsRAN + UERANSIM)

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
| Compose + env | `docker-compose-srsran-4g.yaml` + `env/open5gs-4g.env` | `docker-compose-srsran-endc.yaml` + `env/open5gs-endc.env` | `docker-compose-srsran-4g.yaml` + `env/srsepc.env` |
| Components | `enb_zmq` + `ue_zmq` | `gnb_zmq` + `ue_5g_zmq` | `enb_zmq` + `ue_zmq` (same compose as T2) |
| Containers | `srsenb_zmq` / `srsue_zmq` | `srsenb_gnb` / `srsue_5g` | `srsenb_zmq` / `srsue_zmq` ⚠ same names as T2 |
| CP anchor | MME `172.22.0.9` (S1AP) | `MME_IP` env (fed to init var `AMF_IP`) | srsepc `172.23.0.10` (S1AP) |
| Network | `docker_open5gs_default` (external) | same | `srs_epc_net` (created by the core-only srsepc stack) |
| PLMN | 460/09 | 460/09 | 001/01 |
| IPs | eNB `.22`, UE `.34`, gNB `.37` | same (shared) | eNB `.25`, UE `.26` |
| UE creds | `UE1_*` from env | same | `srsepc/.env` → `user_db.csv` ue2 row |
| UE IP / pool | open5gs pool `172.28.0.x` (gw `.1`) | — | static `172.16.0.2` (gw `.1`) |

`env/open5gs-4g.env` ≡ `env/open5gs-endc.env` core params: `CORE_NET_NAME=docker_open5gs_default`,
`MCC=460`, `MNC=09`, `MME_IP=172.22.0.9`, `SRS_ENB_IP=172.22.0.22`, `SRS_UE_IP=172.22.0.34`,
`SRS_GNB_IP=172.22.0.37`, `UE1_IMSI=460090000000001`, `UE1_KI=12341234123412341234123412340000`,
`UE1_OP=71a121bb69baf3c0cc53fb5038a0131f` (this is the **OPc** from WebUI/Mongo).
`env/srsepc.env`: `CORE_NET_NAME=srs_epc_net`, `MCC=001`, `MNC=01`, `MME_IP=172.23.0.10`,
`SRS_ENB_IP=172.23.0.25`, `SRS_UE_IP=172.23.0.26`, ue2 credentials (IMSI `001010123456780`,
Ki `00112233445566778899aabbccddeeff`, OPc `63bfa50ee6523365ff14c1f45f88737d`) — mirror of
`srsepc/.env` + the `user_db.csv` ue2 row. Chain env profiles exist for Open5GS and srsepc;
free5GC/OAI chains would need new profiles (their network names + reserved IPs).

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

## Provisioning (T1 — coresimrunner's only remaining role)

- Profiles live in `skills/ue-test/scripts/env/` (`open5gs-5g.env`, `open5gs-4g.env`, `free5gc.env`,
  `oai.env`, `srsepc.env`). Open5GS: PLMN `46009`, IMSI range `46009000000000N`,
  Ki `12341234123412341234123412340000`, OPc `71a121bb69baf3c0cc53fb5038a0131f` — matches the chain env.
- Verify subscribers (Open5GS reads MongoDB directly):
  `docker exec mongo mongosh open5gs --eval "db.subscribers.find({},{imsi:1,_id:0})"`.
- **Benign failure**: tool prints `Failed: N/N` (pyHSS cross-check) while WebUI/Mongo provisioning
  succeeds; duplicate IMSIs also report Failed. Do not treat as a test failure.
- Install/repair: `pip3 install git+https://github.com/hackeryounow/coresimrunner.git@v1.4.0`
  (deps: `pycrate`, `pysctp`, `CryptoMobile`, `pycryptodome`, `loguru`, `tqdm`; run on python3.10 —
  a stale egg-link for a removed python3.8 can shadow the CLI).

## Verified Evidence

- **T2 vs vowifi-2.8.1** (`v2.8.1-embedded`, MME `172.22.0.9`): UE `Found PLMN: Id=46009, TAC=1` →
  RRC Connected → `Network attach successful. IP: 172.28.0.3`; MME `Attach complete (imsi 460090000000001)`;
  `docker exec srsue_zmq ping -I tun_srsue -c 3 172.28.0.1` → 3/3, 0% loss (~37 ms).
- **T3 srsepc chain**: attach IP `172.16.0.2`, ping `172.16.0.1` 3/3 — same configs/IPs as the
  former in-stack chain, now started on demand via `env/srsepc.env` (re-verified after the
  core/chain split; see core-deploy reference for the core itself).
- **T4**: gNB NG-Setup succeeds only against a 5G AMF (see gap 2); no end-to-end pass yet.

## Known Gaps & Constraints

1. **No IMS**: srsRAN_4G has no IMS client — VoNR/VoLTE/VoWiFi dial, SMS are N/A with this chain.
2. **`gnb_zmq` speaks NGAP**: pointed at the 4G MME it logs `Failed to initiate NG connection`
   (an MME speaks S1AP, not NGAP); pointed at the vonr-gamma AMF (`172.22.0.10`) it logs
   `NG connection successful` and the AMF accepts the gNB (`gNB-N2 accepted [172.22.0.22]`).
   To experiment: run the vonr stack instead of vowifi (shared 172.22.0.0/24 + fixed NF IPs — one
   stack at a time) and use a **scratch copy** of `env/open5gs-endc.env` with `MME_IP=172.22.0.10`
   (the compose feeds it to the init var `AMF_IP`). Keep `env/open5gs-endc.env` itself unchanged.
3. **5G SA UE attach blocked**: `ue_5g_zmq` syncs the NR SSB but loops `PBCH-MIB: CRC failed`
   in `config/ue.log`; srsUE restart does not clear it. Working radio params so far (band 3,
   sync raster 1805 + n×0.2 MHz):
   - gNB: `n_prb=50` (10 MHz; 100 fails `Error deriving NR cell parameters`), `dl_arfcn=368480`
     (1842.4 MHz; 368500 is off-raster), `coreset0_idx=8` (needs ≥6 for ≥48 RB; 10 overlaps the SSB), PCI 500.
   - UE: `dl_nr_arfcn=368480`, `ssb_nr_arfcn=368450` (gNB-derived SSB position), `nof_prb=52`.
   For 5G SA registration use UERANSIM (T5) instead — this blocker affects only the srslte NR UE.
4. **usim key caveat**: `ue_zmq.conf` uses `opc = UE1_OP` (value consumed directly as OPc — correct
   for Open5GS OPC values), but `ue_5g_zmq.conf` uses `op = UE1_OP` (milenage **derives** OPc from OP).
   Feeding an OPc into `op` yields a wrong OPc → NR auth would fail; pursuing 5G SA requires changing
   that line to `opc =`.
5. **Image/scenario pairing**: the local `docker_open5gs:v2.8.0` image lacks 4G NF configs in `/mnt`
   → `mme/hss/sgwc/sgwu/pcrf` exit 127 under the volte yaml; 4G attach tests need `vowifi-2.8.1`
   (`v2.8.1-embedded` has all 4G NFs baked).
6. **4G user-plane**: SGW-U advertises `SGWU_ADVERTISE_IP` (the **host** IP on this host) with GTP-U
   2152 — the vowifi yaml publishes `2152:2152/udp` on sgwu so the advertised address is reachable
   (master/553bcc6 instead advertises the bridge IP `172.22.0.6`). Without this: attach OK, ping 100% loss.
7. **Exclusivity**: the T2 and T3 chains share container names `srsenb_zmq`/`srsue_zmq`; T4 shares
   the same IPs/ZMQ ports (`.22:2000`, `.34:2001`) and the config dir — run exactly one chain at a
   time. Core stacks (srsepc included) start WITHOUT terminal containers, so a running core never
   conflicts. srsUE is single-UE per container; multi-UE needs extra config copies.
8. **coresimrunner × srsLTE attach**: the tool's 4G UE sends the ESM INFORMATION RESPONSE without NAS
   integrity protection (`esm_information_transfer_flag=0`); srsLTE discards it and the attach stalls
   until the tool times out (auth/security mode pass first). Terminal attach must use the srslte
   chain — the tool stays provisioning-only (T1).
