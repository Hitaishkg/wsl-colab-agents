#!/bin/bash
# Private network for the agent: own loopback, no interfaces, two bridges out (unix sockets).
set -e
ip netns list | grep -qw agentns || ip netns add agentns
ip -n agentns link set lo up
install -d -m 755 /run/agentns
for p in 3128 4000; do
  sock=/run/agentns/$p.sock
  pgrep -f "UNIX-LISTEN:$sock" >/dev/null || { rm -f "$sock"; setsid socat "UNIX-LISTEN:$sock,fork,mode=666" "TCP:127.0.0.1:$p" </dev/null >/dev/null 2>&1 & }
  pgrep -f "TCP-LISTEN:$p,bind=127.0.0.1" >/dev/null || setsid ip netns exec agentns socat "TCP-LISTEN:$p,bind=127.0.0.1,fork,reuseaddr" "UNIX-CONNECT:$sock" </dev/null >/dev/null 2>&1 &
done
sleep 0.5
