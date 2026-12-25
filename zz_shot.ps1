param($name)
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$b = [System.Windows.Forms.SystemInformation]::VirtualScreen
$i = New-Object Drawing.Bitmap $b.Width, $b.Height
$g = [Drawing.Graphics]::FromImage($i); $g.CopyFromScreen($b.Location, [Drawing.Point]::Empty, $b.Size)
$s = New-Object Drawing.Bitmap $i, 480, ([int](480 * $b.Height / $b.Width))
$s.Save("$PWD\shot-$name.png")
