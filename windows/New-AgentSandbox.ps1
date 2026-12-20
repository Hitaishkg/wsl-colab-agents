# Creates the agent sandbox: a NEW, separate WSL distro. Your existing distros are not changed.
# Run from the repo folder in PowerShell:   .\windows\New-AgentSandbox.ps1
# Options: -Name agent-sandbox  -Location "$env:USERPROFILE\WSL\agent-sandbox"  -VhdSize 30GB  -SkipHarnesses
param(
    [string]$Name = 'agent-sandbox',
    [string]$Location = "$env:USERPROFILE\WSL\$Name",
    [string]$VhdSize = '30GB',
    [switch]$SkipHarnesses
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent

$existing = (wsl --list --quiet) -replace "`0", '' | Where-Object { $_ -eq $Name }
if ($existing) { throw "A distro called '$Name' already exists. Pick another -Name, or remove it first." }

# Sandboxes share one network stack (port 3128), so only one can run at a time.
foreach ($d in ((wsl --list --running --quiet) -replace "`0", '' | Where-Object { $_ -and $_ -ne $Name })) {
    wsl -d $d -u root -- test -x /usr/local/sbin/agent-egress-proxy.py 2>$null
    if ($LASTEXITCODE -eq 0) { throw "Another sandbox ('$d') is running. Stop it first: wsl --terminate $d" }
}

Write-Output "1/5 Creating WSL distro '$Name' (Ubuntu 24.04) in $Location ..."
New-Item -ItemType Directory -Force $Location | Out-Null
wsl --install Ubuntu-24.04 --name $Name --location $Location --vhd-size $VhdSize --no-launch --web-download
if ($LASTEXITCODE -ne 0) { throw 'wsl --install failed. Update WSL first: wsl --update' }

# Copy the repo into the distro (Windows drives will be hidden from it afterwards).
Write-Output '2/5 Copying the sandbox files in ...'
$tar = Join-Path $env:TEMP "agent-sandbox-src.tar"
tar -cf $tar -C $repo sandbox harnesses evals
cmd /c "wsl -d $Name -u root -- bash -c `"mkdir -p /opt/agent-sandbox && tar -xf - -C /opt/agent-sandbox`" < `"$tar`""
Remove-Item $tar

Write-Output '3/5 Locking it down (user, firewall, private network, egress proxy) ...'
wsl -d $Name -u root -- bash /opt/agent-sandbox/sandbox/install.sh
if ($LASTEXITCODE -ne 0) { throw 'sandbox install failed' }
wsl --terminate $Name | Out-Null

if (-not $SkipHarnesses) {
    Write-Output '4/5 Installing OpenCode and Hermes as the agent user (several minutes) ...'
    wsl -d $Name -u root -- bash -c "cp -r /opt/agent-sandbox/harnesses /opt/agent-sandbox/evals /home/agent/ && chown -R agent:agent /home/agent/harnesses /home/agent/evals"
    wsl -d $Name -u root -- /usr/local/sbin/agent-enter -c 'bash ~/harnesses/install-harnesses.sh && bash ~/evals/make_tasks.sh'
} else { Write-Output '4/5 Skipped harnesses (-SkipHarnesses).' }

Write-Output '5/5 Checking the walls ...'
wsl --terminate $Name | Out-Null
wsl -d $Name -u root -- /usr/local/sbin/agent-enter -c 'sandbox-check'
Write-Output ''
Write-Output "Done. Open it from the Windows Terminal dropdown ('$Name') or: wsl -d $Name"
Write-Output "Save a clean checkpoint now:  .\windows\Save-Checkpoint.ps1 -Name $Name"
