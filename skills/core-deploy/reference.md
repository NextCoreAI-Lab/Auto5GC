# 5G/EPC Deployment Reference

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
Core identity for RAN peering: PLMN 20895, TAC 0xa000.

## free5GC (`free5gc/`)

Most variants bind-mount shared `../config` (NF YAMLs + UERANSIM gnb/ue configs) and `../cert`;
`4.3.0-vonr` and `4.3.0-vowifi` use self-contained `./config` + `.env` (still `../cert`). PLMN 208/93
(PLMN `20893`), TAC `000001`.

| Version | Network | Notes |
|---|---|---|
| `4.3.0` (baseline) | `430_privnet` (10.100.200.0/24) | official `free5gc/*:v4.3.0` (`tngf`/`nef`/`ueransim` `:latest`); webui `:5000` admin/free5gc; AMF `10.100.200.16`, NGAP host-published `38412`; `tngf` exits by design; empty `dbdata` → provision first (imsi-208930000000001..005, Ki `8baf473f2f8fd09487cccbd7097c6862`, OPc `8e27b6af0e692e750f32667a3b14605d`) |
| `4.3.0-vowifi` | `430_vowifi_privnet` (10.100.200.0/24, bridge `br-free5gc`) | N3IWF + Kamailio v6.1.6 IMS + idle `n3iwue`; no `tngf` service; self-contained `./config` + `.env`; details below |
| `4.2.2` / `4.2.3` | 10.100.200.0/24 | same shared config/cert scheme |
| `4.2.3-n3iwf` | `privnet` (10.100.200.0/24, bridge `br-free5gc`, project `423-n3iwf`) | adds N3IWF (`10.100.200.15`, IKE `500/4500`, inner tunnel `10.0.0.1`, UE inner pool `10.0.0.0/24`) + idle `n3iwue` (`10.100.200.203`); shared SMF/UPF support DNN `internet` ONLY (`1-010203` pool `10.60.0.0/16`, `1-112233` pool `10.61.0.0/16`); `../config/n3uecfg.yaml` `SmPolicy` `internet` (`010203`) + `internet2` (`112233`) — keep `ims` out of it; `upfcfg.yaml` `forwarder: gtp5g` needs host `gtp5g`; `tngf` exits by design; Internet-only testing → `ue-test` T9 |
| `4.2.3-ulcl` | — | ULCL topology gNB→I-UPF→PSA-UPF; UE pool 10.60.0.0/16; `mongodbdata` volume `ulcl_dbdata` pre-seeded (imsi-208930000000001); UE config `config/uecfg-ulcl.yaml` |
| `latest` | — | rolling official latest tags |

Only ONE free5GC version can run at a time (shared bridge + container names `amf`, `smf`, `upf`, `mongodb`,
`ueransim`, ...). The stack does ship `ueransim` and (on N3IWF variants) `n3iwue` containers, but they
are terminal assets — driving them is `ue-test` T5 / T9, not a deployment step.

**`4.3.0-vowifi` details**

- **Naming**: compose services for core NFs are prefixed `free5gc-*` (`free5gc-smf`, `free5gc-upf`,
  `free5gc-n3iwf`, `free5gc-webui`) with bare `container_name` (`smf`, `upf`, `n3iwf`, `webui`). IPs: UPF
  `.3`, NRF `.4`, SMF `.5`, PCF `.7`, AUSF `.9`, UDR `.11`, UDM `.12`, AMF `.16`, MongoDB `.20`.
- **N3IWF / UE**: N3IWF `10.100.200.15` (`n3iwfcfg.yaml`: IKE `500`/`4500`, N3 `.15`, `ipSecTunnelAddress`
  `10.0.0.1`, `ueIpAddressRange` `10.0.0.0/24`). `n3iwue` service (`free5gc/n3iwue:latest`,
  `10.100.200.203`) runs `sleep infinity` after setting default route via `10.100.200.1` metric 203 and
  mounts `./config/n3uecfg.yaml` → `/n3iwue/config/n3ue.yaml`. Its `SmPolicy` **already contains both**
  `internet` and `ims` (`SST: 1`, `SD: 010203`) — no edit needed; execution is `ue-test` T9.
- **DNNs / pools** (`smfcfg.yaml` + `upfcfg.yaml`): slice `1-010203` has `internet` (`10.60.0.0/16`, DNS
  `8.8.8.8`) and `ims` (`10.62.0.0/16`, DNS `10.100.200.21`); slice `1-112233` has `internet`
  (`10.61.0.0/16`) only. UPF runs `./upf-iptables.sh` (MASQUERADE `eth0`, but exempts destination
  `10.100.200.0/24` so UE↔P-CSCF traffic is not NATed) then `./upf` (`forwarder: gtp5g`, needs the host
  `gtp5g` kernel module loaded before `up -d`).
- **IMS sidecar** (Kamailio `v6.1.6` images with v6.1.3 templates, rendered from `.env`): DNS `.21`,
  rtpengine `.22`, MySQL `.23`, pyHSS `.24` (REST `:8080`, **no host publish** — `http://10.100.200.24:8080`
  from the host), I-CSCF `.25`, S-CSCF `.26`, P-CSCF `.27` (`:5060` udp/tcp `expose` only, reached at
  `10.100.200.27:5060`), SMSC `.28`; IMS domain `ims.mnc093.mcc208.3gppnetwork.org`. P-CSCF bind-mounts
  `./pcscf/pcscf_init.sh` read-only (`DEPLOY_MODE=5G`, `WITH_RX` and `WITH_N5` both disabled because free5GC
  has no SCP on `:7777` — NRF is on `:8000`; adds static routes `10.62.0.0/16` and `10.60.0.0/16` via UPF
  `10.100.200.3`).
- **Volumes / subscribers**: MongoDB `dbdata` (project-scoped `430-vowifi_dbdata`, DB `free5gc`) and IMS
  MySQL `imsdbdata` (fixed name `free5gc_vowifi_imsdb`) both survive plain `down`; `down -v` removes both
  (including the fixed-name `free5gc_vowifi_imsdb`). Provision 5G/UDM subscribers with `ue-test` T1
  (default `smData` covers `internet`/`internet2` — ensure DNN `ims` exists under `singleNssai`
  `sst:1, sd:010203` in `subscriptionData.provisionedData.smData`). pyHSS IMS subscribers (for SIP only)
  must be added via pyHSS REST PUT `/ims_subscriber/` on `http://10.100.200.24:8080` (T1 `--enable-ims`
  is a no-op on free5gc).

## srsEPC (`srsepc/`)

- **Image/run**: `docker_srslte:v23.11` (`srsepc`/`srsenb`/`srsue`; `openverso/srsran:22_04_1` is older).
  Runs `srsepc /etc/srsran/epc.conf`, privileged for the SGi tun `srs_spgw_sgi` (10.60.0.1 — the UE pool
  10.60.0.0/24 lives on that tun inside the container netns).
- **Core only**: `srsepc` 172.23.0.10 on `srs_epc_net` 172.23.0.0/24; terminal (eNB/UE) containers never
  start with it — chain bring-up + attach/data-path are `ue-test` T3. MME S1-MME `172.23.0.10:36412`
  (bridge IP, NOT host-published).
- **`epc.conf`**: PLMN 001/01, TAC 1, APN `internet`, MME + SGW-C GTP-U bind 172.23.0.10, DNS 8.8.8.8,
  SGi pool 10.60.0.0/24 (`sgi_if_addr = 10.60.0.1`).
- **SGi egress (automatic)**: `sgi-nat-init.sh` mounted read-only as the compose `entrypoint` (command
  stays `["srsepc", "/etc/srsran/epc.conf"]`); installs ONE MASQUERADE for the pool inside the srsepc
  netns, then `exec "$@"`. docker_srslte ships no iptables/nft → hook apt-installs once (~38 s, needs
  network; failure only disables egress, core still starts). No sidecar / host firewall / host route:
  docker's existing 172.23.0.0/24 MASQUERADE completes the path; the rule dies with the container.
  Deployment check `docker logs srsepc` → `[sgi-nat] MASQUERADE 10.60.0.0/24 -> eth0 installed in this
  netns`; whether UE traffic uses it is `ue-test` T3.
- **Subscribers**: `user_db.csv`, no WebUI/REST. Pre-seeded MILENAGE row usable by srsUE/coresimrunner:
  `ue2,mil,001010123456780,00112233445566778899aabbccddeeff,opc,63bfa50ee6523365ff14c1f45f88737d,8000,7,dynamic`.
  Add rows, mirror creds into `.env` (`UE1_*`), then `docker compose restart srsepc`.

## Teardown Semantics

All forms are `docker compose -f <yaml> …`:

- **`down`** — stops/removes containers + network; **volumes kept** (subscribers survive).
- **`down -v`** — also removes the fixed-name volumes (clean DB); REQUIRED when switching Open5GS
  scenarios or re-seeding OAI/free5GC DBs.
- **`down -v --remove-orphans`** — clears strays left by a previous partial `up`.
- Never `-v` blindly when subscriber state must survive (free5GC `4.3.0-vowifi` `imsdbdata` has fixed
  name `free5gc_vowifi_imsdb` — `down -v` removes it along with project `dbdata`); ask when unsure.

## Failure Triage

- **`network docker_open5gs_default … already exists / subnet overlap`** — another Open5GS stack or a
  leftover network; `down` the other yaml, or remove the stale network after confirming nothing uses it.
- **`port already allocated` (38412/36412/9999/5000/8080/3000)** — two families up at once; bring the
  other core down (one core at a time).
- **Open5GS NF restart-loop** — stale DB from a different scenario; `down -v` then `up -d`.
- **4G NFs (`mme`/`hss`/`sgwc`/`sgwu`/`pcrf`) `Exited (127)`** — image lacks the 4G NF configs
  (`v2.8.0` tag); use `vowifi-2.8.1` (`v2.8.1-embedded`).
- **4G attach OK but DL/ping 100% loss** — SGW-U advertises the host IP, GTP-U 2152 unpublished; the
  vowifi yaml publishes `2152:2152/udp` on sgwu; check `docker exec sgwu ss -lnup | grep 2152`.
- **OAI UDR/NRF crash early** — MySQL still loading the seed SQL (~3 min); wait for `mysql` healthy
  (UDR retries only briefly).
- **free5GC `tngf` restarting** — known hard-coded bind IP 192.168.1.103; ignore unless testing TNGF.
- **free5GC N3IWF UPF PFCP stuck `setting-up` / SMF `UE IP pool exhausted` / `rand.Intn(0)` panic** —
  host `gtp5g` module missing or UPF restarted after SMF allocated pools (`4.3.0-vowifi` and `4.2.3-n3iwf`
  use `forwarder: gtp5g`). Load `gtp5g` on the host, `docker restart upf`, then restart SMF
  (`docker compose restart free5gc-smf` on `4.3.0-vowifi`) so it re-learns the UPF pools.
- **free5GC `4.3.0-vowifi` P-CSCF N5 errors against port `7777`** — `pcscf_init.sh` override mount lost
  or image entrypoint bypassed; keep `./pcscf/pcscf_init.sh:/mnt/pcscf/pcscf_init.sh:ro` so `WITH_N5`
  stays disabled (free5GC NRF is `:8000`, no SCP).
- **webui up but API 401** — wrong credentials (Open5GS admin/1423, free5GC admin/free5gc); pass the
  matching `--username`/`--password` on the coresimrunner command line (full CLI).
