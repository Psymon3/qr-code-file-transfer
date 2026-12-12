<#
.SYNOPSIS
    Converts any file into a series of QR codes (PNG, animated GIF, HTML slideshow).

.DESCRIPTION
    A password is always requested: the file is placed in a ZIP archive encrypted with
    AES-256 (WinZip AE-2 format, opens with 7-Zip, WinRAR, ZArchiver...), built in memory.
    The file is therefore never written in clear text, and the QR codes only contain encrypted data.
    The archive is then split into packets, and each packet is encoded in a QR code.
    Each QR code carries a readable header:

        QRF1:<ID>:<INDEX>:<TOTAL>:<CRC32>:<BASE45_DATA>

    - Packet 0 is the manifest (name, size and SHA-256 of the encrypted archive).
    - Packets 1..TOTAL-1 are the data chunks, in order.
    Packets can be read in any order: you only need to have all of them.
    The full format is described in FORMAT.md.

    100 % PowerShell / built-in .NET: no module, no DLL, no network call.
    The QR encoder (Reed-Solomon, placement, masks, versions 1 to 40), the PNG writer and
    the animated GIF writer (LZW) are implemented in this script.
    Compatible with Windows PowerShell 5.1 and PowerShell 7+.

.PARAMETER Path
    File to convert.

.PARAMETER OutputDirectory
    Output folder. Default: <script folder>\QR_Output\<file name>_<ID>.

.PARAMETER ChunkSize
    Number of data bytes per QR code (default 500). Smaller = less dense QR codes,
    easier to read on screen, but more of them.

.PARAMETER ErrorCorrection
    QR error correction level: L (7 %), M (15 %, default), Q (25 %), H (30 %).

.PARAMETER Version
    Forces the QR version (1 to 40). 0 (default) = the smallest version that fits.
    All QR codes in a series have the same version.

.PARAMETER ModuleSize
    Size of a module (black/white square) in pixels for the PNGs and the HTML (default 8).

.PARAMETER GifModuleSize
    Size of a module in pixels for the animated GIF (default 4, the GIF takes longer to produce).

.PARAMETER Border
    White margin around the QR code, in modules (default 4, the value recommended by the standard).

.PARAMETER Format
    Outputs to produce: Png, Gif, Html (default: all three).

.PARAMETER FrameDelayMs
    How long each QR code is shown in the GIF and the HTML slideshow (default 800 ms).

.PARAMETER Password
    Optional, for automated use: password as a SecureString.
    Without this parameter, it is prompted for on the keyboard (masked and confirmed input).

.EXAMPLE
    .\ConvertTo-QRCodes.ps1 -Path .\secret.txt
    Asks for a password and transfers archive-secret.zip (which contains secret.txt), an AES-256 encrypted archive.

.EXAMPLE
    .\ConvertTo-QRCodes.ps1 -Path C:\temp\photo.jpg -ChunkSize 300 -ErrorCorrection Q -Format Html
#>
#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [string]$Path,

    [string]$OutputDirectory,

    [ValidateRange(1, 2900)]
    [int]$ChunkSize = 500,

    [ValidateSet('L', 'M', 'Q', 'H')]
    [string]$ErrorCorrection = 'M',

    [ValidateRange(0, 40)]
    [int]$Version = 0,

    [ValidateRange(1, 64)]
    [int]$ModuleSize = 8,

    [ValidateRange(1, 64)]
    [int]$GifModuleSize = 4,

    [ValidateRange(0, 32)]
    [int]$Border = 4,

    [ValidateSet('Png', 'Gif', 'Html')]
    [string[]]$Format = @('Png', 'Gif', 'Html'),

    [ValidateRange(20, 60000)]
    [int]$FrameDelayMs = 800,

    [System.Security.SecureString]$Password
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# =====================================================================================
#  QR standard tables (ISO/IEC 18004)
# =====================================================================================

# Error correction bytes per block, indexed [level][version] (levels L, M, Q, H).
$script:EccCodewordsPerBlock = @(
    @(-1,  7, 10, 15, 20, 26, 18, 20, 24, 30, 18, 20, 24, 26, 30, 22, 24, 28, 30, 28, 28, 28, 28, 30, 30, 26, 28, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30),
    @(-1, 10, 16, 26, 18, 24, 16, 18, 22, 22, 26, 30, 22, 22, 24, 24, 28, 28, 26, 26, 26, 26, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28),
    @(-1, 13, 22, 18, 26, 18, 24, 18, 22, 20, 24, 28, 26, 24, 20, 30, 24, 28, 28, 26, 30, 28, 30, 30, 30, 30, 28, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30),
    @(-1, 17, 28, 22, 16, 22, 28, 26, 26, 24, 28, 24, 28, 22, 24, 24, 30, 28, 28, 26, 28, 30, 24, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30)
)

# Number of error correction blocks, indexed [level][version].
$script:NumEccBlocks = @(
    @(-1, 1, 1, 1, 1, 1, 2, 2, 2, 2, 4, 4, 4, 4, 4, 6, 6, 6, 6, 7, 8, 8, 9, 9, 10, 12, 12, 12, 13, 14, 15, 16, 17, 18, 19, 19, 20, 21, 22, 24, 25),
    @(-1, 1, 1, 1, 2, 2, 4, 4, 4, 5, 5, 5, 8, 9, 9, 10, 10, 11, 13, 14, 16, 17, 17, 18, 20, 21, 23, 25, 26, 28, 29, 31, 33, 35, 37, 38, 40, 43, 45, 47, 49),
    @(-1, 1, 1, 2, 2, 4, 4, 6, 6, 8, 8, 8, 10, 12, 16, 12, 17, 16, 18, 21, 20, 23, 23, 25, 27, 29, 34, 34, 35, 38, 40, 43, 45, 48, 51, 53, 56, 59, 62, 65, 68),
    @(-1, 1, 1, 2, 4, 4, 4, 5, 6, 8, 8, 11, 11, 16, 16, 18, 16, 19, 21, 25, 25, 25, 34, 30, 32, 35, 37, 40, 42, 45, 48, 51, 54, 57, 60, 63, 66, 70, 74, 77, 81)
)

$script:EclIndex      = @{ L = 0; M = 1; Q = 2; H = 3 }
$script:EclFormatBits = @(1, 0, 3, 2)

# Character set of the QR alphanumeric mode (= Base45 alphabet, RFC 9285).
$script:AlnumChars = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ $%*+-./:'

# Modules: 48 = '0' = light, 49 = '1' = dark (ASCII codes, handy for the penalty computation).
$script:LIGHT = [byte]48
$script:DARK  = [byte]49

# =====================================================================================
#  Galois field GF(256), polynomial 0x11D
# =====================================================================================

$script:GfExp = New-Object 'int[]' 512
$script:GfLog = New-Object 'int[]' 256
$x = 1
for ($i = 0; $i -lt 255; $i++) {
    $script:GfExp[$i] = $x
    $script:GfLog[$x] = $i
    $x = $x -shl 1
    if ($x -band 0x100) { $x = $x -bxor 0x11D }
}
for ($i = 255; $i -lt 512; $i++) { $script:GfExp[$i] = $script:GfExp[$i - 255] }

function Get-GfMul([int]$A, [int]$B) {
    if ($A -eq 0 -or $B -eq 0) { return 0 }
    return $script:GfExp[$script:GfLog[$A] + $script:GfLog[$B]]
}

$script:RsDivisorCache = @{}
function Get-RsDivisor([int]$Degree) {
    if ($script:RsDivisorCache.ContainsKey($Degree)) { return ,$script:RsDivisorCache[$Degree] }
    $r = New-Object 'int[]' $Degree
    $r[$Degree - 1] = 1
    $root = 1
    for ($i = 0; $i -lt $Degree; $i++) {
        for ($j = 0; $j -lt $Degree; $j++) {
            $r[$j] = Get-GfMul $r[$j] $root
            if ($j + 1 -lt $Degree) { $r[$j] = $r[$j] -bxor $r[$j + 1] }
        }
        $root = Get-GfMul $root 2
    }
    $script:RsDivisorCache[$Degree] = $r
    return ,$r
}

function Get-RsRemainder([int[]]$Data, [int[]]$Divisor) {
    $deg = $Divisor.Length
    $res = New-Object 'int[]' $deg
    $divLog = New-Object 'int[]' $deg
    for ($i = 0; $i -lt $deg; $i++) { $divLog[$i] = $script:GfLog[$Divisor[$i]] }
    $exp = $script:GfExp
    foreach ($b in $Data) {
        $f = $b -bxor $res[0]
        [Array]::Copy($res, 1, $res, 0, $deg - 1)
        $res[$deg - 1] = 0
        if ($f -ne 0) {
            $lf = $script:GfLog[$f]
            for ($i = 0; $i -lt $deg; $i++) {
                if ($Divisor[$i] -ne 0) { $res[$i] = $res[$i] -bxor $exp[$divLog[$i] + $lf] }
            }
        }
    }
    return ,$res
}

# =====================================================================================
#  Capacities
# =====================================================================================

function Get-RawDataModules([int]$Ver) {
    $r = (16 * $Ver + 128) * $Ver + 64
    if ($Ver -ge 2) {
        $na = [int][Math]::Floor($Ver / 7) + 2
        $r -= (25 * $na - 10) * $na - 55
        if ($Ver -ge 7) { $r -= 36 }
    }
    return [int]$r
}

function Get-NumDataCodewords([int]$Ver, [int]$Ecl) {
    return [int]([Math]::Floor((Get-RawDataModules $Ver) / 8) -
        $script:EccCodewordsPerBlock[$Ecl][$Ver] * $script:NumEccBlocks[$Ecl][$Ver])
}

function Get-CharCountBits([int]$Ver) {
    if ($Ver -le 9) { return 9 } elseif ($Ver -le 26) { return 11 } else { return 13 }
}

function Get-AlnumBitLength([int]$Length, [int]$Ver) {
    return 4 + (Get-CharCountBits $Ver) + 11 * [int][Math]::Floor($Length / 2) + 6 * ($Length % 2)
}

# =====================================================================================
#  Data encoding (alphanumeric mode) + error correction
# =====================================================================================

function Add-Bits([System.Collections.Generic.List[byte]]$Bits, [int]$Value, [int]$Count) {
    for ($i = $Count - 1; $i -ge 0; $i--) { $Bits.Add([byte](($Value -shr $i) -band 1)) }
}

function Get-QrDataCodewords([string]$Text, [int]$Ver, [int]$Ecl) {
    $bits = New-Object 'System.Collections.Generic.List[byte]'
    Add-Bits $bits 2 4                                   # alphanumeric mode 0010
    Add-Bits $bits $Text.Length (Get-CharCountBits $Ver)
    $i = 0
    while ($i -lt $Text.Length) {
        $a = $script:AlnumChars.IndexOf($Text[$i])
        if ($a -lt 0) { throw "Not a QR alphanumeric character: '$($Text[$i])'" }
        if ($i + 1 -lt $Text.Length) {
            $b = $script:AlnumChars.IndexOf($Text[$i + 1])
            if ($b -lt 0) { throw "Not a QR alphanumeric character: '$($Text[$i + 1])'" }
            Add-Bits $bits (45 * $a + $b) 11
            $i += 2
        }
        else {
            Add-Bits $bits $a 6
            $i++
        }
    }
    $numCw = Get-NumDataCodewords $Ver $Ecl
    $capBits = $numCw * 8
    if ($bits.Count -gt $capBits) { throw "Data too long for version $Ver." }
    $term = [Math]::Min(4, $capBits - $bits.Count)
    for ($i = 0; $i -lt $term; $i++) { $bits.Add(0) }
    while ($bits.Count % 8 -ne 0) { $bits.Add(0) }

    $cw = New-Object 'int[]' $numCw
    $n = $bits.Count / 8
    for ($i = 0; $i -lt $n; $i++) {
        $v = 0
        for ($j = 0; $j -lt 8; $j++) { $v = ($v -shl 1) -bor $bits[$i * 8 + $j] }
        $cw[$i] = $v
    }
    $pad = 0xEC
    for ($i = $n; $i -lt $numCw; $i++) {
        $cw[$i] = $pad
        if ($pad -eq 0xEC) { $pad = 0x11 } else { $pad = 0xEC }
    }
    return ,$cw
}

function Add-EccAndInterleave([int[]]$Data, [int]$Ver, [int]$Ecl) {
    $numBlocks = $script:NumEccBlocks[$Ecl][$Ver]
    $eccLen    = $script:EccCodewordsPerBlock[$Ecl][$Ver]
    $rawCw     = [int][Math]::Floor((Get-RawDataModules $Ver) / 8)
    $numShort  = $numBlocks - ($rawCw % $numBlocks)
    $shortLen  = [int][Math]::Floor($rawCw / $numBlocks)
    $div = Get-RsDivisor $eccLen

    $blocks = New-Object 'System.Collections.Generic.List[int[]]'
    $k = 0
    for ($i = 0; $i -lt $numBlocks; $i++) {
        $datLen = $shortLen - $eccLen
        if ($i -ge $numShort) { $datLen++ }
        $dat = New-Object 'int[]' $datLen
        [Array]::Copy($Data, $k, $dat, 0, $datLen)
        $k += $datLen
        $ecc = Get-RsRemainder $dat $div
        $blk = New-Object 'int[]' ($shortLen + 1)
        [Array]::Copy($dat, 0, $blk, 0, $datLen)
        $eccStart = $datLen
        if ($i -lt $numShort) { $eccStart = $datLen + 1 }   # empty slot in the short blocks
        [Array]::Copy($ecc, 0, $blk, $eccStart, $eccLen)
        $blocks.Add($blk)
    }

    $result = New-Object 'int[]' $rawCw
    $p = 0
    for ($i = 0; $i -le $shortLen; $i++) {
        for ($j = 0; $j -lt $numBlocks; $j++) {
            if ($i -ne ($shortLen - $eccLen) -or $j -ge $numShort) {
                $result[$p] = $blocks[$j][$i]
                $p++
            }
        }
    }
    return ,$result
}

# =====================================================================================
#  Template for a version: fixed patterns, placement order, masks (computed once)
# =====================================================================================

function Get-AlignmentPositions([int]$Ver) {
    if ($Ver -eq 1) { return ,@() }
    $na = [int][Math]::Floor($Ver / 7) + 2
    if ($Ver -eq 32) { $step = 26 }
    else { $step = [int][Math]::Ceiling(($Ver * 4 + 4) / ($na * 2 - 2)) * 2 }
    $size = $Ver * 4 + 17
    $res = New-Object 'System.Collections.Generic.List[int]'
    $res.Add(6)
    $pos = $size - 7
    while ($res.Count -lt $na) {
        $res.Insert(1, $pos)
        $pos -= $step
    }
    return ,$res.ToArray()
}

function New-QrTemplate([int]$Ver) {
    $n = $Ver * 4 + 17
    $m = New-Object 'byte[]' ($n * $n)
    for ($i = 0; $i -lt $m.Length; $i++) { $m[$i] = $script:LIGHT }
    $f = New-Object 'bool[]' ($n * $n)

    function SetFn([int]$X, [int]$Y, [bool]$Dark) {
        $idx = $Y * $n + $X
        if ($Dark) { $m[$idx] = $script:DARK } else { $m[$idx] = $script:LIGHT }
        $f[$idx] = $true
    }

    # Timing patterns
    for ($i = 0; $i -lt $n; $i++) {
        SetFn 6 $i ($i % 2 -eq 0)
        SetFn $i 6 ($i % 2 -eq 0)
    }
    # Finder patterns (3 corners) + separators
    foreach ($c in @(@(3, 3), @(($n - 4), 3), @(3, ($n - 4)))) {
        for ($dy = -4; $dy -le 4; $dy++) {
            for ($dx = -4; $dx -le 4; $dx++) {
                $dist = [Math]::Max([Math]::Abs($dx), [Math]::Abs($dy))
                $xx = $c[0] + $dx; $yy = $c[1] + $dy
                if ($xx -ge 0 -and $xx -lt $n -and $yy -ge 0 -and $yy -lt $n) {
                    SetFn $xx $yy ($dist -ne 2 -and $dist -ne 4)
                }
            }
        }
    }
    # Alignment patterns
    $ap = Get-AlignmentPositions $Ver
    $na = $ap.Length
    for ($i = 0; $i -lt $na; $i++) {
        for ($j = 0; $j -lt $na; $j++) {
            if (($i -eq 0 -and $j -eq 0) -or ($i -eq 0 -and $j -eq $na - 1) -or ($i -eq $na - 1 -and $j -eq 0)) { continue }
            for ($dy = -2; $dy -le 2; $dy++) {
                for ($dx = -2; $dx -le 2; $dx++) {
                    SetFn ($ap[$i] + $dx) ($ap[$j] + $dy) ([Math]::Max([Math]::Abs($dx), [Math]::Abs($dy)) -ne 1)
                }
            }
        }
    }
    # Format information positions (2 copies of 15 bits)
    $fmt1 = New-Object 'int[]' 15
    $fmt2 = New-Object 'int[]' 15
    for ($i = 0; $i -le 5; $i++) { $fmt1[$i] = $i * $n + 8 }
    $fmt1[6] = 7 * $n + 8
    $fmt1[7] = 8 * $n + 8
    $fmt1[8] = 8 * $n + 7
    for ($i = 9; $i -lt 15; $i++) { $fmt1[$i] = 8 * $n + (14 - $i) }
    for ($i = 0; $i -lt 8; $i++) { $fmt2[$i] = 8 * $n + ($n - 1 - $i) }
    for ($i = 8; $i -lt 15; $i++) { $fmt2[$i] = ($n - 15 + $i) * $n + 8 }
    foreach ($idx in ($fmt1 + $fmt2)) { $f[$idx] = $true; $m[$idx] = $script:LIGHT }
    SetFn 8 ($n - 8) $true                                   # mandatory dark module

    # Version information (versions >= 7)
    if ($Ver -ge 7) {
        $rem = $Ver
        for ($i = 0; $i -lt 12; $i++) { $rem = ($rem -shl 1) -bxor (($rem -shr 11) * 0x1F25) }
        $vbits = ($Ver -shl 12) -bor $rem
        for ($i = 0; $i -lt 18; $i++) {
            $bit = (($vbits -shr $i) -band 1) -ne 0
            $a = $n - 11 + ($i % 3)
            $b = [int][Math]::Floor($i / 3)
            SetFn $a $b $bit
            SetFn $b $a $bit
        }
    }

    # Bit placement order (zigzag in 2-wide columns, bottom to top then top to bottom)
    $positions = New-Object 'System.Collections.Generic.List[int]'
    for ($right = $n - 1; $right -ge 1; $right -= 2) {
        if ($right -eq 6) { $right = 5 }
        $upward = (($right + 1) -band 2) -eq 0
        for ($vert = 0; $vert -lt $n; $vert++) {
            if ($upward) { $y = $n - 1 - $vert } else { $y = $vert }
            for ($j = 0; $j -lt 2; $j++) {
                $idx = $y * $n + ($right - $j)
                if (-not $f[$idx]) { $positions.Add($idx) }
            }
        }
    }

    # Modules to invert for each of the 8 masks
    $flips = New-Object 'object[]' 8
    for ($k = 0; $k -lt 8; $k++) {
        $lst = New-Object 'System.Collections.Generic.List[int]'
        for ($y = 0; $y -lt $n; $y++) {
            for ($x = 0; $x -lt $n; $x++) {
                $idx = $y * $n + $x
                if ($f[$idx]) { continue }
                switch ($k) {
                    0 { $inv = (($x + $y) % 2) -eq 0 }
                    1 { $inv = ($y % 2) -eq 0 }
                    2 { $inv = ($x % 3) -eq 0 }
                    3 { $inv = (($x + $y) % 3) -eq 0 }
                    4 { $inv = (([Math]::Floor($x / 3) + [Math]::Floor($y / 2)) % 2) -eq 0 }
                    5 { $inv = (($x * $y % 2) + ($x * $y % 3)) -eq 0 }
                    6 { $inv = ((($x * $y % 2) + ($x * $y % 3)) % 2) -eq 0 }
                    7 { $inv = (((($x + $y) % 2) + ($x * $y % 3)) % 2) -eq 0 }
                }
                if ($inv) { $lst.Add($idx) }
            }
        }
        $flips[$k] = $lst.ToArray()
    }

    return @{
        Version   = $Ver
        Size      = $n
        Modules   = $m
        Positions = $positions.ToArray()
        Flips     = $flips
        Fmt1      = $fmt1
        Fmt2      = $fmt2
    }
}

function Get-FormatBits([int]$Ecl, [int]$Mask) {
    $data = ($script:EclFormatBits[$Ecl] -shl 3) -bor $Mask
    $rem = $data
    for ($i = 0; $i -lt 10; $i++) { $rem = ($rem -shl 1) -bxor (($rem -shr 9) * 0x537) }
    return ((($data -shl 10) -bor $rem) -bxor 0x5412)
}

function Set-FormatInfo([byte[]]$M, $Tpl, [int]$Ecl, [int]$Mask) {
    $bits = Get-FormatBits $Ecl $Mask
    for ($i = 0; $i -lt 15; $i++) {
        if (($bits -shr $i) -band 1) { $v = $script:DARK } else { $v = $script:LIGHT }
        $M[$Tpl.Fmt1[$i]] = $v
        $M[$Tpl.Fmt2[$i]] = $v
    }
}

# =====================================================================================
#  Mask selection: penalty computation (rules 1 to 4 of the standard)
# =====================================================================================

$script:ReRuns   = New-Object 'System.Text.RegularExpressions.Regex' '0{5,}|1{5,}', 'Compiled'
$script:ReBlocks = New-Object 'System.Text.RegularExpressions.Regex' '(?=(00|11))', 'Compiled'
$script:ReFinder = New-Object 'System.Text.RegularExpressions.Regex' '(?=(10111010000|00001011101))', 'Compiled'

function Get-QrPenalty([byte[]]$M, [int]$N) {
    $ascii = [System.Text.Encoding]::ASCII
    $t  = New-Object 'byte[]' ($N * $N)
    $vp = New-Object 'byte[]' (($N - 1) * ($N + 1))
    for ($y = 0; $y -lt $N; $y++) {
        $r = $y * $N
        if ($y -lt $N - 1) {
            $o = $y * ($N + 1); $r2 = $r + $N
            for ($x = 0; $x -lt $N; $x++) {
                $a = $M[$r + $x]
                $t[$x * $N + $y] = $a
                if ($a -eq $M[$r2 + $x]) { $vp[$o + $x] = $a } else { $vp[$o + $x] = 50 }
            }
            $vp[$o + $N] = 50
        }
        else {
            for ($x = 0; $x -lt $N; $x++) { $t[$x * $N + $y] = $M[$r + $x] }
        }
    }
    $rows = New-Object 'string[]' $N
    $cols = New-Object 'string[]' $N
    for ($i = 0; $i -lt $N; $i++) {
        $rows[$i] = $ascii.GetString($M, $i * $N, $N)
        $cols[$i] = $ascii.GetString($t, $i * $N, $N)
    }
    $rs = [string]::Join('2', $rows)
    $cs = [string]::Join('2', $cols)
    $score = 0
    # Rule 1: runs of 5+ modules of the same color
    foreach ($mt in $script:ReRuns.Matches($rs)) { $score += $mt.Length - 2 }
    foreach ($mt in $script:ReRuns.Matches($cs)) { $score += $mt.Length - 2 }
    # Rule 2: 2x2 blocks of the same color
    $score += 3 * $script:ReBlocks.Matches($ascii.GetString($vp)).Count
    # Rule 3: finder-like patterns (1:1:3:1:1 + 4 light), edge = light
    $r3 = '0000' + [string]::Join('000020000', $rows) + '0000'
    $c3 = '0000' + [string]::Join('000020000', $cols) + '0000'
    $score += 40 * ($script:ReFinder.Matches($r3).Count + $script:ReFinder.Matches($c3).Count)
    # Rule 4: light/dark balance
    $total = $N * $N
    $dark = $rs.Length - $rs.Replace('1', '').Length
    $k = [int][Math]::Ceiling([Math]::Abs($dark * 20 - $total * 10) / $total) - 1
    if ($k -gt 0) { $score += 10 * $k }
    return $score
}

# =====================================================================================
#  Building a complete QR code
# =====================================================================================

function New-QrMatrix([string]$Text, $Tpl, [int]$Ecl) {
    $ver = $Tpl.Version
    $n = $Tpl.Size
    $data = Get-QrDataCodewords $Text $ver $Ecl
    $all = Add-EccAndInterleave $data $ver $Ecl

    $m = $Tpl.Modules.Clone()
    $pos = $Tpl.Positions
    $nb = $all.Length * 8
    for ($i = 0; $i -lt $nb; $i++) {
        if (($all[$i -shr 3] -shr (7 - ($i -band 7))) -band 1) { $m[$pos[$i]] = $script:DARK }
    }

    $best = 0; $bestScore = [int]::MaxValue
    for ($k = 0; $k -lt 8; $k++) {
        $fl = $Tpl.Flips[$k]
        foreach ($i in $fl) { $m[$i] = $m[$i] -bxor 1 }
        Set-FormatInfo $m $Tpl $Ecl $k
        $s = Get-QrPenalty $m $n
        if ($s -lt $bestScore) { $bestScore = $s; $best = $k }
        foreach ($i in $fl) { $m[$i] = $m[$i] -bxor 1 }
    }
    foreach ($i in $Tpl.Flips[$best]) { $m[$i] = $m[$i] -bxor 1 }
    Set-FormatInfo $m $Tpl $Ecl $best
    return ,$m
}

# =====================================================================================
#  Utilities: CRC-32, Adler-32, Base45
# =====================================================================================

$script:CrcTable = New-Object 'long[]' 256
for ($i = 0; $i -lt 256; $i++) {
    [long]$c = $i
    for ($j = 0; $j -lt 8; $j++) {
        if ($c -band 1) { $c = 3988292384 -bxor ($c -shr 1) } else { $c = $c -shr 1 }
    }
    $script:CrcTable[$i] = $c
}

function Get-Crc32([byte[]]$Bytes, [int]$Offset = 0, [int]$Count = -1) {
    if ($Count -lt 0) { $Count = $Bytes.Length - $Offset }
    [long]$c = 4294967295
    $tbl = $script:CrcTable
    $end = $Offset + $Count
    for ($i = $Offset; $i -lt $end; $i++) {
        $c = $tbl[($c -bxor $Bytes[$i]) -band 255] -bxor ($c -shr 8)
    }
    return ($c -bxor 4294967295)
}

function Get-Adler32([byte[]]$Bytes) {
    [long]$a = 1; [long]$b = 0; $cnt = 0
    foreach ($x in $Bytes) {
        $a += $x; $b += $a
        if (++$cnt -eq 5552) { $a %= 65521; $b %= 65521; $cnt = 0 }
    }
    $a %= 65521; $b %= 65521
    return ($b * 65536 + $a)
}

function ConvertTo-Base45([byte[]]$Bytes, [int]$Offset, [int]$Count) {
    $chars = $script:AlnumChars
    $sb = New-Object System.Text.StringBuilder ([int]($Count * 3 / 2) + 3)
    $end = $Offset + $Count
    $i = $Offset
    while ($i + 1 -lt $end) {
        $v = [int]$Bytes[$i] * 256 + $Bytes[$i + 1]
        $c = $v % 45; $v = ($v - $c) / 45
        $d = $v % 45; $e = ($v - $d) / 45
        [void]$sb.Append($chars[[int]$c]).Append($chars[[int]$d]).Append($chars[[int]$e])
        $i += 2
    }
    if ($i -lt $end) {
        $v = [int]$Bytes[$i]
        $c = $v % 45
        [void]$sb.Append($chars[[int]$c]).Append($chars[[int](($v - $c) / 45)])
    }
    return $sb.ToString()
}

function Write-UInt32BE([System.IO.Stream]$S, [long]$V) {
    $S.WriteByte([byte](($V -shr 24) -band 255))
    $S.WriteByte([byte](($V -shr 16) -band 255))
    $S.WriteByte([byte](($V -shr 8) -band 255))
    $S.WriteByte([byte]($V -band 255))
}

function Write-UInt16LE([System.IO.Stream]$S, [int]$V) {
    $S.WriteByte([byte]($V -band 255))
    $S.WriteByte([byte](($V -shr 8) -band 255))
}

# =====================================================================================
#  PNG writer (1-bit grayscale, zlib via the DeflateStream built into .NET)
# =====================================================================================

function Add-PngChunk([System.IO.Stream]$S, [string]$Type, [byte[]]$Data) {
    $typeBytes = [System.Text.Encoding]::ASCII.GetBytes($Type)
    Write-UInt32BE $S $Data.Length
    $buf = New-Object 'byte[]' (4 + $Data.Length)
    [Array]::Copy($typeBytes, 0, $buf, 0, 4)
    [Array]::Copy($Data, 0, $buf, 4, $Data.Length)
    $S.Write($buf, 0, $buf.Length)
    Write-UInt32BE $S (Get-Crc32 $buf)
}

function ConvertTo-QrPng([byte[]]$M, [int]$N, [int]$Scale, [int]$Border) {
    $modules = $N + 2 * $Border
    $dim = $modules * $Scale
    $rowBytes = [int][Math]::Ceiling($dim / 8)
    $stride = $rowBytes + 1
    $raw = New-Object 'byte[]' ($stride * $dim)
    $white = New-Object 'byte[]' $stride
    for ($i = 1; $i -lt $stride; $i++) { $white[$i] = 255 }
    $line = New-Object 'byte[]' $stride

    for ($my = 0; $my -lt $modules; $my++) {
        [Array]::Copy($white, $line, $stride)
        $y = $my - $Border
        if ($y -ge 0 -and $y -lt $N) {
            $r = $y * $N
            for ($x = 0; $x -lt $N; $x++) {
                if ($M[$r + $x] -eq 49) {
                    $p0 = ($x + $Border) * $Scale
                    $p1 = $p0 + $Scale
                    for ($p = $p0; $p -lt $p1; $p++) {
                        $bi = 1 + ($p -shr 3)
                        $line[$bi] = $line[$bi] -band (255 -bxor (128 -shr ($p -band 7)))
                    }
                }
            }
        }
        $base = $my * $Scale * $stride
        for ($s = 0; $s -lt $Scale; $s++) { [Array]::Copy($line, 0, $raw, $base + $s * $stride, $stride) }
    }

    # zlib = header + deflate + Adler-32
    $z = New-Object System.IO.MemoryStream
    $z.WriteByte(0x78); $z.WriteByte(0x9C)
    $ds = New-Object System.IO.Compression.DeflateStream($z, [System.IO.Compression.CompressionMode]::Compress, $true)
    $ds.Write($raw, 0, $raw.Length)
    $ds.Dispose()
    Write-UInt32BE $z (Get-Adler32 $raw)

    $png = New-Object System.IO.MemoryStream
    $sig = [byte[]](137, 80, 78, 71, 13, 10, 26, 10)
    $png.Write($sig, 0, 8)
    $ihdr = New-Object System.IO.MemoryStream
    Write-UInt32BE $ihdr $dim
    Write-UInt32BE $ihdr $dim
    $ihdr.WriteByte(1)   # 1-bit depth
    $ihdr.WriteByte(0)   # grayscale
    $ihdr.WriteByte(0); $ihdr.WriteByte(0); $ihdr.WriteByte(0)
    Add-PngChunk $png 'IHDR' $ihdr.ToArray()
    Add-PngChunk $png 'IDAT' $z.ToArray()
    Add-PngChunk $png 'IEND' (New-Object 'byte[]' 0)
    return ,$png.ToArray()
}

# =====================================================================================
#  Animated GIF writer (LZW implemented here)
# =====================================================================================

function Get-GifLzwData([byte[]]$M, [int]$N, [int]$Scale, [int]$Border) {
    $modules = $N + 2 * $Border
    $dim = $modules * $Scale
    $out = New-Object System.IO.MemoryStream
    $dict = New-Object 'int[]' 16384
    $codeSize = 3; $next = 6
    $acc = 4; $nbits = 3            # CLEAR code (4) first
    $prefix = -1
    $rowPix = New-Object 'byte[]' $dim

    for ($my = 0; $my -lt $modules; $my++) {
        [Array]::Clear($rowPix, 0, $dim)
        $y = $my - $Border
        if ($y -ge 0 -and $y -lt $N) {
            $r = $y * $N
            for ($x = 0; $x -lt $N; $x++) {
                if ($M[$r + $x] -eq 49) {
                    $p0 = ($x + $Border) * $Scale
                    for ($p = $p0; $p -lt $p0 + $Scale; $p++) { $rowPix[$p] = 1 }
                }
            }
        }
        for ($s = 0; $s -lt $Scale; $s++) {
            foreach ($k in $rowPix) {
                if ($prefix -lt 0) { $prefix = $k; continue }
                $key = ($prefix -shl 2) -bor $k
                $c = $dict[$key]
                if ($c -ne 0) { $prefix = $c; continue }
                $acc = $acc -bor ($prefix -shl $nbits); $nbits += $codeSize
                while ($nbits -ge 8) { $out.WriteByte([byte]($acc -band 255)); $acc = $acc -shr 8; $nbits -= 8 }
                if ($next -eq 4096) {
                    $acc = $acc -bor (4 -shl $nbits); $nbits += $codeSize
                    while ($nbits -ge 8) { $out.WriteByte([byte]($acc -band 255)); $acc = $acc -shr 8; $nbits -= 8 }
                    [Array]::Clear($dict, 0, 16384)
                    $next = 6; $codeSize = 3
                }
                else {
                    if ($next -ge (1 -shl $codeSize)) { $codeSize++ }
                    $dict[$key] = $next
                    $next++
                }
                $prefix = $k
            }
        }
    }
    $acc = $acc -bor ($prefix -shl $nbits); $nbits += $codeSize
    while ($nbits -ge 8) { $out.WriteByte([byte]($acc -band 255)); $acc = $acc -shr 8; $nbits -= 8 }
    if ($next -eq (1 -shl $codeSize) -and $codeSize -lt 12) { $codeSize++ }
    $acc = $acc -bor (5 -shl $nbits); $nbits += $codeSize   # EOI code (5)
    while ($nbits -gt 0) { $out.WriteByte([byte]($acc -band 255)); $acc = $acc -shr 8; $nbits -= 8 }
    return ,$out.ToArray()
}

function Write-QrGif([string]$FilePath, $Matrices, [int]$N, [int]$Scale, [int]$Border, [int]$DelayMs) {
    $dim = ($N + 2 * $Border) * $Scale
    $delayCs = [Math]::Max(2, [int][Math]::Round($DelayMs / 10))
    $fs = [System.IO.File]::Create($FilePath)
    try {
        $hdr = [System.Text.Encoding]::ASCII.GetBytes('GIF89a')
        $fs.Write($hdr, 0, 6)
        Write-UInt16LE $fs $dim; Write-UInt16LE $fs $dim
        $fs.WriteByte(0x80); $fs.WriteByte(0); $fs.WriteByte(0)      # global palette of 2 colors
        $pal = [byte[]](255, 255, 255, 0, 0, 0)                      # 0 = white, 1 = black
        $fs.Write($pal, 0, 6)
        $loop = [byte[]]((@(0x21, 0xFF, 0x0B) + [System.Text.Encoding]::ASCII.GetBytes('NETSCAPE2.0') + @(3, 1, 0, 0, 0)))
        $fs.Write($loop, 0, $loop.Length)                             # infinite loop
        $idx = 0
        foreach ($m in $Matrices) {
            $idx++
            Write-Progress -Activity 'Animated GIF' -Status "Frame $idx / $($Matrices.Count)" -PercentComplete (100 * $idx / $Matrices.Count)
            $fs.WriteByte(0x21); $fs.WriteByte(0xF9); $fs.WriteByte(4); $fs.WriteByte(4)
            Write-UInt16LE $fs $delayCs
            $fs.WriteByte(0); $fs.WriteByte(0)
            $fs.WriteByte(0x2C)
            Write-UInt16LE $fs 0; Write-UInt16LE $fs 0
            Write-UInt16LE $fs $dim; Write-UInt16LE $fs $dim
            $fs.WriteByte(0)
            $fs.WriteByte(2)                                          # minimum LZW code size
            $lzw = Get-GifLzwData $m $N $Scale $Border
            $o = 0
            while ($o -lt $lzw.Length) {
                $len = [Math]::Min(255, $lzw.Length - $o)
                $fs.WriteByte([byte]$len)
                $fs.Write($lzw, $o, $len)
                $o += $len
            }
            $fs.WriteByte(0)
        }
        $fs.WriteByte(0x3B)
        Write-Progress -Activity 'Animated GIF' -Completed
    }
    finally { $fs.Dispose() }
}

# =====================================================================================
#  Standalone HTML slideshow (embedded images, no network access)
# =====================================================================================

$script:HtmlTemplate = @'
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>QR &#8211; __NAME__</title>
<style>
html,body{margin:0;height:100%;background:#fff;color:#222;font-family:"Segoe UI",Arial,sans-serif}
#wrap{display:flex;flex-direction:column;height:100%}
#stage{flex:1;min-height:0;display:flex;align-items:center;justify-content:center;padding:8px;box-sizing:border-box}
#qr{height:100%;width:100%;object-fit:contain;image-rendering:pixelated;image-rendering:crisp-edges}
#bar{display:flex;gap:10px;align-items:center;flex-wrap:wrap;padding:8px 12px;border-top:1px solid #ddd;font-size:14px}
#count{font-weight:600;font-size:16px;min-width:11em}
button{font:inherit;padding:4px 12px;cursor:pointer}
input{font:inherit}
#delay{width:6em}
#only{width:12em}
#info{color:#666;margin-left:auto}
</style>
</head>
<body>
<div id="wrap">
  <div id="stage"><img id="qr" alt="QR code"></div>
  <div id="bar">
    <span id="count"></span>
    <button id="prev" title="Left arrow">&#9664;</button>
    <button id="play" title="Space">Pause</button>
    <button id="next" title="Right arrow">&#9654;</button>
    <label>Delay <input id="delay" type="number" min="50" max="60000" step="50" value="__DELAY__"> ms</label>
    <label>Packets <input id="only" type="text" placeholder="all (e.g. 0,3,7-9)"></label>
    <button id="fs" title="F">Full screen</button>
    <span id="info">__NAME__ &#183; __SIZE__ bytes &#183; __TOTAL__ packets &#183; QR v__VERSION__-__ECL__ &#183; ID __ID__</span>
  </div>
</div>
<script>
var F=[
__FRAMES__
];
var list=[],pos=0,timer=null,playing=true;
var img=document.getElementById('qr'),cnt=document.getElementById('count'),
    delay=document.getElementById('delay'),only=document.getElementById('only'),
    play=document.getElementById('play');
function all(){var a=[];for(var i=0;i<F.length;i++)a.push(i);return a;}
function parse(s){var r=[],seen={};s.split(/[,; ]+/).forEach(function(p){
  if(!p)return;var m=p.match(/^(\d+)(?:-(\d+))?$/);if(!m)return;
  var a=+m[1],b=m[2]===undefined?a:+m[2];if(a>b){var t=a;a=b;b=t;}
  for(var i=a;i<=b&&i<F.length;i++)if(!seen[i]){seen[i]=1;r.push(i);}});
  r.sort(function(x,y){return x-y;});return r.length?r:all();}
function show(){var i=list[pos];img.src=F[i];
  cnt.textContent='Packet '+i+' / '+(F.length-1)+(list.length<F.length?'  ('+(pos+1)+'/'+list.length+')':'');}
function step(d){pos=(pos+d+list.length)%list.length;show();}
function schedule(){clearInterval(timer);timer=null;
  if(playing)timer=setInterval(function(){step(1);},Math.max(50,+delay.value||800));
  play.textContent=playing?'Pause':'Play';}
function toggle(){playing=!playing;schedule();}
document.getElementById('prev').onclick=function(){step(-1);};
document.getElementById('next').onclick=function(){step(1);};
play.onclick=toggle;
delay.onchange=schedule;
only.onchange=function(){list=parse(only.value);pos=0;show();schedule();};
document.getElementById('fs').onclick=function(){var e=document.documentElement;
  if(!document.fullscreenElement){if(e.requestFullscreen)e.requestFullscreen();}else document.exitFullscreen();};
document.addEventListener('keydown',function(e){if(e.target.tagName==='INPUT')return;
  if(e.key===' '){toggle();e.preventDefault();}
  else if(e.key==='ArrowRight')step(1);else if(e.key==='ArrowLeft')step(-1);
  else if(e.key==='f'||e.key==='F')document.getElementById('fs').click();});
list=all();show();schedule();
</script>
</body>
</html>
'@


# =====================================================================================
#  AES-256 encrypted ZIP archive (WinZip AE-2 format), built entirely in memory
#    - keys: PBKDF2-HMAC-SHA1 (1000 iterations, mandated by the format), random 16-byte salt
#    - encryption: AES-256 in CTR mode (little-endian counter starting at 1)
#    - integrity: HMAC-SHA1 truncated to 10 bytes over the encrypted data
# =====================================================================================

function ConvertFrom-SecurePassword([System.Security.SecureString]$Secure) {
    $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($Secure)
    try { $plain = [System.Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) }
    finally { [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
    $bytes = (New-Object System.Text.UTF8Encoding $false).GetBytes($plain)
    $plain = $null
    return ,$bytes
}

function Read-NewPassword {
    for ($try = 0; $try -lt 3; $try++) {
        $p1 = Read-Host 'Encryption password' -AsSecureString
        $p2 = Read-Host 'Confirm the password' -AsSecureString
        $b1 = ConvertFrom-SecurePassword $p1
        $b2 = ConvertFrom-SecurePassword $p2
        $same = ($b1.Length -eq $b2.Length)
        if ($same) { for ($i = 0; $i -lt $b1.Length; $i++) { if ($b1[$i] -ne $b2[$i]) { $same = $false; break } } }
        [Array]::Clear($b2, 0, $b2.Length)
        if ($b1.Length -eq 0) { Write-Warning 'The password cannot be empty.'; continue }
        if (-not $same) { [Array]::Clear($b1, 0, $b1.Length); Write-Warning 'The two entries do not match.'; continue }
        return ,$b1
    }
    throw 'Password not confirmed.'
}

function Write-LE16([System.IO.Stream]$S, [int]$V) { $S.WriteByte([byte]($V -band 255)); $S.WriteByte([byte](($V -shr 8) -band 255)) }
function Write-LE32([System.IO.Stream]$S, [long]$V) {
    $S.WriteByte([byte]($V -band 255)); $S.WriteByte([byte](($V -shr 8) -band 255))
    $S.WriteByte([byte](($V -shr 16) -band 255)); $S.WriteByte([byte](($V -shr 24) -band 255))
}

function New-AesZip([byte[]]$Data, [string]$EntryName, [byte[]]$PasswordBytes, [datetime]$Time) {
    # 1. Deflate compression (or store if it saves nothing)
    $ms = New-Object System.IO.MemoryStream
    $ds = New-Object System.IO.Compression.DeflateStream($ms, [System.IO.Compression.CompressionLevel]::Optimal, $true)
    $ds.Write($Data, 0, $Data.Length)
    $ds.Dispose()
    $comp = $ms.ToArray()
    $method = 8
    if ($comp.Length -ge $Data.Length) { $comp = $Data; $method = 0 }

    # 2. Key derivation
    $salt = New-Object 'byte[]' 16
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    $rng.GetBytes($salt); $rng.Dispose()
    $kdf = New-Object System.Security.Cryptography.Rfc2898DeriveBytes -ArgumentList $PasswordBytes, $salt, 1000
    $dk = $kdf.GetBytes(66)
    $kdf.Dispose()
    $aesKey = New-Object 'byte[]' 32; [Array]::Copy($dk, 0, $aesKey, 0, 32)
    $macKey = New-Object 'byte[]' 32; [Array]::Copy($dk, 32, $macKey, 0, 32)
    $pwv    = New-Object 'byte[]' 2;  [Array]::Copy($dk, 64, $pwv, 0, 2)

    # 3. AES-256-CTR: keystream = AES-ECB(counter 1, 2, 3...)
    $cipher = New-Object 'byte[]' $comp.Length
    if ($comp.Length -gt 0) {
        $nBlocks = [int][Math]::Ceiling($comp.Length / 16)
        $ctr = New-Object 'byte[]' ($nBlocks * 16)
        for ($b = 0; $b -lt $nBlocks; $b++) {
            $v = $b + 1; $o = $b * 16
            $ctr[$o] = $v -band 255; $ctr[$o + 1] = ($v -shr 8) -band 255
            $ctr[$o + 2] = ($v -shr 16) -band 255; $ctr[$o + 3] = ($v -shr 24) -band 255
        }
        $aes = [System.Security.Cryptography.Aes]::Create()
        $aes.Mode = [System.Security.Cryptography.CipherMode]::ECB
        $aes.Padding = [System.Security.Cryptography.PaddingMode]::None
        $aes.Key = $aesKey
        $enc = $aes.CreateEncryptor()
        $ks = $enc.TransformFinalBlock($ctr, 0, $ctr.Length)
        $enc.Dispose(); $aes.Dispose()
        for ($i = 0; $i -lt $comp.Length; $i++) { $cipher[$i] = $comp[$i] -bxor $ks[$i] }
        [Array]::Clear($ks, 0, $ks.Length)
    }
    if ($method -eq 8) { [Array]::Clear($comp, 0, $comp.Length) }

    # 4. Authentication code
    $hmac = New-Object System.Security.Cryptography.HMACSHA1 -ArgumentList (, $macKey)
    $auth = $hmac.ComputeHash($cipher)
    $hmac.Dispose()
    [Array]::Clear($dk, 0, $dk.Length); [Array]::Clear($aesKey, 0, 32); [Array]::Clear($macKey, 0, 32)

    # 5. ZIP structure (local header, data, central directory, end of central directory)
    $nameBytes = (New-Object System.Text.UTF8Encoding $false).GetBytes($EntryName)
    $year = [Math]::Max(1980, $Time.Year)
    $dosTime = ($Time.Hour -shl 11) -bor ($Time.Minute -shl 5) -bor [int][Math]::Floor($Time.Second / 2)
    $dosDate = (($year - 1980) -shl 9) -bor ($Time.Month -shl 5) -bor $Time.Day
    $compSize = 16 + 2 + $cipher.Length + 10
    $flags = 0x0801                                   # bit 0: encrypted, bit 11: UTF-8 name
    $extra = [byte[]](0x01, 0x99, 7, 0, 2, 0, 0x41, 0x45, 3, $method, 0)   # 0x9901, AE-2, "AE", AES-256, actual method

    $z = New-Object System.IO.MemoryStream
    Write-LE32 $z 0x04034b50
    Write-LE16 $z 51; Write-LE16 $z $flags; Write-LE16 $z 99
    Write-LE16 $z $dosTime; Write-LE16 $z $dosDate
    Write-LE32 $z 0                                    # CRC is 0 in AE-2
    Write-LE32 $z $compSize; Write-LE32 $z $Data.Length
    Write-LE16 $z $nameBytes.Length; Write-LE16 $z $extra.Length
    $z.Write($nameBytes, 0, $nameBytes.Length); $z.Write($extra, 0, $extra.Length)
    $z.Write($salt, 0, 16); $z.Write($pwv, 0, 2)
    $z.Write($cipher, 0, $cipher.Length); $z.Write($auth, 0, 10)

    $cdStart = $z.Position
    Write-LE32 $z 0x02014b50
    Write-LE16 $z 51; Write-LE16 $z 51; Write-LE16 $z $flags; Write-LE16 $z 99
    Write-LE16 $z $dosTime; Write-LE16 $z $dosDate
    Write-LE32 $z 0; Write-LE32 $z $compSize; Write-LE32 $z $Data.Length
    Write-LE16 $z $nameBytes.Length; Write-LE16 $z $extra.Length; Write-LE16 $z 0
    Write-LE16 $z 0; Write-LE16 $z 0; Write-LE32 $z 0x20
    Write-LE32 $z 0                                    # local header offset
    $z.Write($nameBytes, 0, $nameBytes.Length); $z.Write($extra, 0, $extra.Length)
    $cdSize = $z.Position - $cdStart

    Write-LE32 $z 0x06054b50
    Write-LE16 $z 0; Write-LE16 $z 0; Write-LE16 $z 1; Write-LE16 $z 1
    Write-LE32 $z $cdSize; Write-LE32 $z $cdStart; Write-LE16 $z 0
    return ,$z.ToArray()
}

# =====================================================================================
#  Main program
# =====================================================================================

$swTotal = [System.Diagnostics.Stopwatch]::StartNew()

$item = Get-Item -LiteralPath $Path
if ($item.PSIsContainer) { throw "'$Path' is a folder, not a file." }
$fileBytes = [System.IO.File]::ReadAllBytes($item.FullName)

# Always encrypted: AES-256 ZIP archive built in memory
if ($Password) { $pwBytes = ConvertFrom-SecurePassword $Password } else { $pwBytes = Read-NewPassword }
if ($pwBytes.Length -eq 0) { throw 'The password cannot be empty.' }
$zipBytes = New-AesZip $fileBytes $item.Name $pwBytes $item.LastWriteTime
[Array]::Clear($pwBytes, 0, $pwBytes.Length)
[Array]::Clear($fileBytes, 0, $fileBytes.Length)       # wipe the clear-text copy from memory
$fileBytes = $zipBytes
$baseName = [System.IO.Path]::GetFileNameWithoutExtension($item.Name)
if (-not $baseName) { $baseName = $item.Name.TrimStart('.') }   # e.g. .env
$displayName = 'archive-' + $baseName + '.zip'   # e.g. secret.txt -> archive-secret.zip (secret.txt inside)

$sha = [System.Security.Cryptography.SHA256]::Create()
try { $hash = $sha.ComputeHash($fileBytes) } finally { $sha.Dispose() }
$sha256Hex = -join ($hash | ForEach-Object { $_.ToString('x2') })
$fileId = $sha256Hex.Substring(0, 8).ToUpperInvariant()

# Encrypted data does not compress: the ZIP archive is already compressed (Deflate) before encryption.
$payload = $fileBytes
$encoding = 'none'

$dataPackets = [int][Math]::Ceiling($payload.Length / $ChunkSize)
$total = $dataPackets + 1

$manifest = [ordered]@{
    format   = 'QRF1'
    name     = $displayName
    size     = $fileBytes.Length
    sha256   = $sha256Hex
    encoding = $encoding
    payload  = $payload.Length
    chunk    = $ChunkSize
    packets  = $total
}
$manifest['container'] = 'zip-aes256'
$manifestJson = $manifest | ConvertTo-Json -Compress
$manifestBytes = (New-Object System.Text.UTF8Encoding $false).GetBytes($manifestJson)

function New-FrameText([int]$Index, [byte[]]$Bytes, [int]$Offset, [int]$Count) {
    $crc = (Get-Crc32 $Bytes $Offset $Count).ToString('X8')
    return "QRF1:${fileId}:${Index}:${total}:${crc}:" + (ConvertTo-Base45 $Bytes $Offset $Count)
}

Write-Host "File         : $($item.FullName) ($($item.Length) bytes)"
Write-Host "Encryption   : AES-256 ZIP archive $displayName ($($fileBytes.Length) bytes)"
Write-Host "SHA-256      : $sha256Hex"

$frames = New-Object 'System.Collections.Generic.List[string]'
$frames.Add((New-FrameText 0 $manifestBytes 0 $manifestBytes.Length))
for ($p = 1; $p -le $dataPackets; $p++) {
    $off = ($p - 1) * $ChunkSize
    $cnt = [Math]::Min($ChunkSize, $payload.Length - $off)
    $frames.Add((New-FrameText $p $payload $off $cnt))
}

# Version selection: the smallest one that holds the longest packet
$ecl = $script:EclIndex[$ErrorCorrection]
$maxLen = ($frames | Measure-Object -Property Length -Maximum).Maximum
$ver = 0
$startVer = 1
if ($Version -gt 0) { $startVer = $Version }
for ($v = $startVer; $v -le 40; $v++) {
    if ((Get-AlnumBitLength $maxLen $v) -le (Get-NumDataCodewords $v $ecl) * 8) { $ver = $v; break }
    if ($Version -gt 0) { break }
}
if ($ver -eq 0) {
    if ($Version -gt 0) { throw "A packet ($maxLen characters) does not fit in a version $Version-$ErrorCorrection QR code. Reduce -ChunkSize or increase -Version." }
    throw "A packet ($maxLen characters) does not fit in a version 40-$ErrorCorrection QR code. Reduce -ChunkSize."
}
$tpl = New-QrTemplate $ver
$n = $tpl.Size
Write-Host "Packets      : $total (1 manifest + $dataPackets data packets of up to $ChunkSize bytes)"
Write-Host "QR code      : version $ver-$ErrorCorrection, $n x $n modules"

# Output folder
if (-not $OutputDirectory) {
    $root = $PSScriptRoot
    if (-not $root) { $root = (Get-Location).Path }
    $safeName = ($item.BaseName -replace '[^\w\-.]', '_')
    $OutputDirectory = Join-Path $root (Join-Path 'QR_Output' "${safeName}_$fileId")
}
if (-not (Test-Path -LiteralPath $OutputDirectory)) { New-Item -ItemType Directory -Path $OutputDirectory | Out-Null }
$OutputDirectory = (Resolve-Path -LiteralPath $OutputDirectory).Path
$pad = [Math]::Max(4, ([string]($total - 1)).Length)

$wantPng  = $Format -contains 'Png'
$wantGif  = $Format -contains 'Gif'
$wantHtml = $Format -contains 'Html'

$matrices = New-Object 'System.Collections.Generic.List[byte[]]'
$dataUris = New-Object 'System.Collections.Generic.List[string]'
$utf8 = New-Object System.Text.UTF8Encoding $false

for ($i = 0; $i -lt $total; $i++) {
    Write-Progress -Activity 'Generating QR codes' -Status "Packet $i / $($total - 1)" -PercentComplete (100 * ($i + 1) / $total)
    $m = New-QrMatrix $frames[$i] $tpl $ecl
    if ($wantGif) { $matrices.Add($m) }
    if ($wantPng -or $wantHtml) {
        $png = ConvertTo-QrPng $m $n $ModuleSize $Border
        if ($wantPng) {
            $name = "packet_{0}.png" -f $i.ToString().PadLeft($pad, '0')
            [System.IO.File]::WriteAllBytes((Join-Path $OutputDirectory $name), $png)
        }
        if ($wantHtml) { $dataUris.Add('"data:image/png;base64,' + [Convert]::ToBase64String($png) + '"') }
    }
}
Write-Progress -Activity 'Generating QR codes' -Completed

# Side files: readable manifest and raw text of each QR code (useful for testing the app)
[System.IO.File]::WriteAllText((Join-Path $OutputDirectory 'manifest.json'), $manifestJson, $utf8)
[System.IO.File]::WriteAllLines((Join-Path $OutputDirectory 'packets.txt'), $frames.ToArray(), $utf8)

$outBase = ($item.BaseName -replace '[^\w\-.]', '_')
if ($wantHtml) {
    $enc = { param($s) [System.Net.WebUtility]::HtmlEncode($s) }
    $html = $script:HtmlTemplate
    $html = $html.Replace('__NAME__', (& $enc $displayName))
    $html = $html.Replace('__SIZE__', [string]$fileBytes.Length)
    $html = $html.Replace('__TOTAL__', [string]$total)
    $html = $html.Replace('__VERSION__', [string]$ver)
    $html = $html.Replace('__ECL__', $ErrorCorrection)
    $html = $html.Replace('__ID__', $fileId)
    $html = $html.Replace('__DELAY__', [string]$FrameDelayMs)
    $html = $html.Replace('__FRAMES__', [string]::Join(",`n", $dataUris.ToArray()))
    $htmlPath = Join-Path $OutputDirectory "$outBase.html"
    [System.IO.File]::WriteAllText($htmlPath, $html, $utf8)
}
if ($wantGif) {
    $gifPath = Join-Path $OutputDirectory "$outBase.gif"
    Write-QrGif $gifPath $matrices $n $GifModuleSize $Border $FrameDelayMs
}

$swTotal.Stop()
Write-Host ''
Write-Host "Done in $([Math]::Round($swTotal.Elapsed.TotalSeconds, 1)) s -> $OutputDirectory" -ForegroundColor Green
if ($wantPng)  { Write-Host "  PNG  : packet_$('0' * $pad).png ... ($total images)" }
if ($wantGif)  { Write-Host "  GIF  : $outBase.gif" }
if ($wantHtml) { Write-Host "  HTML : $outBase.html (open in a browser, full screen with F)" }
Write-Host "  Text : packets.txt, manifest.json"

[pscustomobject]@{
    FileId          = $fileId
    Packets         = $total
    QrVersion       = "$ver-$ErrorCorrection"
    Encoding        = $encoding
    OutputDirectory = $OutputDirectory
}
