#!/bin/bash
# Run the main steps of both blog posts, unattended, and report PASS/FAIL.
# Run on the server after setup.sh. Usage: ./test.sh [core|ran]   (default: both)
E=/local/repository/etc; C=/opt/openairinterface5g/cmake_targets; O=~/oai-test; mkdir -p $O
fails=0
check() { local n=$1; shift; if "$@" >/dev/null 2>&1; then echo "PASS $n"; else echo "FAIL $n"; fails=$((fails+1)); fi; }
# wait_for SECONDS COMMAND: poll once a second until the command succeeds
wait_for() { local t=$1; shift; for _ in $(seq "$t"); do "$@" >/dev/null 2>&1 && return 0; sleep 1; done; return 1; }
in_log() { grep -qE "$2" "$1"; }
amf_has() { sudo docker logs oai-amf 2>&1 | grep -qE "$1"; }
ts() { tshark -r "$1" -Nn -H $E/hosts "${@:2}" 2>/dev/null; }
seen() { ts "$1" "${@:3}" | grep -qE "$2"; }
stop_ran() { sudo pkill -x nr-uesoftmodem; sudo pkill -x nr-softmodem; sleep 3; sudo pkill -9 -x nr-uesoftmodem; sudo pkill -9 -x nr-softmodem; true; }
softmodem() { (cd $C && exec sudo RFSIMULATOR=server ./ran_build/build/nr-softmodem --rfsim -O $E/$1.conf >$O/$1.log 2>&1 </dev/null) & }
ue() { (cd $C && exec sudo RFSIMULATOR=127.0.0.1 ./ran_build/build/nr-uesoftmodem -O $E/ue.conf -r 106 -C 3619200000 --numerology 1 --band 78 --rfsim --rfsimulator.options chanmod >$O/ue.log 2>&1 </dev/null) & }
cap() { sudo tcpdump -U -i "$1" -f "$2" -w "$3" 2>/dev/null & sleep 1; }
end_cap() { sleep 2; sudo pkill -INT -x tcpdump; sleep 1; }
ping_ue() { UEIP=$(ip -o -4 addr list oaitun_ue1 | awk '{print $4}' | cut -d/ -f1); [ -n "$UEIP" ] && sudo docker exec oai-ext-dn ping -c 1 -W 3 "$UEIP"; }
cn() { (cd /opt/oai-cn5g-fed/docker-compose && sudo python3 ./core-network.py --type "$1" --scenario 1) >$O/$1.log 2>&1; }
ALL="not arp and not port 53 and not host archive.ubuntu.com and not host security.ubuntu.com"

test_core() {
  cn start-basic; check "core: network configured and healthy" in_log $O/start-basic.log "is configured and healthy"
  cap demo-oai "$ALL" $O/core.pcap; sleep 12; end_cap
  check "core: NF heartbeats to NRF" seen $O/core.pcap "AUSF.*NRF.*PATCH" -Y http2
  check "core: PFCP heartbeats" seen $O/core.pcap "SMF.*UPF.*PFCP" -Y pfcp
  cap demo-oai "$ALL" $O/ue.pcap
  softmodem gnb; check "core: gNB running" wait_for 40 in_log $O/gnb.log "Frame.Slot"
  check "core: AMF shows gNB" wait_for 30 amf_has "Connected.*gNB-Eurecom-5GNRBox"
  ue; check "core: AMF shows UE registered" wait_for 60 amf_has "5GMM-REGISTERED *\|.*208950000000031"
  check "core: UE has tunnel address" wait_for 30 ip -4 addr show oaitun_ue1 up
  check "core: ping UE from ext-dn" wait_for 10 ping_ue
  end_cap
  check "core: NGAP in capture" seen $O/ue.pcap "gNB.*AMF.*InitialUEMessage" -Y ngap
  check "core: GTP-encapsulated ping" seen $O/ue.pcap "GTP.*Echo" -Y icmp
  stop_ran; cn stop-basic
}
test_ran() {
  cn start-basic; check "ran: network configured and healthy" in_log $O/start-basic.log "is configured and healthy"
  cap lo "sctp or port 2153" $O/f1.pcap; cap demo-oai "not arp and (src 192.168.70.129 or dst 192.168.70.129)" $O/n2n3.pcap
  softmodem cu; check "ran: AMF shows CU" wait_for 40 amf_has "Connected.*gNB"
  softmodem du; check "ran: DU running" wait_for 40 in_log $O/du.log "Frame.Slot"
  ue; check "ran: AMF shows UE registered" wait_for 60 amf_has "5GMM-REGISTERED *\|.*208950000000031"
  check "ran: ping UE from ext-dn" wait_for 30 ping_ue
  end_cap; mergecap $O/n2n3.pcap $O/f1.pcap -w $O/all.pcap
  check "ran: F1 setup in capture" seen $O/all.pcap "DU-F1C.*CU-F1.*F1SetupRequest"
  check "ran: RRC setup over F1" seen $O/all.pcap "RRC Setup Request"
  check "ran: user traffic over F1-U" seen $O/all.pcap "DU-F1U.*2153"
  stop_ran; cn stop-basic
}
echo "$(hostname): $(lscpu | sed -n 's/^Model name: *//p')"
stop_ran 2>/dev/null
case ${1:-both} in core) test_core;; ran) test_ran;; *) test_core; test_ran;; esac
echo "$fails failed"; [ $fails = 0 ]
