Add-Type -AssemblyName System.Drawing
$bmp = New-Object Drawing.Bitmap 32,32
$g = [Drawing.Graphics]::FromImage($bmp)
$g.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::AntiAlias
$g.Clear([Drawing.Color]::Transparent)
$shield = New-Object Drawing.Drawing2D.GraphicsPath
$pts = [Drawing.Point[]]@(
  (New-Object Drawing.Point(16,2)),
  (New-Object Drawing.Point(28,7)),
  (New-Object Drawing.Point(27,17)),
  (New-Object Drawing.Point(22,25)),
  (New-Object Drawing.Point(16,30)),
  (New-Object Drawing.Point(10,25)),
  (New-Object Drawing.Point(5,17)),
  (New-Object Drawing.Point(4,7))
)
$shield.AddPolygon($pts)
$g.FillPath([Drawing.Brushes]::White,$shield)
$g.DrawPath((New-Object Drawing.Pen([Drawing.Color]::Black,2)),$shield)
$f = New-Object Drawing.Font('Arial',13,[Drawing.FontStyle]::Bold)
$g.DrawString('G',$f,[Drawing.Brushes]::Black,10,8)
$g.Dispose()
$h = $bmp.GetHicon()
$ico = [Drawing.Icon]::FromHandle($h)
$fs = New-Object IO.FileStream((Join-Path $PSScriptRoot 'lazylogout.ico'),[IO.FileMode]::Create)
$ico.Save($fs)
$fs.Close()
$ico.Dispose()
$bmp.Dispose()
Write-Host 'Created lazylogout.ico'

