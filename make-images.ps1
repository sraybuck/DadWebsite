# Generates web-sized images from the originals in img/.
#   img/thumbs/  - ~600px on the short side, for the gallery grid
#   img/large/   - ~2400px on the long side, shown when a painting is clicked
# Originals in img/ are never modified. Re-run after adding new paintings.
Add-Type -AssemblyName System.Drawing

$root = $PSScriptRoot
$src = Join-Path $root 'img'
$sizes = @{ thumbs = 600; large = 2400 }
$quality = @{ thumbs = 82L; large = 90L }

# Crops that trim leftover paper from the scans.
# Values are fractions of the original image: left, top, right, bottom (0 = top/left edge, 1 = bottom/right edge).
# Not listed (already fill the page): Cardinal, Ornaments, treecard.
$crops = @{
    # Painted edge to edge: cropped just inside the painted area, so no white strip shows
    'beach with boat.jpg'  = 0.274, 0.051, 0.968, 0.645
    'Beach.jpg'            = 0.046, 0.092, 0.934, 0.957
    'Bird on Fence.jpg'    = 0.092, 0.030, 0.941, 0.958
    'Boardwalk.jpg'        = 0.045, 0.109, 0.912, 0.957
    'Farmhouse.jpg'        = 0.130, 0.112, 0.942, 0.956
    'Fence in Woods.jpg'   = 0.026, 0.060, 0.960, 0.985
    'House on Prairie.jpg' = 0.030, 0.068, 0.952, 0.978
    'Red Sail.jpg'         = 0.020, 0.033, 0.932, 0.951
    'St Augustine Bridge.jpg'      = 0.028, 0.063, 0.957, 0.977
    'St Augustine Castillo.jpg'    = 0.013, 0.050, 0.975, 0.997
    'Still Life.jpg'       = 0.073, 0.056, 1.000, 1.000
    # Subject on white paper: centered with small, even margins
    'Assorted Flowers.jpg'     = 0.012, 0.041, 0.929, 0.954
    'Assorted Leaves.jpg'      = 0.012, 0.000, 0.954, 0.916
    'Bunny.jpg'            = 0.335, 0.077, 0.860, 0.650
    'Chick.jpg'            = 0.424, 0.107, 0.784, 0.599
    'Cornucopia.jpg'       = 0.056, 0.086, 0.943, 0.965
    'Duck.jpg'             = 0.345, 0.240, 1.000, 0.898
    'Geraniums2.jpg'       = 0.054, 0.023, 0.953, 1.000
    'Geraniums3.jpg'       = 0.066, 0.042, 0.975, 1.000
    'Globe.jpg'            = 0.382, 0.360, 0.986, 0.904
    'Koi Fish.jpg'         = 0.075, 0.037, 1.000, 0.975
}

# Scans that hold more than one picture. Each picture gets its own title and crop.
$splits = @{
    'Xmas trees.jpg' = @(
        @{ title = 'Xmas Tree';     crop = 0.021, 0.150, 0.426, 0.847 }
        @{ title = 'Xmas Branches'; crop = 0.497, 0.177, 0.931, 0.852 }
    )
}

$jpeg = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' }

function Save-Resized($img, $srcRect, $maxSide, $outPath, $q, [switch]$ShortSide) {
    # Thumbs are sized by their short side so wide and tall paintings are equally sharp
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
    $img = [System.Drawing.Image]::FromFile($file.FullName)
    # Respect EXIF orientation from cameras/phones
    if ($img.PropertyIdList -contains 0x0112) {
        switch ($img.GetPropertyItem(0x0112).Value[0]) {
            3 { $img.RotateFlip('Rotate180FlipNone') }
            6 { $img.RotateFlip('Rotate90FlipNone') }
            8 { $img.RotateFlip('Rotate270FlipNone') }
        }
    }
    $pieces = $splits[$file.Name]
    if (-not $pieces) { $pieces = @(@{ title = [IO.Path]::GetFileNameWithoutExtension($file.Name); crop = $crops[$file.Name] }) }
    foreach ($piece in $pieces) {
        $outName = $piece.title + '.jpg'
        $crop = $piece.crop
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
        $entries += [ordered]@{ file = $outName; title = $piece.title; w = $t.Width; h = $t.Height }
        $t.Dispose()
    }
    $img.Dispose()
    Write-Host "done: $($file.Name)"
}

# Write the painting list the page reads
$json = $entries | ConvertTo-Json -Depth 3
if ($entries.Count -eq 1) { $json = "[$json]" }
[IO.File]::WriteAllText((Join-Path $root 'paintings.js'), "window.PAINTINGS = $json;`n", (New-Object System.Text.UTF8Encoding $false))
Write-Host "Wrote paintings.js with $($entries.Count) paintings"
