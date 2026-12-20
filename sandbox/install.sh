#!/usr/bin/env bash
# Turns a fresh Ubuntu 24.04 WSL distro into the agent sandbox. Run once, as root, INSIDE that distro:
#   wsl -d agent-sandbox -u root -- bash /path/to/sandbox/install.sh
# It changes nothing outside this distro. Restart the distro afterwards (wsl --terminate agent-sandbox).
set -euo pipefail
cd "$(dirname "$0")"
AGENT_UID=23456
export DEBIAN_FRONTEND=noninteractive

[ "$(id -u)" = 0 ] || { echo "run as root"; exit 1; }
grep -q -i microsoft /proc/version || { echo "this must run inside a WSL distro"; exit 1; }

apt-get update -qq
apt-get install -y -qq iptables socat curl ca-certificates git python3 python3-venv unzip xz-utils \
  ripgrep ffmpeg build-essential >/dev/null

# 1. Agent user: fixed UID (firewall rules match it), no password, no sudo. Root's password is locked too,
#    so "su" cannot be used to become root.
id agent >/dev/null 2>&1 || useradd -m -u "$AGENT_UID" -s /bin/bash agent
passwd -l agent >/dev/null
passwd -l root >/dev/null
gpasswd -d agent sudo 2>/dev/null || true
chmod 750 /root

# 2. Egress proxy user (the only process allowed out to the internet) and its log.
id egress >/dev/null 2>&1 || useradd -r -M -d /nonexistent -s /usr/sbin/nologin egress
install -d -o egress -g egress -m 755 /var/log/agent-egress
install -d -m 755 /var/log/agent-tests /etc/agent-sandbox /shared
[ -f /etc/agent-sandbox/mode ] || echo open > /etc/agent-sandbox/mode
[ -s /etc/agent-sandbox/allowlist ] || install -m 644 allowlist.default /etc/agent-sandbox/allowlist
[ -f /etc/agent-sandbox/secrets.json ] || { echo "{}" > /etc/agent-sandbox/secrets.json; chown root:egress /etc/agent-sandbox/secrets.json; chmod 640 /etc/agent-sandbox/secrets.json; }

# 3. Files: boot script, private network, way in, egress proxy, helpers, WSL settings.
cp -r rootfs/usr/local/sbin/. /usr/local/sbin/
chmod 700 /usr/local/sbin/sandbox-boot.sh /usr/local/sbin/agent-netns-up.sh /usr/local/sbin/agent-enter /usr/local/sbin/agent-egress-up.sh /usr/local/sbin/sandbox-ctl
chmod 755 /usr/local/sbin/agent-key-proxy.py /usr/local/sbin/agent-ssh-shell /usr/local/sbin/agent-egress-proxy.py /usr/local/sbin/egress-summary /usr/local/sbin/run-tail
install -m 755 check.sh /usr/local/bin/sandbox-check
install -m 700 test-features.sh /usr/local/sbin/sandbox-test-features
install -m 644 rootfs/etc/profile.d/agent-proxy.sh /etc/profile.d/agent-proxy.sh

# 4. DNS: keep today's resolver as a static file (WSL is told not to rewrite it). The egress proxy's
#    firewall allows DNS only to this address.
ns=$(grep -m1 '^nameserver' /etc/resolv.conf | awk '{print $2}')
[ -n "$ns" ] || { echo "no nameserver found in /etc/resolv.conf"; exit 1; }
rm -f /etc/resolv.conf; printf '# Static: generateResolvConf = false in /etc/wsl.conf\nnameserver %s\n' "$ns" > /etc/resolv.conf
echo "$ns" > /etc/agent-dns
install -m 644 rootfs/etc/wsl.conf /etc/wsl.conf

# 5. Opening the distro interactively lands in the agent's shell (root's interactive shell hands over).
grep -q agent-enter /root/.bashrc || cat >> /root/.bashrc <<'B'
# Opening the sandbox (Windows Terminal tab or "wsl -d agent-sandbox") lands in the agent's shell, in its private network.
# For a real root shell:  wsl -d agent-sandbox -u root -- bash --norc
if [[ $- == *i* ]] && [ -z "$AGENT_NO_ENTER" ]; then exec /usr/local/sbin/agent-enter; fi
B

echo "sandbox installed. Now: wsl --terminate <this distro>, then open it again and run: sandbox-check"
