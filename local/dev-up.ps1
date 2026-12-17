# 로컬 통합 실행: Compose(DB · Valkey · Kafka)를 띄우고 서비스 7개와 gateway를 jar로 띄운다
#   .\dev-up.ps1                   전부 띄운다
#   .\dev-up.ps1 -Skip contract    contract만 빼고 띄운다. contract는 IntelliJ에서 'contract local'로 실행한다
#   .\dev-up.ps1 -Root D:\work     서비스 저장소들이 이 저장소(infrastructure)와 같은 폴더에 있지 않을 때
#   .\dev-up.ps1 -Logs             띄운 서비스마다 로그 창을 하나씩 연다
# 끄기는 .\dev-down.ps1. 로그는 logs\<이름>.log
param(
    [string[]]$Skip = @(),
    [string]$Root = (Split-Path (Split-Path $PSScriptRoot)),
    [switch]$Logs
)

# 이름 = 앱 포트, 디버그 포트. 앱 포트는 그 서비스 application-local.yaml의 server.port와 같아야 한다
$apps = [ordered]@{
    'user'         = 8089, 5005
    'contract'     = 8082, 5006
    'trade'        = 8083, 5007
    'notification' = 8084, 5008
    'admin'        = 8085, 5009
    'document'     = 8086, 5010
    'open-banking' = 8088, 5011
    'gateway'      = 8080, 5012
}
foreach ($s in $Skip) { if (-not $apps.Contains($s)) { throw "모르는 이름: $s (쓸 수 있는 이름: $($apps.Keys -join ', '))" } }

# jar는 Java 21로 빌드된다. JAVA_HOME이 21 미만이면 IntelliJ가 받아 둔 JDK(~\.jdks)에서 21 이상을 찾는다
function Find-Java {
    $homes = @($env:JAVA_HOME) + @(Get-ChildItem "$HOME\.jdks" -Directory -ErrorAction SilentlyContinue | ForEach-Object FullName)
    foreach ($h in $homes) {
        if (-not $h -or -not (Test-Path "$h\release")) { continue }
        $m = Select-String -Path "$h\release" -Pattern 'JAVA_VERSION="(\d+)'
        if ($m -and [int]$m.Matches[0].Groups[1].Value -ge 21) { return "$h\bin\java.exe" }
    }
    throw 'JDK 21 이상을 찾지 못했다. JAVA_HOME을 JDK 21 폴더로 맞춘다'
}
$java = Find-Java

# .env에서 비밀번호를 바꿨으면 서비스도 같은 값을 쓰게 넘긴다. 없으면 서비스 yml 기본값(local)
$pw = Select-String -Path "$PSScriptRoot\.env" -Pattern '^LOCAL_DB_PASSWORD=(.+)$' -ErrorAction SilentlyContinue
if (-not $env:LOCAL_DB_PASSWORD -and $pw) { $env:LOCAL_DB_PASSWORD = $pw.Matches[0].Groups[1].Value.Trim() }

docker compose -f "$PSScriptRoot\compose.yaml" up -d --wait
if ($LASTEXITCODE -ne 0) { throw 'Compose를 띄우지 못했다. docker compose ps로 상태를 본다' }

$logDir = "$PSScriptRoot\logs"
New-Item -ItemType Directory -Force $logDir | Out-Null
$started = @()

foreach ($name in $apps.Keys) {
    $port, $debug = $apps[$name]
    if ($Skip -contains $name) { Write-Host "$name 건너뜀(-Skip)"; continue }
    # IntelliJ 등에서 이미 띄운 서비스는 그대로 둔다
    if (Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue) { Write-Host "$name 건너뜀(포트 $port 사용 중)"; continue }
    $repo = Join-Path $Root "$name-service"
    if (-not (Test-Path $repo)) { Write-Warning "$repo 없음 - 건너뜀"; continue }

    Write-Host "$name 빌드"
    & "$repo\gradlew.bat" -p $repo bootJar -q
    if ($LASTEXITCODE -ne 0) { Write-Warning "$name 빌드 실패 - 건너뜀"; continue }

    # 디버그 포트는 127.0.0.1에만 연다. JDWP는 붙은 쪽이 아무 코드나 실행할 수 있어 밖으로 열면 안 된다
    # 전역 ErrorActionPreference=Stop은 쓰지 않는다. PS 5.1은 docker · gradle이 stderr에 쓰는 진행 메시지도 오류로 바꿔 멈춘다
    $p = Start-Process $java -PassThru -ErrorAction Stop -WindowStyle Hidden -WorkingDirectory $repo `
        -ArgumentList "-agentlib:jdwp=transport=dt_socket,server=y,suspend=n,address=127.0.0.1:$debug", '-jar', "`"$repo\build\libs\app.jar`"", '--spring.profiles.active=local' `
        -RedirectStandardOutput "$logDir\$name.log" -RedirectStandardError "$logDir\$name.err.log"
    Add-Content "$logDir\pids" "$name $($p.Id)"
    # 로그 창은 파일을 따라 읽기만 한다. 창을 닫아도 서비스는 그대로고, dev-down이 같이 닫는다
    if ($Logs) {
        $w = Start-Process powershell -PassThru -ArgumentList '-NoExit', '-Command', "`$host.UI.RawUI.WindowTitle = '$name'; Get-Content '$logDir\$name.log' -Wait -Tail 50"
        Add-Content "$logDir\pids" "$name-log $($w.Id)"
    }
    $started += [pscustomobject]@{ Name = $name; Port = $port; Debug = $debug; Process = $p }
}

# 다 뜰 때까지 기다린다(최대 3분). 먼저 꺼진 프로세스는 바로 실패로 본다
$deadline = (Get-Date).AddMinutes(3)
foreach ($s in $started) {
    $state = '실패'
    while ((Get-Date) -lt $deadline -and -not $s.Process.HasExited) {
        try {
            Invoke-WebRequest "http://localhost:$($s.Port)/actuator/health" -UseBasicParsing -TimeoutSec 2 | Out-Null
            $state = 'UP'; break
        } catch { Start-Sleep -Seconds 2 }
    }
    $s | Add-Member State $state
}
$started | Format-Table Name, Port, Debug, State -AutoSize
if ($started | Where-Object State -ne 'UP') { Write-Warning "실패한 것은 $logDir\<이름>.log 를 본다" }
