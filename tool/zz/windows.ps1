# TEMPORARY: runs the app at 150% on Windows and asks the window what it is made of.
New-Item -ItemType Directory -Force out,log | Out-Null
try { Set-DisplayResolution -Width 1920 -Height 1080 -Force } catch { "resolution: $_" }
Add-Type -AssemblyName System.Drawing,System.Windows.Forms
Add-Type @'
using System; using System.Runtime.InteropServices;
public class W { [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr h,int m,IntPtr w,IntPtr l);
[DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h,out R r);
[DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y);
[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
[DllImport("user32.dll")] public static extern void mouse_event(uint f,uint x,uint y,uint d,UIntPtr e);
public struct R { public int l,t,r,b; } }
'@
[W]::SetProcessDPIAware() | Out-Null
$exe=(Resolve-Path build/windows/x64/runner/Release/flutify.exe).Path
function Shot($n){ $b=[System.Windows.Forms.SystemInformation]::VirtualScreen; $i=New-Object System.Drawing.Bitmap $b.Width,$b.Height; $g=[System.Drawing.Graphics]::FromImage($i); $g.CopyFromScreen($b.X,$b.Y,0,0,$i.Size); $i.Save("$PWD/out/$n.jpg",[System.Drawing.Imaging.ImageFormat]::Jpeg) }
foreach($s in 1,1.5,0.8){
  $env:ZZ_APPEARANCE="{`"uiScale`":$s}"
  $p=Start-Process $exe -ArgumentList '--mock' -PassThru; Start-Sleep 16; $p.Refresh(); $h=$p.MainWindowHandle
  $r=New-Object W+R; [W]::GetWindowRect($h,[ref]$r)|Out-Null; "scale $s window $($r.l),$($r.t),$($r.r),$($r.b)"
  $line=''; $last=''
  for($x=$r.r-240;$x -lt $r.r;$x+=2){ $y=$r.t+[int](20*$s); $hit=[int][W]::SendMessage($h,0x84,[IntPtr]::Zero,[IntPtr](($y -shl 16) -bor ($x -band 0xffff))); if("$hit" -ne $last){ $line+=" $($r.r-$x):$hit"; $last="$hit" } }
  "hit from the right edge:$line"
  Shot "win-$s-home"
  # context menu in the library, at the pointer
  $mx=$r.l+[int](150*$s); $my=$r.t+[int](330*$s); [W]::SetCursorPos($mx,$my)|Out-Null; Start-Sleep 1
  [W]::mouse_event(8,0,0,0,[UIntPtr]::Zero); [W]::mouse_event(16,0,0,0,[UIntPtr]::Zero); Start-Sleep 2; "menu at $mx,$my"; Shot "win-$s-menu"
  # rest on the maximize button
  [W]::SetCursorPos($r.r-[int](69*$s),$r.t+[int](20*$s))|Out-Null; Start-Sleep 2; Shot "win-$s-max"
  Stop-Process -Id $p.Id -Force; Start-Sleep 2
}
bash tool/zz/log_images.sh out
