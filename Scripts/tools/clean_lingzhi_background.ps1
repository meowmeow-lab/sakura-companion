param(
    [Parameter(Mandatory = $true)] [string]$Source,
    [Parameter(Mandatory = $true)] [string]$Destination
)

Add-Type -AssemblyName System.Drawing

$bmp = [Drawing.Bitmap]::FromFile((Resolve-Path -LiteralPath $Source))
$width = $bmp.Width
$height = $bmp.Height
$visited = New-Object bool[] ($width * $height)
$queue = New-Object 'Collections.Generic.Queue[int]'
$dx = [int[]](-1, 1, 0, 0)
$dy = [int[]](0, 0, -1, 1)

function Test-Background([Drawing.Color]$Color) {
    $min = [Math]::Min([int]$Color.R, [Math]::Min([int]$Color.G, [int]$Color.B))
    $max = [Math]::Max([int]$Color.R, [Math]::Max([int]$Color.G, [int]$Color.B))
    return $min -ge 180 -and ($max - $min) -le 35
}

function Add-Seed([int]$X, [int]$Y) {
    $index = $Y * $width + $X
    if (-not $visited[$index] -and (Test-Background $bmp.GetPixel($X, $Y))) {
        $visited[$index] = $true
        $queue.Enqueue($index)
    }
}

for ($x = 0; $x -lt $width; $x++) {
    Add-Seed $x 0
    Add-Seed $x ($height - 1)
}
for ($y = 1; $y -lt ($height - 1); $y++) {
    Add-Seed 0 $y
    Add-Seed ($width - 1) $y
}

while ($queue.Count -gt 0) {
    $index = $queue.Dequeue()
    $x = $index % $width
    $y = [int]($index / $width)
    for ($k = 0; $k -lt 4; $k++) {
        $nextX = $x + $dx[$k]
        $nextY = $y + $dy[$k]
        if ($nextX -lt 0 -or $nextX -ge $width -or $nextY -lt 0 -or $nextY -ge $height) { continue }
        $nextIndex = $nextY * $width + $nextX
        if (-not $visited[$nextIndex] -and (Test-Background $bmp.GetPixel($nextX, $nextY))) {
            $visited[$nextIndex] = $true
            $queue.Enqueue($nextIndex)
        }
    }
}

$output = New-Object Drawing.Bitmap($width, $height, [Drawing.Imaging.PixelFormat]::Format32bppArgb)
for ($y = 0; $y -lt $height; $y++) {
    for ($x = 0; $x -lt $width; $x++) {
        $color = $bmp.GetPixel($x, $y)
        if ($visited[$y * $width + $x]) {
            $output.SetPixel($x, $y, [Drawing.Color]::FromArgb(0, $color.R, $color.G, $color.B))
        } else {
            $output.SetPixel($x, $y, $color)
        }
    }
}

$output.Save((Join-Path (Get-Location) $Destination), [Drawing.Imaging.ImageFormat]::Png)
$bmp.Dispose()
$output.Dispose()
