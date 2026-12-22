# Build all verified OPD2407 kernel modules from src/kernels.json and update ko.sha256
param(
    [string]$Clang = "C:\Program Files\LLVM\bin\clang.exe",
    [string]$Lld   = "C:\Program Files\LLVM\bin\ld.lld.exe"
)

$ErrorActionPreference = "Stop"
$SrcDir   = $PSScriptRoot
$RepoRoot = Split-Path -Parent $SrcDir
$Kernels  = Get-Content -Raw (Join-Path $SrcDir "kernels.json") | ConvertFrom-Json

$baseCflags = @(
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

$shaLines = New-Object System.Collections.Generic.List[string]

foreach ($k in $Kernels) {
    $kver = $k.kver
    $outDir = Join-Path $RepoRoot "ko\$kver"
    New-Item -ItemType Directory -Force -Path $outDir | Out-Null

    $cpaDefs = @(
        "-DCPA_CURR_PROTO_OFF=$($k.curr)",
        "-DCPA_DISABLE_MASK_OFF=$($k.dis)",
        "-DCPA_DEFAULT_PROTO_OFF=$($k.def)",
        "-DCPA_READY_PROTO_OFF=$($k.rdy)",
        "-DCPA_SUPPORTED_PROTO_OFF=$($k.sup)",
        "-DCPA_PRIO_TABLE_OFF=$($k.prio)",
        "-DCPA_PRIO_STRIDE=$($k.stride)",
        "-DCPA_REQUEST_LOCK_OFF=$($k.lock)",
        "-DCPA_REGION_ID_OFF=$($k.region)",
        "-DOPLUS_ANCHOR_OFF=$($k.anchor_off)",
        "-DOPLUS_FIND_VOTABLE_OFF=$($k.find_votable_off)",
        "-DOPLUS_VOTE_OFF=$($k.vote_off)",
        "-DOPLUS_ADD_CHECK_OFF=$($k.add_check_off)"
    )
    if ($k.PSObject.Properties.Match("votable_check_list").Count -gt 0 -and $k.votable_check_list) {
        $cpaDefs += "-DVOTABLE_CHECK_LIST_OFF=$($k.votable_check_list)"
    }
    if ($k.PSObject.Properties.Match("votable_check_lock").Count -gt 0 -and $k.votable_check_lock) {
        $cpaDefs += "-DVOTABLE_CHECK_LOCK_OFF=$($k.votable_check_lock)"
    }
    $metaDefs = @(
        "-DVERMAGIC_KVER=$kver"
    )

    & $Clang @baseCflags @cpaDefs  -c "$SrcDir\opd2407_pps_cpa.c" -o "$SrcDir\opd2407_pps_cpa.o"
    if ($LASTEXITCODE -ne 0) { throw "clang opd2407_pps_cpa.c failed for $kver" }
    & $Clang @baseCflags @metaDefs -c "$SrcDir\module_meta.c"     -o "$SrcDir\module_meta.o"
    if ($LASTEXITCODE -ne 0) { throw "clang module_meta.c failed for $kver" }
    & $Clang --target=aarch64-linux-gnu -c "$SrcDir\entry_kcfi.S" -o "$SrcDir\entry_kcfi.o"
    if ($LASTEXITCODE -ne 0) { throw "clang entry_kcfi.S failed for $kver" }

    $outKo = Join-Path $outDir "opd2407_pps_cpa.ko"
    & $Lld -r --build-id=sha1 -z noexecstack `
        "$SrcDir\opd2407_pps_cpa.o" `
        "$SrcDir\module_meta.o" `
        "$SrcDir\entry_kcfi.o" `
        -o $outKo
    if ($LASTEXITCODE -ne 0) { throw "ld.lld failed for $kver" }

    Remove-Item -Force "$SrcDir\opd2407_pps_cpa.o", "$SrcDir\module_meta.o", "$SrcDir\entry_kcfi.o"

    $sha = (Get-FileHash $outKo -Algorithm SHA256).Hash.ToLower()
    $shaLines.Add("$sha  $kver")
    Write-Host ("Built {0,-38}  {1}  ({2})" -f $kver, $sha.Substring(0, 12), ($k.roms -join ", "))
}

# Write unified LF ko.sha256 at repo root
$rootShaPath = Join-Path $RepoRoot "ko.sha256"
[System.IO.File]::WriteAllText($rootShaPath, ($shaLines -join "`n") + "`n", [System.Text.UTF8Encoding]::new($false))
Write-Host "`nUpdated $rootShaPath ($($shaLines.Count) kernels)"

# Run full offline ELF/kCFI/x18/reloc audit across all .ko files
& python (Join-Path $SrcDir "verify_ko.py")
if ($LASTEXITCODE -ne 0) { throw "verify_ko.py failed" }
