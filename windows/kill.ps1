# Kill switch: stops the agent sandbox at once (every process in it), and the model runtime if you use the Colab module.
# Run:  .\windows\kill.ps1 [-Name agent-sandbox] [-OpsDistro Ubuntu]
# It stops ONLY the sandbox distro. Never use "wsl --shutdown": it would also stop your other distros.
param([string]$Name = 'agent-sandbox', [string]$OpsDistro = 'Ubuntu')
wsl --terminate $Name
Write-Output 'Agent sandbox: stopped.'
$ops = (wsl --list --quiet) -replace "`0", '' | Where-Object { $_ -eq $OpsDistro }
if ($ops) {
    wsl -d $OpsDistro -- bash -lc 'if [ -x ~/agent-ops/stop.sh ]; then pkill -u "$USER" -f "[l]ogproxy.py"; ~/agent-ops/stop.sh; else echo "No Colab module installed in this distro."; fi'
}
Write-Output 'Done. If anything above says WARNING, check Colab > Runtime > Manage sessions.'
