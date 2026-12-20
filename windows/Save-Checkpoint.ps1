# Saves a clean checkpoint (a full copy) of the sandbox, to reset to later with Reset-Sandbox.ps1.
# Run:  .\windows\Save-Checkpoint.ps1 [-Name agent-sandbox] [-Path "$env:USERPROFILE\WSL\agent-sandbox-clean.tar"]
param([string]$Name = 'agent-sandbox', [string]$Path = "$env:USERPROFILE\WSL\$Name-clean.tar")
$ErrorActionPreference = 'Stop'
wsl --terminate $Name | Out-Null
wsl --export $Name $Path
if ($LASTEXITCODE -ne 0) { throw 'export failed' }
(Get-FileHash $Path -Algorithm SHA256).Hash | Out-File -Encoding ascii "$Path.sha256"
Write-Output ("Checkpoint saved: {0} ({1:N1} GB)" -f $Path, ((Get-Item $Path).Length / 1GB))
