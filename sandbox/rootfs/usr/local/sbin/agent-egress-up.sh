#!/bin/bash
# Egress proxy (and key proxy) for the agent: public sites only, never private addresses. Firewall backs it up by their UID.
U=$(id -u egress)
DNS=$(cat /etc/agent-dns 2>/dev/null || echo 10.255.255.254)   # set by install.sh
for T in iptables ip6tables; do
  $T -N EGRESS_OUT 2>/dev/null || $T -F EGRESS_OUT
  $T -C OUTPUT -m owner --uid-owner $U -j EGRESS_OUT 2>/dev/null || $T -I OUTPUT 1 -m owner --uid-owner $U -j EGRESS_OUT
done
iptables -A EGRESS_OUT -o lo -p tcp -s 127.0.0.1 --sport 3128 -j ACCEPT   # its own replies to the agent
iptables -A EGRESS_OUT -o lo -p tcp -s 127.0.0.1 --sport 4100 -j ACCEPT   # key proxy's replies to the agent
iptables -A EGRESS_OUT -d "$DNS" -p udp --dport 53 -j ACCEPT   # WSL DNS only
iptables -A EGRESS_OUT -d "$DNS" -p tcp --dport 53 -j ACCEPT
for net in 0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12 192.168.0.0/16 224.0.0.0/3; do
  iptables -A EGRESS_OUT -d $net -j REJECT
done
for net in ::1/128 fc00::/7 fe80::/10 ff00::/8 ::ffff:0:0/96; do ip6tables -A EGRESS_OUT -d $net -j REJECT; done
pgrep -f "agent-egress-proxy[.]py" >/dev/null || setsid setpriv --reuid=egress --regid=egress --init-groups --no-new-privs \
  python3 /usr/local/sbin/agent-egress-proxy.py </dev/null >>/var/log/agent-egress/proxy.err 2>&1 &
pgrep -f "agent-key-proxy[.]py" >/dev/null || setsid setpriv --reuid=egress --regid=egress --init-groups --no-new-privs \
  python3 /usr/local/sbin/agent-key-proxy.py </dev/null >>/var/log/agent-egress/key-proxy.err 2>&1 &
sleep 0.5
