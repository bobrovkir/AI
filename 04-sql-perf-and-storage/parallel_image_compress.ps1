<#
.SYNOPSIS
    Parallel in-place JPEG optimizer preserving NTFS ACLs, ownership, and timestamps.

.DESCRIPTION
    Spawns N background Windows Scheduled Task workers (low I/O & CPU priority) that
    shard a directory tree by file index (index % TotalWorkers).
    - Fixes EXIF orientation (tag 0x0112) before resizing.
    - Scales longest side down to MaxSide px using HighQualityBicubic.
    - Overwrites target file content in place ONLY if compressed size < 85% of original,
      preserving original CreationTime, LastWriteTime, NTFS ACLs, and owner.
#>
param(
    [string]$RootPath = 'D:\Shares\ProductPhotos',
    [string]$WorkDir = 'C:\Ops\ImageCompress',
    [int]$Workers = 4,
    [int]$MaxSide = 1600,
    [int]$Quality = 80,
    [int]$MinSizeKB = 150
)

$ErrorActionPreference = 'Stop'
New-Item -Path $WorkDir -ItemType Directory -Force | Out-Null

$workerScript = @'
param(
    [int]$Idx,
    [int]$Total,
    [string]$RootPath,
    [string]$WorkDir,
    [int]$MaxSide,
    [int]$Quality,
    [int]$MinSizeKB
)
$ProgressPreference = 'SilentlyContinue'
Add-Type -AssemblyName System.Drawing

$minBytes = $MinSizeKB * 1KB
$logPath = Join-Path $WorkDir "worker_$Idx.log"
$jpgCodec = [Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' }
$encParams = New-Object Drawing.Imaging.EncoderParameters 1
$encParams.Param[0] = New-Object Drawing.Imaging.EncoderParameter([Drawing.Imaging.Encoder]::Quality, [long]$Quality)

$i = 0; $seen = 0; $converted = 0; $errors = 0; $bytesBefore = 0L; $bytesAfter = 0L
"START $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')" | Out-File $logPath

foreach ($file in [IO.Directory]::EnumerateFiles($RootPath, '*', [IO.SearchOption]::AllDirectories)) {
    if ($file -notmatch '\.(jpe?g)$') { continue }
    $i++
    if (($i % $Total) -ne $Idx) { continue }

    $fi = New-Object IO.FileInfo $file
    if ($fi.Length -lt $minBytes -or $fi.LastWriteTime -gt (Get-Date).AddMinutes(-10)) { continue }

    $seen++
    $tmpFile = "$file.conv.tmp"
    $img = $null
    try {
        $img = [Drawing.Image]::FromFile($file)
        if ($img.PropertyIdList -contains 0x0112) {
            switch ($img.GetPropertyItem(0x0112).Value[0]) {
                3 { $img.RotateFlip('Rotate180FlipNone') }
                6 { $img.RotateFlip('Rotate90FlipNone') }
                8 { $img.RotateFlip('Rotate270FlipNone') }
            }
        }

        $w = $img.Width; $h = $img.Height
        $scale = [math]::Min(1.0, $MaxSide / [double][math]::Max($w, $h))
        $nw = [int][math]::Max(1, $w * $scale)
        $nh = [int][math]::Max(1, $h * $scale)

        $bmp = New-Object Drawing.Bitmap $nw, $nh
        $bmp.SetResolution(96, 96)
        $gfx = [Drawing.Graphics]::FromImage($bmp)
        $gfx.InterpolationMode = 'HighQualityBicubic'
        $gfx.Clear('White')
        $gfx.DrawImage($img, 0, 0, $nw, $nh)
        $gfx.Dispose()
        $img.Dispose(); $img = $null

        $bmp.Save($tmpFile, $jpgCodec, $encParams)
        $bmp.Dispose()

        $newLen = (New-Object IO.FileInfo $tmpFile).Length
        if ($newLen -lt ($fi.Length * 0.85)) {
            $ct = $fi.CreationTime; $wt = $fi.LastWriteTime; $at = $fi.Attributes
            if ($at -band [IO.FileAttributes]::ReadOnly) {
                [IO.File]::SetAttributes($file, [IO.FileAttributes]::Normal)
            }
            # In-place copy keeps existing NTFS ACLs and file owner intact
            [IO.File]::Copy($tmpFile, $file, $true)
            $updated = New-Object IO.FileInfo $file
            $updated.CreationTime = $ct
            $updated.LastWriteTime = $wt
            [IO.File]::SetAttributes($file, ($at -band (-bnot [IO.FileAttributes]::ReparsePoint) -band (-bnot [IO.FileAttributes]::SparseFile)))

            $converted++
            $bytesBefore += $fi.Length
            $bytesAfter += $newLen
        }
    } catch {
        $errors++
        "ERR $file : $($_.Exception.Message)" | Out-File $logPath -Append
        if ($img) { try { $img.Dispose() } catch {} }
    } finally {
        Remove-Item $tmpFile -Force -ErrorAction SilentlyContinue
    }

    if ($seen % 500 -eq 0) {
        "PROG $(Get-Date -Format 'HH:mm:ss') seen=$seen conv=$converted err=$errors before=$([math]::Round($bytesBefore/1MB))MB after=$([math]::Round($bytesAfter/1MB))MB" | Out-File $logPath -Append
    }
}

"DONE $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') seen=$seen conv=$converted err=$errors before=$([math]::Round($bytesBefore/1MB))MB after=$([math]::Round($bytesAfter/1MB))MB" | Out-File $logPath -Append
'@

$workerPath = Join-Path $WorkDir 'worker.ps1'
[IO.File]::WriteAllText($workerPath, $workerScript, (New-Object Text.UTF8Encoding $true))

0..($Workers - 1) | ForEach-Object {
    $argStr = "-NoProfile -ExecutionPolicy Bypass -File `"$workerPath`" -Idx $_ -Total $Workers -RootPath `"$RootPath`" -WorkDir `"$WorkDir`" -MaxSide $MaxSide -Quality $Quality -MinSizeKB $MinSizeKB"
    $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $argStr
    $settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit (New-TimeSpan -Days 3) -Priority 7 -StartWhenAvailable
    Register-ScheduledTask -TaskName "OpsImageCompress_$_" -Action $action -Settings $settings -User 'SYSTEM' -RunLevel Highest -Force | Out-Null
    Start-ScheduledTask -TaskName "OpsImageCompress_$_"
}

Write-Output "Started $Workers worker tasks under $WorkDir"
