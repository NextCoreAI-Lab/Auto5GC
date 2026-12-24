# 5GC Deployment Reference

## Open5GS Scenarios (`open5gs/`)

Common properties (all scenarios):

- Network: `docker_open5gs_default`, 172.22.0.0/24, gateway 172.22.0.1 (host-owned IP on the bridge).
- Images: `swr.cn-north-4.myhuaweicloud.com/cn_5gc/docker_open5gs:<tag>`, `docker_kamailio:v6.1.3`,
  `docker_swu_client:da68435-embedded`, `docker_osmoepdg:da68435-embedded`, `docker_osmomsc:latest`, etc.
- NF configs are rendered at container start from `.env` (`COMPONENT_NAME` selects the NF) — nothing to edit.
- Host-published ports (5G vonr stacks): webui `9999`, AMF NGAP `38412/sctp`, pyHSS `8080`, Grafana `3000`.
  4G stacks: MME S1-MME `36412/sctp` instead of AMF.
- Volumes (fixed names): `mongodbdata` / `dbdata` / `grafana_data` (vowifi uses
  `docker_open5gs_mongodbdata` / `docker_open5gs_dbdata`). `down` keeps them; `down -v` resets subscribers.
- WebUI login: `admin` / `1423`. PLMN: 46009. IMS DNS `172.22.0.15`, UPF `172.22.0.8`, P-CSCF
  `172.22.0.21:5060`, SMSC container at `SMSC_IP=172.22.0.33`.

Scenario selection:

| Scenario | Version | IMS choice | Use for |
|---|---|---|---|
| `vonr-2.7.7` | release v2.7.7 | Kamailio (custom build) | stable reference 5G VoNR |
| `vonr-2.8.1-beta` | dev branch 2.8.1 | docker_open5gs Kamailio | latest-branch testing |
| `vonr-2.8.1-gamma` | dev branch 2.8.1 | official Kamailio v6.1.3 | latest-branch testing, official Kamailio |
| `vonr-opensips-2.8.1` | dev branch 2.8.1 | OpenSIPS | IMS-variant testing |
| `master/553bcc6` | master @553bcc6 | Kamailio | bleeding-edge core |
| `volte-2.8.0` | release v2.8.0 | Kamailio + Osmocom CS (osmohlr/osmomsc) | 4G VoLTE testing — needs a v2.8.0 image WITH 4G NF configs baked (absent on this host; see quirk below) |
| `volte-2.8.0-asan` | release v2.8.0 + ASAN | same | memory-error vuln repro only (slow) |
| `vowifi-2.8.1` | release v2.8.1 | Kamailio + osmoepdg + swu_client | VoWiFi (SWu/IKEv2) testing; also the working 4G attach stack (image `v2.8.1-embedded` has all 4G NFs baked) |

**4G stacks: image pairing & user-plane**

- 4G NF configs (`mme/hss/sgwc/sgwu/pcrf`) are rendered from `/mnt/<nf>/<nf>_init.sh` **baked into the
  image**. The local `docker_open5gs:v2.8.0` image has none — those NFs exit 127 (`/mnt/mme/mme_init.sh:
  not found`) under the volte yaml. For 4G attach testing use `vowifi-2.8.1` (`v2.8.1-embedded`).
- SGW-U advertises `SGWU_ADVERTISE_IP` for GTP-U; on this host it is the **host** IP
  (192.168.55.53), so the vowifi yaml publishes `2152:2152/udp` on sgwu — without it the UE attaches
  but downlink never arrives (ping 100% loss). `master/553bcc6` instead advertises the bridge IP
  (`SGWU_ADVERTISE_IP=172.22.0.6`) and needs no port publish.

Additional `.env` keys in vowifi: `OSMOEPDG_IP=172.22.0.41`, `SWU_CLIENT_IP=172.22.0.42`,
`UPF_TUNTAP_MODE=tun` (`ogstun`/`ogstun2`). The `swu_client` container runs the SWu-IKEv2 emulator
(`python3 /SWu-IKEv2/swu_emulator.py -d $OSMOEPDG_IP ...`) with `UE1_IMSI/KI/OP` from `.env`.

## OAI CN5G (`oai/`)

| Version | Images | Quirks |
|---|---|---|
| `2.2.0`, `2.2.1` | official `oaisoftwarealliance/*:v2.2.x` | plain HTTP/2 SBI; MySQL seed `../database/oai_db2.sql`; verified end-to-end with UERANSIM (imsi-208950000000031, SST 222 / SD 00007B, DNN `oai`) |
| `2.2.1-tls` | `:develop` images | TLS SBI via HAProxy `oai-sbi-proxy` (only AMF/SMF do TLS upstream); run `./generate_certs.sh` before up |
| `develop` | `:develop` rolling | `pull_policy: always`; static IPs on demo-oai-public-net (mysql .2 nrf .3 amf .4 smf .5 upf .6 udm .7 udr .8 ausf .9 ext-dn .10); core-only compose |

Network `demo-oai-public-net` 172.20.0.0/16 (gateway 172.20.0.1). AMF publishes `38412/sctp` on the host —
if busy, override with `ports: !override ["38413:38412/sctp"]` in a compose override file.
gnbId/PLMN/TAC for UE simulators: PLMN 20895, TAC 0xa000.

## free5GC (`free5gc/`)

Shared `../config` (NF YAMLs + UERANSIM gnb/ue configs) and `../cert` bind mounts; PLMN 208/93 (PLMN `20893`),
TAC `000001`.

| Version | Network | Notes |
|---|---|---|
| `4.3.0` (baseline) | `430_privnet` (10.100.200.0/24) | official `free5gc/*:v4.3.0` (`tngf`/`nef`/`ueransim` `:latest`); webui `:5000` admin/free5gc; AMF `10.100.200.16`, NGAP host-published `38412`; `tngf` exits by design; empty `dbdata` → provision first (imsi-208930000000001..005, Ki `8baf473f2f8fd09487cccbd7097c6862`, OPc `8e27b6af0e692e750f32667a3b14605d`) |
| `4.2.2` / `4.2.3` | 10.100.200.0/24 | same shared config/cert scheme |
| `4.2.3-n3iwf` | — | adds N3IWF (untrusted non-3GPP access) |
| `4.2.3-ulcl` | — | ULCL topology gNB→I-UPF→PSA-UPF; UE pool 10.60.0.0/16; `mongodbdata` volume `ulcl_dbdata` pre-seeded (imsi-208930000000001); UE config `config/uecfg-ulcl.yaml` |
| `latest` | — | rolling official latest tags |

Only ONE free5GC version can run at a time (shared bridge + container names `amf`, `smf`, `upf`, `mongodb`,
`ueransim`, ...). Built-in UERANSIM for quick smoke: `docker exec -it ueransim bash -c "./nr-ue -c ./config/uecfg.yaml"`.

## srsEPC (`srsepc/`)

- Image `docker_srslte:v23.11` (contains `srsepc`, `srsenb`, `srsue`; also `openverso/srsran:22_04_1` exists
  but is older). `srsepc` runs `srsepc /etc/srsran/epc.conf`; privileged for the SGi tun
  (`srs_spgw_sgi`, 172.16.0.1).
- The compose starts the CORE only (`srsepc`, 172.23.0.10) on `srs_epc_net` 172.23.0.0/24 — terminal
  (eNB/UE) containers never start with the core. The radio chain (`srsenb_zmq` 172.23.0.25 +
  `srsue_zmq` 172.23.0.26) is brought up on demand via `../srslte/docker-compose-srsran-4g.yaml` with
  profile `../srslte/env/srsepc.env` (ue-test T3); eNB/UE mount `../srslte/config` and start via the
  image entrypoint `srslte_init.sh` with `COMPONENT_NAME=enb_zmq`/`ue_zmq` (placeholders substituted
  from the chain profile).
- `epc.conf`: PLMN 001/01, TAC 1, APN `internet`, MME + SGW-C GTP-U bind `172.23.0.10`, DNS 8.8.8.8.
- `user_db.csv` subscribers (MILENAGE row usable by srsUE / coresimrunner):
  - `ue2,mil,001010123456780,00112233445566778899aabbccddeeff,opc,63bfa50ee6523365ff14c1f45f88737d,8000,7,dynamic`
- No WebUI/REST provisioning — add subscribers by appending rows to `user_db.csv`, mirror the
  credentials into `.env` (`UE1_*`), and `docker compose restart srsepc`.
- Attach verification is terminal testing — owned by the `ue-test` skill (T3, chain profile
  `../srslte/env/srsepc.env`; that skill's reference.md holds the verified evidence). UE/eNB runtime
  logs land in `../srslte/config/`.
- MME reachability for the on-demand chain: `172.23.0.10:36412` inside `srs_epc_net` (bridge IP).

## Teardown Semantics

| Command | Effect |
|---|---|
| `docker compose -f <yaml> down` | stops/removes containers + network; **volumes kept** (subscribers survive) |
| `docker compose -f <yaml> down -v` | also removes the fixed-name volumes (clean DB) — REQUIRED when switching Open5GS scenarios or re-seeding OAI/free5GC DBs |
| `docker compose -f <yaml> down -v --remove-orphans` | use if a previous partial `up` left strays |

Do NOT `-v` blindly if the user wants to keep subscriber state; ask when unsure.

## Failure Triage

| Symptom | Likely cause | Fix |
|---|---|---|
| `network docker_open5gs_default ... already exists / subnet overlap` | another Open5GS stack (or leftover network) running | `docker compose -f <other-yaml> down` or remove the stale network after confirming nothing uses it |
| `port already allocated` (38412/36412/9999/5000/8080/3000) | two families up at once | bring the other core down (rule: one core at a time) |
| Open5GS NF restart-loop | stale DB from a different scenario | `down -v`, then `up -d` again |
| 4G NFs (`mme`/`hss`/`sgwc`/`sgwu`/`pcrf`) `Exited (127)` | image lacks the 4G NF configs (`v2.8.0` tag) | use `vowifi-2.8.1` (`v2.8.1-embedded`) |
| 4G UE attaches but DL data / ping 100% loss | SGW-U advertises host IP, GTP-U 2152 not published | vowifi yaml publishes `2152:2152/udp` on sgwu; check `docker exec sgwu ss -lnup \| grep 2152` |
| OAI UDR/NRF crash early | MySQL still loading the seed SQL (~3 min) | wait for `mysql` healthy; UDR retries only briefly |
| free5GC `tngf` restarting | known: hard-coded bind IP 192.168.1.103, host networking | ignore unless testing TNGF |
| webui container up but API 401 | wrong credentials (Open5GS admin/1423, free5GC admin/free5gc) | align `USERNAME/PASSWORD` in the coresimrunner env |
