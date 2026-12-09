param(
  [ValidateSet('x64','arm64')]
  [string]$Architecture = 'x64'
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$outDir = Join-Path $root 'native_libs'
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
$release = 'wasm_run-v0.2.0'
$asset = if ($Architecture -eq 'arm64') {
  'wasm_run_dart-dynamic-aarch64-pc-windows-msvc'
} else {
  'wasm_run_dart-dynamic-x86_64-pc-windows-msvc'
}
$expected = if ($Architecture -eq 'arm64') {
  '9998fd1553f672a5e81c3771290a65e8138e57e997133f8d3c88fbbb8f15ad61'
} else {
  'e534e344eda090e141a0d22234f7c37fdfa76aad9ea5b4101816cf32f95c61b8'
}
$destination = Join-Path $outDir $asset
if (Test-Path $destination) {
  $existing = (Get-FileHash -Algorithm SHA256 $destination).Hash.ToLowerInvariant()
  if ($existing -eq $expected) {
    Write-Host "Native runtime already verified: $asset"
    exit 0
  }
  Remove-Item -Force $destination
}
$url = "https://github.com/juancastillo0/wasm_run/releases/download/$release/$asset"
$temp = "$destination.part"
for ($attempt = 1; $attempt -le 6; $attempt++) {
  try {
    Write-Host "Downloading $asset (attempt $attempt/6)..."
    Invoke-WebRequest -Uri $url -OutFile $temp -UseBasicParsing
    $actual = (Get-FileHash -Algorithm SHA256 $temp).Hash.ToLowerInvariant()
    if ($actual -ne $expected) { throw "SHA-256 mismatch. Expected $expected, got $actual" }
    Move-Item -Force $temp $destination
    Write-Host "Verified: $destination"
    exit 0
  } catch {
    if (Test-Path $temp) { Remove-Item -Force $temp }
    if ($attempt -eq 6) { throw }
    Start-Sleep -Seconds 2
  }
}
