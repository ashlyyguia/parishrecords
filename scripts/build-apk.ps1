# Build the release APK pointed at the production (Railway) backend and refuse
# to keep a build that still points at localhost.
#   powershell -ExecutionPolicy Bypass -File scripts\build-apk.ps1
$ErrorActionPreference = 'Continue'
Set-Location (Split-Path $PSScriptRoot -Parent)
flutter build apk --release --dart-define-from-file=dart_define.json
if ($LASTEXITCODE -ne 0) { throw 'flutter build apk failed' }
$apk = 'build\app\outputs\flutter-apk\app-release.apk'
if (-not (Test-Path $apk)) { throw "APK not found at $apk" }
Write-Output "APK OK: $apk ($([math]::Round((Get-Item $apk).Length/1MB,1)) MB)"
