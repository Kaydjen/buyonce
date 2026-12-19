param(
    [string]$KeysFile = 'C:\keys\buyonce-ai.json',
    [switch]$Debug
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $KeysFile -PathType Leaf)) {
    Write-Host "Keys file not found: $KeysFile" -ForegroundColor Red
    Write-Host "Create it outside the repository with any subset of these JSON fields:"
    Write-Host '  {'
    Write-Host '    "BUYONCE_GOOGLE_API_KEY": "...",'
    Write-Host '    "BUYONCE_GROQ_API_KEY": "...",'
    Write-Host '    "BUYONCE_CLOUDFLARE_API_KEY": "...",'
    Write-Host '    "BUYONCE_CLOUDFLARE_ACCOUNT_ID": "..."'
    Write-Host '  }'
    exit 1
}

$repoRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..')).TrimEnd('\') + '\'
$resolvedKeys = [System.IO.Path]::GetFullPath($KeysFile)
if ($resolvedKeys.StartsWith($repoRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
    Write-Host "Refusing to use a keys file inside the repository: $resolvedKeys" -ForegroundColor Red
    exit 1
}

if ($Debug) {
    $args = @('build', 'apk', '--debug', "--dart-define-from-file=$resolvedKeys")
    $srcApk = Join-Path $repoRoot 'build\app\outputs\flutter-apk\app-debug.apk'
    $dstApk = Join-Path $repoRoot 'build\buyonce-personal-debug.apk'
} else {
    $args = @(
        'build', 'apk', '--release',
        '--target-platform', 'android-arm,android-arm64',
        "--dart-define-from-file=$resolvedKeys"
    )
    $srcApk = Join-Path $repoRoot 'build\app\outputs\flutter-apk\app-release.apk'
    $dstApk = Join-Path $repoRoot 'build\buyonce-personal.apk'
}

& flutter @args
if ($LASTEXITCODE -ne 0) {
    exit $LASTEXITCODE
}

if (-not (Test-Path -LiteralPath $srcApk -PathType Leaf)) {
    Write-Host "Expected APK was not produced: $srcApk" -ForegroundColor Red
    exit 1
}

Move-Item -LiteralPath $srcApk -Destination $dstApk -Force
$sizeMb = [Math]::Round((Get-Item -LiteralPath $dstApk).Length / 1MB, 1)
Write-Host "Built personal APK: $dstApk ($sizeMb MB)"
Write-Host "Do not publish this file; build public releases without --dart-define-from-file."
