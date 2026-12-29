@echo off
setlocal
set "RTC_COM=%~1"
powershell.exe -NoProfile -Command "$ErrorActionPreference='Stop'; try { $ports=[System.IO.Ports.SerialPort]::GetPortNames(); $port=$env:RTC_COM; if (-not $port) { if ($ports.Count -eq 1) { $port=$ports[0] } else { Write-Host ('Cong COM: ' + ($ports -join ', ')); $port=Read-Host 'Nhap COM cua Arty, vi du COM3' } }; if ($port -notmatch '^COM[0-9]+$') { throw 'Ten cong COM khong hop le' }; $serial=New-Object System.IO.Ports.SerialPort($port,115200,'None',8,'One'); $serial.Open(); try { Start-Sleep -Milliseconds 150; $t=Get-Date; $parts=@($t.ToString('ss'),$t.ToString('mm'),$t.ToString('HH'),(([int]$t.DayOfWeek)+1).ToString('00'),$t.ToString('dd'),$t.ToString('MM'),$t.ToString('yy')); $packet=New-Object byte[] 9; $packet[0]=0xA5; $sum=0; for ($i=0; $i -lt 7; $i++) { $b=[Convert]::ToByte($parts[$i],16); $packet[$i+1]=$b; $sum=$sum -bxor $b }; $packet[8]=[byte]$sum; $serial.Write($packet,0,$packet.Length); Start-Sleep -Milliseconds 200; Write-Host ('Da gui gio ' + $t.ToString('yyyy-MM-dd HH:mm:ss') + ' qua ' + $port + '. Kiem tra LCD.') } finally { $serial.Close(); $serial.Dispose() } } catch { Write-Host $_.Exception.Message; exit 1 }"
set "RTC_STATUS=%errorlevel%"
if "%~1"=="" pause
exit /b %RTC_STATUS%
endlocal
