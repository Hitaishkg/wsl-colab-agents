#!/bin/bash
# Private network for the agent: own loopback, no interfaces. Ways out are unix-socket bridges:
#   3128 egress proxy, 4000 model (logging proxy), 4100 key proxy, plus any "port in" the owner opened.
# "port out" bridges expose a port of the agent's own loopback on the host's 127.0.0.1 (and so on Windows).
set -e
C=/etc/agent-sandbox
ip netns list | grep -qw agentns || ip netns add agentns
ip -n agentns link set lo up
install -d -m 755 /run/agentns
IN="3128 4000 4100 $(cat $C/ports-in 2>/dev/null | tr '\n' ' ')"
for p in $IN; do
  sock=/run/agentns/$p.sock
  pgrep -f "UNIX-LISTEN:$sock," >/dev/null || { rm -f "$sock"; setsid socat "UNIX-LISTEN:$sock,fork,mode=666" "TCP:127.0.0.1:$p" </dev/null >/dev/null 2>&1 & }
  pgrep -f "TCP-LISTEN:$p,bind=127.0.0.1,fork,reuseaddr UNIX-CONNECT:$sock" >/dev/null || setsid ip netns exec agentns socat "TCP-LISTEN:$p,bind=127.0.0.1,fork,reuseaddr" "UNIX-CONNECT:$sock" </dev/null >/dev/null 2>&1 &
done
for p in $(cat $C/ports-out 2>/dev/null); do
  sock=/run/agentns/out-$p.sock
  pgrep -f "UNIX-LISTEN:$sock," >/dev/null || { rm -f "$sock"; setsid ip netns exec agentns socat "UNIX-LISTEN:$sock,fork,mode=600" "TCP:127.0.0.1:$p" </dev/null >/dev/null 2>&1 & }
  pgrep -f "TCP-LISTEN:$p,bind=127.0.0.1,fork,reuseaddr UNIX-CONNECT:$sock" >/dev/null || setsid socat "TCP-LISTEN:$p,bind=127.0.0.1,fork,reuseaddr" "UNIX-CONNECT:$sock" </dev/null >/dev/null 2>&1 &
done
sleep 0.5
