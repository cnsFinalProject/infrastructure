$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$oldPassword = $env:LOCAL_DB_PASSWORD
try {
    $env:LOCAL_DB_PASSWORD = 'validation-only'
    docker compose -f "$root/local/compose.yaml" config --quiet
    if ($LASTEXITCODE -ne 0) { throw 'Compose 설정 검증 실패' }
    foreach ($target in 'dev', 'prod') {
        $manifest = kubectl kustomize "$root/deploy/$target"
        if ($LASTEXITCODE -ne 0 -or $manifest -notcontains "  name: baroborrow-$target") {
            throw "$target 환경 렌더링 실패"
        }
    }
} finally {
    $env:LOCAL_DB_PASSWORD = $oldPassword
}
