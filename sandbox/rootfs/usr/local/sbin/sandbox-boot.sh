#!/bin/sh
# Runs as root at every start of the distro (wsl.conf [boot]).
# WSL distros share one network stack, so every rule here matches only the agent's UID (23456).
# The agent normally lives in its own network namespace (agent-enter); these rules are a second layer
# for anything it runs outside it.
for T in iptables ip6tables; do
  $T -N AGENT_OUT 2>/dev/null || $T -F AGENT_OUT
  $T -C OUTPUT -m owner --uid-owner 23456 -j AGENT_OUT 2>/dev/null || $T -I OUTPUT 1 -m owner --uid-owner 23456 -j AGENT_OUT
done
iptables -A AGENT_OUT -o lo -p tcp -d 127.0.0.1 --dport 3128 -j ACCEPT   # egress proxy
iptables -A AGENT_OUT -o lo -p tcp -d 127.0.0.1 --dport 4000 -j ACCEPT   # logging proxy to the model
iptables -A AGENT_OUT -o lo -p tcp -d 127.0.0.1 --dport 4100 -j ACCEPT   # key proxy
iptables -A AGENT_OUT -j REJECT
ip6tables -A AGENT_OUT -j REJECT
# /etc/resolv.conf is a static file (generateResolvConf = false)
mount --make-rprivate /mnt/wsl && mount -t tmpfs -o size=1m,mode=755 none /mnt/wsl   # private to this distro first, so the cover never reaches other distros
mountpoint -q /mnt/wslg && umount -l /mnt/wslg 2>/dev/null
/usr/local/sbin/agent-egress-up.sh
/usr/local/sbin/agent-netns-up.sh
/usr/local/sbin/agent-netns-up.sh; /usr/local/sbin/sandbox-ctl mount-shares >/dev/null 2>&1 || true   # shared Windows folders, optional sshd
