#!/bin/bash
# Prepare a fresh Ubuntu 24.04 server (POWDER or Chameleon) for the "Exploring
# the 5G core network" and "Exploring the 5G RAN" experiments. After it
# finishes, save a disk image of the server.
#
#   sudo git clone https://github.com/teaching-on-testbeds/core-network-5g /local/repository
#   bash /local/repository/setup/setup.sh
#
# On Chameleon, build the image on compute_skylake: OAI compiles for the CPU it
# is built on, and compute_cascadelake_r can run a Skylake build but the reverse
# is not guaranteed.
set -euo pipefail

CN_TAG=v2.2.1    # oai-cn5g-fed release and core network container images
RAN_TAG=v2.4.0   # openairinterface5g release
OAI=https://gitlab.eurecom.fr/oai
APT="sudo DEBIAN_FRONTEND=noninteractive apt-get -y -o DPkg::Lock::Timeout=600"
step() { echo "[$(date +%T)] $*"; }

test -f /local/repository/etc/gnb.conf || { echo "Clone the profile repository to /local/repository first"; exit 1; }

step "Prevent background upgrades and interactive restart prompts"
sudo systemctl disable --now apt-daily.timer apt-daily-upgrade.timer unattended-upgrades 2>/dev/null || true
sudo mkdir -p /etc/needrestart/conf.d
echo "\$nrconf{restart} = 'a';" | sudo tee /etc/needrestart/conf.d/90-noninteractive.conf >/dev/null
echo "wireshark-common wireshark-common/install-setuid boolean false" | sudo debconf-set-selections

step "Install packages"
$APT update -q
$APT install -q git curl python3-yaml tcpdump tshark wireshark-common iperf3 docker.io docker-compose-v2
sudo systemctl enable --now docker
# core-network.py calls "docker-compose"
printf '#!/bin/sh\nexec docker compose "$@"\n' | sudo tee /usr/local/bin/docker-compose >/dev/null
sudo chmod 755 /usr/local/bin/docker-compose
# tshark 4.2 in Ubuntu 24.04 ignores "-H file", but it does read this one
sudo ln -sf /local/repository/etc/hosts /usr/share/wireshark/hosts
sudo modprobe sctp
echo sctp | sudo tee /etc/modules-load.d/sctp.conf >/dev/null

step "Get source code"
sudo git config --system --replace-all safe.directory '*'
[ -d /opt/oai-cn5g-fed ] || sudo git -c advice.detachedHead=false clone -q --depth 1 -b $CN_TAG $OAI/cn5g/oai-cn5g-fed.git /opt/oai-cn5g-fed
[ -d /opt/openairinterface5g ] || sudo git -c advice.detachedHead=false clone -q --depth 1 -b $RAN_TAG $OAI/openairinterface5g.git /opt/openairinterface5g
sudo chown -R "$USER:" /opt/openairinterface5g /opt/oai-cn5g-fed

step "Configure the core network and get container images"
cd /opt/oai-cn5g-fed/docker-compose
f=docker-compose-basic-nrf.yaml
# use release images instead of "develop", and the fixed IP addresses that upstream leaves commented out
sed -i -E "s/(oaisoftwarealliance\/oai-[a-z]+):develop/\1:$CN_TAG/; s/^#( +ipv4_address:)/ \1/" $f
[ "$(grep -cE '^ +ipv4_address: 192.168.70.13[0-8]$' $f)" = 9 ]
if grep -q oaisoftwarealliance $f; then   # skipped if this script already ran
  sudo docker-compose -f $f pull -q
  # give the images short names, so that "docker images oai*" lists them
  for i in $(sudo docker-compose -f $f config --images | grep '^oaisoftwarealliance/' | sort -u); do
    sudo docker tag "$i" "${i#oaisoftwarealliance/}"
    sudo docker rmi "$i" >/dev/null
  done
  sed -i 's/image: oaisoftwarealliance\//image: /' $f
  # cc-snapshot leaves out all "tmp" contents, even inside container images, so
  # keep the oai-ext-dn startup script elsewhere and mount it into the container
  c=$(sudo docker create trf-gen-cn5g:latest)
  sudo docker cp "$c:/tmp/trfgen_entrypoint.sh" healthscripts/
  sudo docker rm "$c" >/dev/null
  sed -i '/container_name: oai-ext-dn/a\        volumes:\n            - ./healthscripts/trfgen_entrypoint.sh:/tmp/trfgen_entrypoint.sh' $f
fi

step "Build the RAN (same commands as in the instructions)"
cd /opt/openairinterface5g
set +u; source oaienv; set -u
cd cmake_targets
./build_oai -c -C -I --ninja
./build_oai -c -C --gNB --nrUE -w SIMU --build-lib telnetsrv --ninja
(cd ran_build/build && ls -l nr-softmodem nr-uesoftmodem libtelnetsrv.so)
step "SETUP COMPLETE"
