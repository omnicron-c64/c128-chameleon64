# Tokenise a C64 BASIC V2 program and write it into the running core's RAM over USB.
#   . .\basload.ps1 ; Load-Basic @("10 PRINT 1", ...) ; Type-Keys "RUN`r"
# chacocmd.exe: set CHACOCMD to its full path, or have it on the PATH
$script:C = if ($env:CHACOCMD) { $env:CHACOCMD } else { "chacocmd.exe" }
$script:Tmp = Join-Path $PSScriptRoot "basload.bin"

$script:Tokens = [ordered]@{
	"END"=0x80;"FOR"=0x81;"NEXT"=0x82;"DATA"=0x83;"INPUT#"=0x84;"INPUT"=0x85;"DIM"=0x86;"READ"=0x87;
	"LET"=0x88;"GOTO"=0x89;"RUN"=0x8A;"IF"=0x8B;"RESTORE"=0x8C;"GOSUB"=0x8D;"RETURN"=0x8E;"REM"=0x8F;
	"STOP"=0x90;"ON"=0x91;"WAIT"=0x92;"LOAD"=0x93;"SAVE"=0x94;"VERIFY"=0x95;"DEF"=0x96;"POKE"=0x97;
	"PRINT#"=0x98;"PRINT"=0x99;"CONT"=0x9A;"LIST"=0x9B;"CLR"=0x9C;"CMD"=0x9D;"SYS"=0x9E;"OPEN"=0x9F;
	"CLOSE"=0xA0;"GET"=0xA1;"NEW"=0xA2;"TAB("=0xA3;"TO"=0xA4;"FN"=0xA5;"SPC("=0xA6;"THEN"=0xA7;
	"NOT"=0xA8;"STEP"=0xA9;"+"=0xAA;"-"=0xAB;"*"=0xAC;"/"=0xAD;"^"=0xAE;"AND"=0xAF;"OR"=0xB0;
	">"=0xB1;"="=0xB2;"<"=0xB3;"SGN"=0xB4;"INT"=0xB5;"ABS"=0xB6;"USR"=0xB7;"FRE"=0xB8;"POS"=0xB9;
	"SQR"=0xBA;"RND"=0xBB;"LOG"=0xBC;"EXP"=0xBD;"COS"=0xBE;"SIN"=0xBF;"TAN"=0xC0;"ATN"=0xC1;
	"PEEK"=0xC2;"LEN"=0xC3;"STR$"=0xC4;"VAL"=0xC5;"ASC"=0xC6;"CHR$"=0xC7;"LEFT$"=0xC8;"RIGHT$"=0xC9;
	"MID$"=0xCA;"GO"=0xCB
}

function ConvertTo-BasicLine([string]$text) {
	if ($text -notmatch '^\s*(\d+)\s*(.*)$') { throw "no line number: $text" }
	$num = [int]$Matches[1]; $s = $Matches[2]
	$out = New-Object System.Collections.Generic.List[byte]
	$i = 0; $quote = $false; $rem = $false
	while ($i -lt $s.Length) {
		$ch = $s[$i]
		if ($quote -or $rem) {
			if ($ch -eq '"') { $quote = -not $quote }
			$out.Add([byte][char]$ch); $i++; continue
		}
		if ($ch -eq '"') { $quote = $true; $out.Add(0x22); $i++; continue }
		$hit = $null
		foreach ($k in $script:Tokens.Keys) {
			if ($i + $k.Length -le $s.Length -and $s.Substring($i, $k.Length).ToUpper() -eq $k) { $hit = $k; break }
		}
		if ($hit) {
			$out.Add([byte]$script:Tokens[$hit]); $i += $hit.Length
			if ($hit -eq "REM") { $rem = $true }
		} elseif ($ch -ne ' ') {
			$out.Add([byte][char]([string]$ch).ToUpper()); $i++
		} else { $i++ }
	}
	return @{ Num = $num; Bytes = $out.ToArray() }
}

function Write-C64([int]$addr, [byte[]]$bytes) {
	[IO.File]::WriteAllBytes($script:Tmp, $bytes)
	& $script:C --addr $addr --writemem $script:Tmp 2>&1 | Out-Null
}

function Load-Basic([string[]]$lines) {
	$addr = 0x0801
	$img = New-Object System.Collections.Generic.List[byte]
	foreach ($l in $lines) {
		$t = ConvertTo-BasicLine $l
		$next = $addr + 4 + $t.Bytes.Length + 1
		$img.Add([byte]($next -band 0xFF)); $img.Add([byte]($next -shr 8))
		$img.Add([byte]($t.Num -band 0xFF)); $img.Add([byte]($t.Num -shr 8))
		$img.AddRange($t.Bytes); $img.Add(0)
		$addr = $next
	}
	$img.Add(0); $img.Add(0)
	$end = 0x0801 + $img.Count
	Write-C64 0x0801 $img.ToArray()
	# VARTAB, ARYTAB, STREND = end of program
	$lo = [byte]($end -band 0xFF); $hi = [byte]($end -shr 8)
	Write-C64 0x002D @($lo, $hi, $lo, $hi, $lo, $hi)
	return "{0} bytes, end `${1:X4}" -f $img.Count, $end
}

function Type-Keys([string]$keys) {
	$b = [byte[]]($keys.ToCharArray() | % { [byte][char]$_ })
	Write-C64 0x0277 $b
	Write-C64 0x00C6 @([byte]$b.Length)
}
