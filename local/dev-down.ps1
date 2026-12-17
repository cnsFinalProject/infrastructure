# dev-up.ps1이 띄운 프로세스만 끈다. IntelliJ로 띄운 서비스와 Compose(DB · Valkey · Kafka)는 그대로 둔다
# Compose까지 멈추려면 이어서 docker compose stop
$pids = "$PSScriptRoot\logs\pids"
if (-not (Test-Path $pids)) { Write-Host 'dev-up으로 띄운 프로세스가 없다'; return }

foreach ($line in Get-Content $pids) {
    $name, $id = $line -split ' '
    # 그사이 같은 번호를 다른 프로그램이 받았을 수 있어 java일 때만 끈다
    $p = Get-Process -Id $id -ErrorAction SilentlyContinue
    if ($p -and $p.ProcessName -eq 'java') { Stop-Process -Id $id; Write-Host "$name 종료" }
}
Remove-Item $pids
