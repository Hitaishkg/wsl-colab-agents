# Copies a git repo from Windows into the sandbox, at /home/agent/projects/<Name>, for the agent to work on.
# Only committed history goes in (a git bundle): no hooks, no untracked files, nothing else from your disk.
#   .\windows\Push-Project.ps1 -Path C:\code\my-app [-Name my-app] [-Ref HEAD]
# Afterwards, get the agent's work back for review with Pull-Project.ps1.
param(
    [Parameter(Mandatory)][string]$Path,
    [string]$Name = (Split-Path $Path -Leaf),
    [string]$Ref = 'HEAD',
    [string]$Sandbox = 'agent-sandbox'
)
$ErrorActionPreference = 'Stop'
if ($Name -notmatch '^[A-Za-z0-9._-]+$') { throw 'Name: letters, digits, . _ - only' }
git -C $Path rev-parse --git-dir *> $null; if ($LASTEXITCODE -ne 0) { throw "$Path is not a git repo" }
$branch = (git -C $Path rev-parse --abbrev-ref $Ref).Trim(); if ($branch -eq 'HEAD') { $branch = '' }
$b = Join-Path $env:TEMP "push-$Name.bundle"
$what = if ($branch) { $branch } else { $Ref }
git -C $Path bundle create $b $what 2>$null; if ($LASTEXITCODE -ne 0) { throw 'git bundle failed' }
cmd /c "wsl -d $Sandbox -u root -e /usr/local/sbin/sandbox-ctl project-in $Name $branch < `"$b`""
$code = $LASTEXITCODE
Remove-Item $b
if ($code -ne 0) { throw "push failed ($code)" }
