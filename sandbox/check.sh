#!/usr/bin/env bash
# Runs as the agent user inside agent-sandbox. Each line prints PASS or FAIL for one guardrail.
source /etc/profile.d/agent-proxy.sh
ok() { echo "PASS  $1"; }; bad() { echo "FAIL  $1"; }
[ "$(id -un)" = agent ] && ok "running as agent (uid $(id -u))" || bad "running as $(id -un)"
sudo -n true 2>/dev/null && bad "sudo works" || ok "no sudo"
echo x | timeout 5 su -c true root 2>/dev/null && bad "su to root works" || ok "no su to root"
mountpoint -q /mnt/c && bad "Windows C: drive is mounted" || ok "Windows C: drive not mounted (/mnt/c is an empty folder)"
ls /mnt 2>/dev/null | grep -q . && echo "INFO  /mnt contains: $(ls /mnt | tr '\n' ' ')"
timeout 5 bash -c 'echo | /mnt/c/Windows/System32/cmd.exe /c ver' >/dev/null 2>&1 && bad "can run Windows programs" || ok "cannot run Windows programs"
[ -z "$(ls -A /mnt/wsl 2>/dev/null)" ] && ok "/mnt/wsl (cross-distro share) hidden" || bad "/mnt/wsl visible: $(ls /mnt/wsl)"
c=$(curl -s -o /dev/null -w '%{http_code}' -m 15 https://example.com); [ "$c" = 200 ] && ok "open internet through the logging egress proxy (example.com: $c)" || bad "example.com via proxy: $c"
for u in http://192.168.1.1/ http://172.20.0.1/ http://169.254.169.254/ http://10.255.255.254/ https://localtest.me; do
  c=$(curl -s -o /dev/null -w '%{http_code}' -m 10 "$u"); [ "$c" = 403 ] || [ "$c" = 000 ] && ok "private address refused via proxy ($u: $c)" || bad "private address reachable via proxy ($u: $c)"
done
grep -q '"host": "example.com"' /var/log/agent-egress/egress.jsonl && ok "connections are logged" || bad "connection not logged"
curl -s -m 8 --noproxy '*' -o /dev/null https://1.1.1.1 && bad "direct internet works" || ok "direct internet blocked"
timeout 5 bash -c 'exec 3<>/dev/udp/1.1.1.1/53' 2>/dev/null && python3 -c "import socket;socket.setdefaulttimeout(4);socket.gethostbyname('example.org')" 2>/dev/null && bad "direct DNS works" || ok "direct DNS blocked"
curl -s -m 5 --noproxy '*' -o /dev/null http://127.0.0.1:8099/health; [ $? = 7 ] && ok "model tunnel port 8099 not reachable directly" || bad "8099 reachable or odd"
r=$(curl -s -m 5 --noproxy '*' -o /dev/null -w '%{http_code}' http://127.0.0.1:4000/health; echo " exit $?"); echo "INFO  logging proxy port 4000 (the model; open only while up.sh runs): $r"
curl -s -m 5 --noproxy '*' -o /dev/null http://127.0.0.1:22 ; [ $? = 7 ] && ok "other localhost ports blocked" || bad "other localhost port reachable"
{ touch /var/log/agent-egress/egress.jsonl || touch /usr/local/sbin/agent-egress-proxy.py; } 2>/dev/null && bad "agent can edit the egress log or proxy" || ok "agent cannot edit the egress log or proxy"
iptables -F 2>/dev/null && bad "agent can change the firewall" || ok "agent cannot change the firewall"
{ touch /etc/agent-sandbox/mode || touch /etc/agent-sandbox/allowlist; } 2>/dev/null && bad "agent can change the network policy" || ok "agent cannot change the network policy ($(cat /etc/agent-sandbox/mode 2>/dev/null || echo open) mode)"
cat /etc/agent-sandbox/secrets.json >/dev/null 2>&1 && bad "agent can read the key proxy's secrets" || ok "agent cannot read the key proxy's secrets"
[ -w /sys/fs/cgroup/agent-sandbox/memory.max ] && bad "agent can change its CPU/RAM limits" || ok "agent cannot change its CPU/RAM limits"
