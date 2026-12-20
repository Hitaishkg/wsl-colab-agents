# Follows the agent's live output during a test run. Waits for a run to start, and switches by itself when a new task begins.
# Run:  .\windows\watch-run.ps1      (Ctrl+C to close)
param([string]$Name = 'agent-sandbox')
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$dir = ''; $n = 0
Write-Host 'Waiting for a test run to start...' -ForegroundColor Cyan
while ($true) {
    $running = (wsl --list --running --quiet) -replace "`0", '' | Where-Object { $_.Trim() -eq $Name }
    if ($running) {
        $out = @(wsl -d $Name -u root -- /usr/local/sbin/run-tail $n 2>$null)
        if ($out.Count -gt 0 -and $out[0] -like 'DIR *') {
            $d = $out[0].Substring(4)
            if ($d -ne 'none') {
                if ($d -ne $dir) {
                    $dir = $d; $n = 0
                    Write-Host ''; Write-Host ('===== NEW TASK: {0}  ({1}) =====' -f (Split-Path $d.TrimEnd('/') -Leaf), (Get-Date -Format 'HH:mm:ss')) -ForegroundColor Cyan
                    $out = @(wsl -d $Name -u root -- /usr/local/sbin/run-tail 0 2>$null)
                }
                $new = $out | Select-Object -Skip 1
                foreach ($l in $new) { Write-Host $l }
                $n += @($new).Count
            }
        }
    }
    Start-Sleep -Seconds 3
}
