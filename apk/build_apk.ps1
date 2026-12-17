# Build 100% Native Android Root APK for OPD2407-PPS (zero WebView, zero Gradle, zero AndroidX bloat)
$ErrorActionPreference = 'Stop'

$ApkDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RepoDir = Split-Path -Parent $ApkDir
$DistDir = Join-Path $RepoDir "dist"

# Use pure ASCII staging directory because Windows aapt2 does not handle non-ASCII paths cleanly
$Stage = Join-Path $env:TEMP "opd2407_pps_apk_build"

$SdkDir = if ($env:ANDROID_HOME) { $env:ANDROID_HOME } else { "$env:LOCALAPPDATA\Android\Sdk" }
$BuildTools = Join-Path $SdkDir "build-tools\34.0.0"
$AndroidJar = Join-Path $SdkDir "platforms\android-34\android.jar"

$Aapt2 = Join-Path $BuildTools "aapt2.exe"
$D8 = Join-Path $BuildTools "d8.bat"
$ZipAlign = Join-Path $BuildTools "zipalign.exe"
$ApkSigner = Join-Path $BuildTools "apksigner.bat"

foreach ($f in @($Aapt2, $D8, $ZipAlign, $ApkSigner, $AndroidJar)) {
  if (-not (Test-Path $f)) { throw "Missing SDK tool: $f" }
}

$KoRoot = Join-Path $RepoDir "ko"
$KoFiles = Get-ChildItem $KoRoot -Recurse -Filter "opd2407_pps_cpa.ko" | Sort-Object FullName
if ($KoFiles.Count -eq 0) { throw "No kernel modules found under $KoRoot" }

if (Test-Path $Stage) { Remove-Item -Recurse -Force $Stage }
New-Item -ItemType Directory -Force -Path `
  (Join-Path $Stage "assets\payload\ko"), `
  (Join-Path $Stage "res"), `
  (Join-Path $Stage "src"), `
  (Join-Path $Stage "gen"), `
  (Join-Path $Stage "classes"), `
  (Join-Path $Stage "dex"), `
  $DistDir | Out-Null

function Copy-LfFile($src, $dst) {
  $text = [System.IO.File]::ReadAllText($src, [System.Text.UTF8Encoding]::new($false))
  $text = $text -replace "`r`n", "`n"
  if ($text.Contains("`r")) { throw "Unexpected CR in $src" }
  [System.IO.File]::WriteAllText($dst, $text, [System.Text.UTF8Encoding]::new($false))
}

# Stage manifest, res, and java sources into ASCII directory
Copy-Item (Join-Path $ApkDir "AndroidManifest.xml") (Join-Path $Stage "AndroidManifest.xml") -Force
Copy-Item (Join-Path $ApkDir "res\*") (Join-Path $Stage "res") -Recurse -Force
Copy-Item (Join-Path $ApkDir "src\*") (Join-Path $Stage "src") -Recurse -Force

# Stage payload ONLY (zero webroot/HTML/JS!)
Copy-LfFile (Join-Path $RepoDir "ctl.sh") (Join-Path $Stage "assets\payload\ctl.sh")
Copy-LfFile (Join-Path $RepoDir "ko.sha256") (Join-Path $Stage "assets\payload\ko.sha256")

$ExpectedMap = @{}
foreach ($line in Get-Content (Join-Path $Stage "assets\payload\ko.sha256")) {
  $t = $line.Trim()
  if (-not $t) { continue }
  $parts = $t -split '\s+'
  $ExpectedMap[$parts[1]] = $parts[0].ToLower()
}

foreach ($kf in $KoFiles) {
  $kver = $kf.Directory.Name
  $dstDir = Join-Path $Stage "assets\payload\ko\$kver"
  New-Item -ItemType Directory -Force -Path $dstDir | Out-Null
  $dstKo = Join-Path $dstDir "opd2407_pps_cpa.ko"
  Copy-Item $kf.FullName $dstKo -Force
  $actual = (Get-FileHash $dstKo -Algorithm SHA256).Hash.ToLower()
  if (-not $ExpectedMap.ContainsKey($kver) -or $ExpectedMap[$kver] -ne $actual) {
    throw "KO SHA-256 mismatch for $kver (actual=$actual expected=$($ExpectedMap[$kver]))"
  }
}
Write-Host "Verified & staged $($KoFiles.Count) kernel modules against ko.sha256 (100% native, zero WebView)"

# 1. Compile resources
Write-Host "[1/6] aapt2 compile..."
& $Aapt2 compile --dir (Join-Path $Stage "res") -o (Join-Path $Stage "res.zip")
if ($LASTEXITCODE -ne 0) { throw "aapt2 compile failed" }

# 2. Link resources + manifest + assets
Write-Host "[2/6] aapt2 link..."
& $Aapt2 link `
  -I $AndroidJar `
  --manifest (Join-Path $Stage "AndroidManifest.xml") `
  -A (Join-Path $Stage "assets") `
  --java (Join-Path $Stage "gen") `
  -o (Join-Path $Stage "unsigned.apk") `
  (Join-Path $Stage "res.zip")
if ($LASTEXITCODE -ne 0) { throw "aapt2 link failed" }

# 3. Compile Java sources
Write-Host "[3/6] javac..."
$JavaFiles = @(
  (Get-ChildItem (Join-Path $Stage "src") -Recurse -Filter "*.java" | Select-Object -ExpandProperty FullName)
  (Get-ChildItem (Join-Path $Stage "gen") -Recurse -Filter "*.java" | Select-Object -ExpandProperty FullName)
)
& javac --release 8 -encoding UTF-8 -cp $AndroidJar -d (Join-Path $Stage "classes") @JavaFiles
if ($LASTEXITCODE -ne 0) { throw "javac failed" }

# 4. Dex classes
Write-Host "[4/6] d8..."
$ClassesJar = Join-Path $Stage "classes.jar"
& jar cf $ClassesJar -C (Join-Path $Stage "classes") .
if ($LASTEXITCODE -ne 0) { throw "jar cf failed" }
& $D8 --release --min-api 29 --lib $AndroidJar --output (Join-Path $Stage "dex") $ClassesJar
if ($LASTEXITCODE -ne 0) { throw "d8 failed" }

# 5. Pack classes.dex & zipalign
Write-Host "[5/6] pack classes.dex & zipalign..."
Push-Location (Join-Path $Stage "dex")
try {
  & jar uf (Join-Path $Stage "unsigned.apk") classes.dex
  if ($LASTEXITCODE -ne 0) { throw "jar uf failed" }
} finally {
  Pop-Location
}

& $ZipAlign -f -p 4 (Join-Path $Stage "unsigned.apk") (Join-Path $Stage "aligned.apk")
if ($LASTEXITCODE -ne 0) { throw "zipalign failed" }

# 6. Sign APK
Write-Host "[6/6] apksigner..."
$Keystore = Join-Path $env:LOCALAPPDATA "opd2407-pps-release.jks"
$StorePass = "opd2407pps"
$KeyAlias = "opd2407pps"
if (-not (Test-Path $Keystore)) {
  & keytool -genkeypair -v `
    -keystore $Keystore `
    -storepass $StorePass `
    -keypass $StorePass `
    -alias $KeyAlias `
    -keyalg RSA -keysize 2048 -validity 10000 `
    -dname "CN=OPD2407-PPS, O=OPD2407, C=CN"
  if ($LASTEXITCODE -ne 0) { throw "keytool failed" }
}

$SignedStage = Join-Path $Stage "signed.apk"
& $ApkSigner sign `
  --ks $Keystore `
  --ks-key-alias $KeyAlias `
  --ks-pass "pass:$StorePass" `
  --key-pass "pass:$StorePass" `
  --v1-signing-enabled true `
  --v2-signing-enabled true `
  --v3-signing-enabled true `
  --out $SignedStage `
  (Join-Path $Stage "aligned.apk")
if ($LASTEXITCODE -ne 0) { throw "apksigner sign failed" }

& $ApkSigner verify --print-certs $SignedStage
if ($LASTEXITCODE -ne 0) { throw "apksigner verify failed" }

$OutApk = Join-Path $DistDir "OPD2407-PPS-v1.2.0.apk"
Copy-Item $SignedStage $OutApk -Force

$ApkInfo = Get-Item $OutApk
$ApkSha = (Get-FileHash $OutApk -Algorithm SHA256).Hash.ToLower()
Write-Host ""
Write-Host "Built Native APK: $($ApkInfo.FullName) ($($ApkInfo.Length) bytes)"
Write-Host "SHA256:           $ApkSha"
