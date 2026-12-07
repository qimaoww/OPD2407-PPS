param(
    [string]$Clang = "C:\Program Files\LLVM\bin\clang.exe",
    [string]$Lld   = "C:\Program Files\LLVM\bin\ld.lld.exe",
    [string]$KVer  = "6.1.157-android14-11-o-ga55e23467c6c"
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
$SrcDir   = $PSScriptRoot
$OutDir   = Join-Path $RepoRoot "ko\$KVer"
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

$cflags = @(
    "--target=aarch64-linux-gnu",
    "-O2",
    "-ffreestanding",
    "-fno-builtin",
    "-fno-stack-protector",
    "-fno-asynchronous-unwind-tables",
    "-fno-unwind-tables",
    "-fno-PIC",
    "-fno-PIE",
    "-fno-optimize-sibling-calls",
    "-fdirect-access-external-data",
    "-ffixed-x18",
    "-mbranch-protection=pac-ret+leaf",
    "-mgeneral-regs-only",
    "-Wall", "-Wextra", "-Werror"
)

& $Clang @cflags -c "$SrcDir\opd2407_pps_cpa.c" -o "$SrcDir\opd2407_pps_cpa.o"
& $Clang @cflags -c "$SrcDir\module_meta.c"     -o "$SrcDir\module_meta.o"
& $Clang --target=aarch64-linux-gnu -c "$SrcDir\entry_kcfi.S" -o "$SrcDir\entry_kcfi.o"

$OutKo = Join-Path $OutDir "opd2407_pps_cpa.ko"
& $Lld -r --build-id=sha1 -z noexecstack `
    "$SrcDir\opd2407_pps_cpa.o" `
    "$SrcDir\module_meta.o" `
    "$SrcDir\entry_kcfi.o" `
    -o $OutKo

Remove-Item -Force "$SrcDir\opd2407_pps_cpa.o", "$SrcDir\module_meta.o", "$SrcDir\entry_kcfi.o"

Write-Host "Built: $OutKo"
Get-FileHash $OutKo -Algorithm SHA256 | Format-List
