# Generates web-sized images from the originals in img/.
#   img/thumbs/  - ~600px on the short side, for the square-cropped gallery grid
#   img/large/   - ~2400px on the long side, shown when a painting is clicked
# Originals in img/ are never modified. Re-run after adding new paintings.
Add-Type -AssemblyName System.Drawing

$root = $PSScriptRoot
$src = Join-Path $root 'img'
$sizes = @{ thumbs = 600; large = 2400 }
$quality = @{ thumbs = 82L; large = 90L }

# Optional crops for scans with lots of empty paper around the painting.
# Values are fractions of the original image: left, top, right, bottom (0 = top/left edge, 1 = bottom/right edge).
$crops = @{
    'beach with boat.jpg' = 0.265, 0.033, 0.977, 0.658
    'Bunny.jpg'           = 0.309, 0.073, 0.886, 0.667
    'Chick.jpg'           = 0.392, 0.079, 0.807, 0.625
    'Globe.jpg'           = 0.352, 0.335, 0.995, 0.935
    'Duck.jpg'            = 0.303, 0.220, 1.000, 0.930
}

# Paintings shown whole (not square-cropped) in the grid, padded with white.
# Good for a subject on plain white paper whose edges would otherwise be cut off.
$fitWhole = @('Bunny.jpg', 'Chick.jpg', 'Globe.jpg', 'Duck.jpg')

$jpeg = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' }

function Save-Resized($img, $srcRect, $maxSide, $outPath, $q, [switch]$ShortSide) {
    # Thumbs are cropped to squares on the page, so size them by their short side to stay sharp
    $side = if ($ShortSide) { [Math]::Min($srcRect.Width, $srcRect.Height) } else { [Math]::Max($srcRect.Width, $srcRect.Height) }
    $scale = [Math]::Min(1.0, $maxSide / $side)
    $w = [int][Math]::Round($srcRect.Width * $scale)
    $h = [int][Math]::Round($srcRect.Height * $scale)
    $bmp = New-Object System.Drawing.Bitmap $w, $h
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.Clear([System.Drawing.Color]::White)  # flatten any transparency
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
    $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $attrs = New-Object System.Drawing.Imaging.ImageAttributes
    $attrs.SetWrapMode([System.Drawing.Drawing2D.WrapMode]::TileFlipXY)  # avoids faint edge halos
    $g.DrawImage($img, (New-Object System.Drawing.Rectangle 0, 0, $w, $h),
        $srcRect.X, $srcRect.Y, $srcRect.Width, $srcRect.Height, [System.Drawing.GraphicsUnit]::Pixel, $attrs)
    $attrs.Dispose()
    $params = New-Object System.Drawing.Imaging.EncoderParameters 1
    $params.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter ([System.Drawing.Imaging.Encoder]::Quality), $q
    $bmp.Save($outPath, $jpeg, $params)
    $g.Dispose(); $bmp.Dispose()
}

foreach ($dir in $sizes.Keys) { New-Item -ItemType Directory -Force (Join-Path $src $dir) | Out-Null }

$entries = @()
Get-ChildItem $src -File | Where-Object { $_.Extension -match '^\.(jpe?g|png)$' } | Sort-Object Name | ForEach-Object {
    $file = $_
    $outName = [IO.Path]::GetFileNameWithoutExtension($file.Name) + '.jpg'
    $img = [System.Drawing.Image]::FromFile($file.FullName)
    # Respect EXIF orientation from cameras/phones
    if ($img.PropertyIdList -contains 0x0112) {
        switch ($img.GetPropertyItem(0x0112).Value[0]) {
            3 { $img.RotateFlip('Rotate180FlipNone') }
            6 { $img.RotateFlip('Rotate90FlipNone') }
            8 { $img.RotateFlip('Rotate270FlipNone') }
        }
    }
    $crop = $crops[$file.Name]
    if ($crop) {
        $x = [int]($crop[0] * $img.Width); $y = [int]($crop[1] * $img.Height)
        $srcRect = New-Object System.Drawing.Rectangle $x, $y, ([int]($crop[2] * $img.Width) - $x), ([int]($crop[3] * $img.Height) - $y)
    } else {
        $srcRect = New-Object System.Drawing.Rectangle 0, 0, $img.Width, $img.Height
    }
    foreach ($dir in $sizes.Keys) {
        $out = Join-Path (Join-Path $src $dir) $outName
        # Cropped images are always rebuilt so changes to their crop take effect
        if ($crop -or -not (Test-Path $out) -or (Get-Item $out).LastWriteTime -lt $file.LastWriteTime) {
            Save-Resized $img $srcRect $sizes[$dir] $out $quality[$dir] -ShortSide:($dir -eq 'thumbs')
        }
    }
    $t = [System.Drawing.Image]::FromFile((Join-Path (Join-Path $src 'thumbs') $outName))
    $entries += [ordered]@{ file = $outName; title = [IO.Path]::GetFileNameWithoutExtension($file.Name); w = $t.Width; h = $t.Height; whole = ($fitWhole -contains $file.Name) }
    $t.Dispose(); $img.Dispose()
    Write-Host "done: $($file.Name)"
}

# Write the painting list the page reads
$json = $entries | ConvertTo-Json -Depth 3
if ($entries.Count -eq 1) { $json = "[$json]" }
[IO.File]::WriteAllText((Join-Path $root 'paintings.js'), "window.PAINTINGS = $json;`n", (New-Object System.Text.UTF8Encoding $false))
Write-Host "Wrote paintings.js with $($entries.Count) paintings"
