# Brings the agent's work on a pushed project back to Windows FOR REVIEW. Nothing is merged for you.
#   .\windows\Pull-Project.ps1 -Name my-app [-Path C:\code\my-app]
# Writes agent-<Name>-<time>.patch (everything since Push-Project, uncommitted work included) in -Path or the
# current folder. With -Path it also fetches the work into a branch "agent/<Name>" of your repo.
# Only commits travel (a git bundle): the agent's hooks and git config never run on Windows.
param(
    [Parameter(Mandatory)][string]$Name,
    [string]$Path,
    [string]$Out = $(if ($Path) { $Path } else { (Get-Location).Path }),
    [string]$Sandbox = 'agent-sandbox'
)
$ErrorActionPreference = 'Stop'
if ($Name -notmatch '^[A-Za-z0-9._-]+$') { throw 'Name: letters, digits, . _ - only' }
$patch = Join-Path $Out ("agent-$Name-{0}.patch" -f (Get-Date -Format 'yyyyMMdd-HHmm'))
cmd /c "wsl -d $Sandbox -u root -e /usr/local/sbin/sandbox-ctl project-out $Name patch > `"$patch`""
if ($LASTEXITCODE -ne 0) { Remove-Item $patch -ErrorAction SilentlyContinue; throw "no project '$Name' in the sandbox" }
Write-Output "patch: $patch  ($((Get-Item $patch).Length) bytes)"
if ($Path) {
    $b = Join-Path $env:TEMP "pull-$Name.bundle"
    cmd /c "wsl -d $Sandbox -u root -e /usr/local/sbin/sandbox-ctl project-out $Name bundle > `"$b`" 2>nul"
    git -C $Path fetch -q $b "+review-out:refs/heads/agent/$Name"
    $code = $LASTEXITCODE; Remove-Item $b
    if ($code -ne 0) { throw 'fetch into your repo failed' }
    Write-Output "branch agent/$Name updated. Review:  git -C `"$Path`" diff HEAD...agent/$Name"
}
