# Real-C64-bus access through the c64cart USB debug window.
#   . .\bus.ps1 ; BusWrite 0xD418 0x0F ; BusRead 0xDC01 ; Trace
# chacocmd.exe: set CHACOCMD to its full path, or have it on the PATH
$script:C = if ($env:CHACOCMD) { $env:CHACOCMD } else { "chacocmd.exe" }
$script:Tmp = Join-Path $PSScriptRoot "busop.bin"

function Write-Dbg([int]$off, [byte[]]$bytes) {
	[IO.File]::WriteAllBytes($script:Tmp, $bytes)
	& $script:C --addr (0x40000000 + $off) --writemem $script:Tmp 2>&1 | Out-Null
}
function Read-Dbg([int]$off, [int]$len) {
	$f = $script:Tmp + ".rd"
	& $script:C --addr (0x40000000 + $off) --len $len --readmem $f 2>&1 | Out-Null
	return [IO.File]::ReadAllBytes($f)
}
function BusWrite([int]$a, [int]$d) { Write-Dbg 0x14 @([byte]($a -band 0xFF), [byte]($a -shr 8), [byte]$d, 1) }
function BusRead([int]$a) {
	Write-Dbg 0x14 @([byte]($a -band 0xFF), [byte]($a -shr 8), 0, 0)
	$r = Read-Dbg 0x3B 2
	return $r[0]
}
function Trace([int]$n = 16) {
	$idx = (Read-Dbg 0x3A 1)[0]
	$all = Read-Dbg 0x400 1024
	$out = @()
	for ($i = $n; $i -ge 1; $i--) {
		$e = ($idx - $i + 256) % 256
		$b = $all[($e * 4)..($e * 4 + 3)]
		$fl = $b[3]
		$kind = if ($fl -band 0x40) { "scan" } elseif ($fl -band 0x20) { "usb" } elseif ($fl -band 0x10) { "dma" } else { "cpu" }
		$rw = if ($fl -band 0x80) { "W" } else { "R" }
		$out += "{0} {1} `${2:X2}{3:X2} {4:X2}" -f $kind, $rw, $b[0], $b[1], $b[2]
	}
	return $out
}
