# Build tiny static zero-dependency ARM64 control daemon (bin/opd2407_ppsd)
$ErrorActionPreference = "Stop"

$CLANG = "C:\Program Files\LLVM\bin\clang.exe"
$LLD = "C:\Program Files\LLVM\bin\ld.lld.exe"
$READOBJ = "C:\Program Files\LLVM\bin\llvm-readobj.exe"
$STRIP = "C:\Program Files\LLVM\bin\llvm-strip.exe"

$ROOT = Split-Path -Parent $PSScriptRoot
$SRC = Join-Path $PSScriptRoot "opd2407_ppsd.c"
$BIN_DIR = Join-Path $ROOT "bin"
$OUT_BIN = Join-Path $BIN_DIR "opd2407_ppsd"

if (!(Test-Path $BIN_DIR)) {
    New-Item -ItemType Directory -Path $BIN_DIR | Out-Null
}

# Stage in ASCII temp dir so LLVM tools never choke on non-ASCII workspace paths
$STAGE = Join-Path $env:TEMP "opd2407_ppsd_build"
if (Test-Path $STAGE) { Remove-Item -Recurse -Force $STAGE }
New-Item -ItemType Directory -Path $STAGE | Out-Null

$STAGE_C = Join-Path $STAGE "opd2407_ppsd.c"
$STAGE_O = Join-Path $STAGE "opd2407_ppsd.o"
$STAGE_ELF = Join-Path $STAGE "opd2407_ppsd"
Copy-Item $SRC $STAGE_C

Write-Host "[1/3] Compiling static ARM64 daemon..."
& $CLANG `
    --target=aarch64-linux-gnu `
    -O2 `
    -ffreestanding `
    -fno-builtin `
    -fno-stack-protector `
    -fno-asynchronous-unwind-tables `
    -fno-unwind-tables `
    -fno-ident `
    -Wall -Wextra -Werror `
    -c $STAGE_C -o $STAGE_O
if ($LASTEXITCODE -ne 0) { throw "clang failed" }

Write-Host "[2/3] Linking static ARM64 ELF..."
& $LLD `
    -static `
    --gc-sections `
    --build-id=none `
    -e _start `
    $STAGE_O -o $STAGE_ELF
if ($LASTEXITCODE -ne 0) { throw "ld.lld failed" }

& $STRIP --strip-all $STAGE_ELF
if ($LASTEXITCODE -ne 0) { throw "llvm-strip failed" }

Write-Host "[3/3] Verifying ELF headers & zero dynamic deps..."
$hdr = & $READOBJ -h -l $STAGE_ELF
if ($hdr -match "PT_INTERP|PT_DYNAMIC") {
    throw "Daemon binary must be fully static (found PT_INTERP or PT_DYNAMIC)"
}
if (!($hdr -match "EM_AARCH64")) {
    throw "Daemon binary is not AArch64"
}

Copy-Item -Force $STAGE_ELF $OUT_BIN
$size = (Get-Item $OUT_BIN).Length
$sha = (Get-FileHash -Algorithm SHA256 $OUT_BIN).Hash.ToLower()
Write-Host "OK: $OUT_BIN ($size bytes, sha256=$sha)"
