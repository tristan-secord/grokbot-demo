#!/bin/bash
set -euxo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get update -q && apt-get install -y -q docker.io jq git curl iptables-persistent >/dev/null
curl -fsSL "https://github.com/anthropics/anthropic-cli/releases/download/v2.16.0/ant_2.16.0_linux_amd64.tar.gz" | tar -xz -C /usr/local/bin ant
ant --version || true
mkdir -p /opt/cma /etc/cma /srv/cma/sessions /srv/cma/golden
install -m 755 /tmp/cma/spawn.sh /tmp/cma/poller.sh /opt/cma/
install -m 644 /tmp/cma/cma-poller.service /etc/systemd/system/
echo env_01FSPAG47GM3x8YcRRykCvXW > /etc/cma/environment_id
docker build -q -t cma-sandbox:poc /tmp/cma
# golden clone (public repo) + node_modules, so sandboxes need no npm egress
rm -rf /srv/cma/golden/grokbot-demo
git clone -q --branch harness-test https://github.com/tristan-secord/grokbot-demo.git /srv/cma/golden/grokbot-demo
docker run --rm -v /srv/cma/golden/grokbot-demo:/w -w /w --entrypoint npm cma-sandbox:poc ci --no-audit --no-fund >/dev/null 2>&1 || (chown -R 1000:1000 /srv/cma/golden && docker run --rm -v /srv/cma/golden/grokbot-demo:/w -w /w --entrypoint npm cma-sandbox:poc ci --no-audit --no-fund | tail -2)
chown -R 1000:1000 /srv/cma/golden
# sandboxes must not reach the metadata server (worker SA creds) or the VPC
iptables -I DOCKER-USER -d 169.254.169.254/32 -j REJECT
iptables -I DOCKER-USER -d 10.0.0.0/8 -j REJECT
netfilter-persistent save >/dev/null 2>&1 || true
systemctl daemon-reload
echo INSTALL_OK
