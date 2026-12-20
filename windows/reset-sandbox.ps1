# Resets the sandbox to a checkpoint saved with Save-Checkpoint.ps1. EVERYTHING the agent did inside it is deleted.
# Other distros are not touched.  Run:  .\windows\reset-sandbox.ps1 [-Name agent-sandbox] [-Path <checkpoint.tar>]
param([string]$Name = 'agent-sandbox', [string]$Path = "$env:USERPROFILE\WSL\$Name-clean.tar", [string]$Location = "$env:USERPROFILE\WSL\$Name")
$ErrorActionPreference = 'Stop'
if (-not (Test-Path $Path)) { throw "Checkpoint not found: $Path" }
Write-Output 'Checking the checkpoint file is intact...'
if ((Get-FileHash $Path -Algorithm SHA256).Hash -ne (Get-Content "$Path.sha256" -Raw).Trim()) { throw 'Checkpoint file is damaged, not resetting.' }
$ok = Read-Host "This deletes the current '$Name' and everything in it. Type RESET to continue"
if ($ok -ne 'RESET') { Write-Output 'Cancelled.'; exit }
wsl --terminate $Name
wsl --unregister $Name
wsl --import $Name $Location $Path --version 2
Write-Output "Reset done. Open it with: wsl -d $Name"
