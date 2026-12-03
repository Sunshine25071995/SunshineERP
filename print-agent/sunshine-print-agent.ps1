<#
.SYNOPSIS
    Sunshine ERP - Local Thermal Label Print Agent (100x65 mm / Sheet3 Format)
    Listens on http://127.0.0.1:9191/ and prints directly to locally connected TSC printer
    with zero browser print dialog and locked label dimensions/orientation.
#>

param(
    [int]$Port = 9191
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

function Get-InstalledPrinterList {
    $list = New-Object System.Collections.Generic.List[string]
    foreach ($p in [System.Drawing.Printing.PrinterSettings]::InstalledPrinters) {
        $list.Add([string]$p)
    }
    return $list
}

function Resolve-TargetPrinter {
    param([string]$RequestedName)
    $installed = Get-InstalledPrinterList
    if ($RequestedName -and ($installed -contains $RequestedName)) {
        return $RequestedName
    }
    $exactTsc = $installed | Where-Object { $_ -eq 'TSC TE244' } | Select-Object -First 1
    if ($exactTsc) { return $exactTsc }

    $anyTsc = $installed | Where-Object { $_ -match 'TSC' } | Select-Object -First 1
    if ($anyTsc) { return $anyTsc }

    $def = New-Object System.Drawing.Printing.PrinterSettings
    return [string]$def.PrinterName
}

function Fit-MeasuredFont {
    param(
        [System.Drawing.Graphics]$Graphics,
        [string]$Family,
        [string]$Text,
        [float]$StartPt,
        [float]$MinPt,
        [float]$MaxW,
        [float]$MaxH
    )
    $pt = $StartPt
    while ($pt -gt $MinPt) {
        $f = New-Object System.Drawing.Font($Family, $pt, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Point)
        $sz = $Graphics.MeasureString($Text, $f)
        if ($sz.Width -le ($MaxW * 0.90) -and $sz.Height -le ($MaxH * 0.92)) {
            return $f
        }
        $f.Dispose()
        $pt -= 0.5
    }
    return New-Object System.Drawing.Font($Family, $MinPt, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Point)
}

function Draw-SunshineLabel {
    param(
        [System.Drawing.Graphics]$Graphics,
        [float]$AreaW,
        [float]$AreaH,
        $LabelData
    )
    # 1 unit = 0.01 inch (exact physical sizing across GDI+ PrintDocument & 203 DPI Bitmap)
    $Graphics.PageUnit = [System.Drawing.GraphicsUnit]::Inch
    $Graphics.PageScale = 0.01
    $Graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $Graphics.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAliasGridFit

    $padX = 8.0
    $padY = 7.0
    $x0 = $padX
    $y0 = $padY
    $boxW = $AreaW - ($padX * 2)
    $boxH = $AreaH - ($padY * 2)

    $topH = $boxH * 0.285
    $rowH = ($boxH - $topH) / 7.0
    $midX = $x0 + ($boxW * 0.5)

    # Extra-bold black borders & table dividers (in 1/100 inch units)
    $penOuter = New-Object System.Drawing.Pen([System.Drawing.Color]::Black, 5.2)
    $penOuter.Alignment = [System.Drawing.Drawing2D.PenAlignment]::Center
    $penMid = New-Object System.Drawing.Pen([System.Drawing.Color]::Black, 3.8)
    $penRow = New-Object System.Drawing.Pen([System.Drawing.Color]::Black, 3.0)

    $Graphics.DrawRectangle($penOuter, $x0, $y0, $boxW, $boxH)
    $Graphics.DrawLine($penOuter, $x0, ($y0 + $topH), ($x0 + $boxW), ($y0 + $topH))
    $Graphics.DrawLine($penMid, $midX, $y0, $midX, ($y0 + $boxH))

    for ($r = 1; $r -lt 7; $r++) {
        $yl = $y0 + $topH + ($r * $rowH)
        $Graphics.DrawLine($penRow, $x0, $yl, ($x0 + $boxW), $yl)
    }

    $brush = [System.Drawing.Brushes]::Black

    $sfCenter = New-Object System.Drawing.StringFormat
    $sfCenter.Alignment = [System.Drawing.StringAlignment]::Center
    $sfCenter.LineAlignment = [System.Drawing.StringAlignment]::Center
    $sfCenter.FormatFlags = [System.Drawing.StringFormatFlags]::NoWrap

    $sfLeft = New-Object System.Drawing.StringFormat
    $sfLeft.Alignment = [System.Drawing.StringAlignment]::Near
    $sfLeft.LineAlignment = [System.Drawing.StringAlignment]::Center
    $sfLeft.FormatFlags = [System.Drawing.StringFormatFlags]::NoWrap

    $rollText = [string]$LabelData.rollNoText
    $partyText = [string]$LabelData.partyCode
    $halfW = $boxW * 0.5

    $fRoll = Fit-MeasuredFont -Graphics $Graphics -Family 'Arial Black' -Text $rollText -StartPt 40.0 -MinPt 14.0 -MaxW $halfW -MaxH $topH
    $fParty = Fit-MeasuredFont -Graphics $Graphics -Family 'Arial Black' -Text $partyText -StartPt 40.0 -MinPt 14.0 -MaxW $halfW -MaxH $topH

    $rectTopLeft = New-Object System.Drawing.RectangleF($x0, ($y0 + 1.0), $halfW, $topH)
    $rectTopRight = New-Object System.Drawing.RectangleF($midX, ($y0 + 1.0), $halfW, $topH)

    $Graphics.DrawString($rollText, $fRoll, $brush, $rectTopLeft, $sfCenter)
    $Graphics.DrawString($partyText, $fParty, $brush, $rectTopRight, $sfCenter)

    $rows = @(
        @('DATE', [string]$LabelData.dateStr),
        @('SIZE', [string]$LabelData.size),
        @('METER', [string]$LabelData.meter),
        @('MICRON', [string]$LabelData.micron),
        @('GROSS WT', [string]$LabelData.grossWeight),
        @('CORE WT', [string]$LabelData.coreWeight),
        @('NET WT', [string]$LabelData.netWeight)
    )

    $leftPad = [Math]::Max(12.0, $boxW * 0.055)
    $bodyPt = [Math]::Min(13.5, $rowH * 0.48)
    while ($bodyPt -gt 8.0) {
        $testF = New-Object System.Drawing.Font('Segoe UI Black', $bodyPt, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Point)
        $fitsAll = $true
        foreach ($row in $rows) {
            $kSz = $Graphics.MeasureString($row[0], $testF)
            $vSz = $Graphics.MeasureString($row[1], $testF)
            if ($kSz.Width -gt ($halfW - $leftPad - 4.0) -or $vSz.Width -gt ($halfW - 6.0) -or $kSz.Height -gt ($rowH * 0.92)) {
                $fitsAll = $false
                break
            }
        }
        $testF.Dispose()
        if ($fitsAll) { break }
        $bodyPt -= 0.5
    }
    $fBody = New-Object System.Drawing.Font('Segoe UI Black', $bodyPt, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Point)

    for ($i = 0; $i -lt $rows.Count; $i++) {
        $ry = $y0 + $topH + ($i * $rowH)
        $rKey = New-Object System.Drawing.RectangleF(($x0 + $leftPad), $ry, ($halfW - $leftPad), $rowH)
        $rVal = New-Object System.Drawing.RectangleF($midX, $ry, $halfW, $rowH)
        $Graphics.DrawString($rows[$i][0], $fBody, $brush, $rKey, $sfLeft)
        $Graphics.DrawString($rows[$i][1], $fBody, $brush, $rVal, $sfCenter)
    }

    $fRoll.Dispose(); $fParty.Dispose(); $fBody.Dispose()
    $sfCenter.Dispose(); $sfLeft.Dispose()
    $penOuter.Dispose(); $penMid.Dispose(); $penRow.Dispose()
}

function Invoke-PrintBatch {
    param(
        [object[]]$Labels,
        [string]$PrinterName,
        [double]$WidthMm = 100.0,
        [double]$HeightMm = 65.0,
        [string]$JobCode = 'Job'
    )

    $resolvedPrinter = Resolve-TargetPrinter -RequestedName $PrinterName
    $doc = New-Object System.Drawing.Printing.PrintDocument
    try {
        $doc.PrinterSettings.PrinterName = $resolvedPrinter
        if (-not $doc.PrinterSettings.IsValid) {
            throw "Printer '$resolvedPrinter' is not valid or unavailable."
        }

        $targetW = [int][Math]::Round($WidthMm / 0.254)
        $targetH = [int][Math]::Round($HeightMm / 0.254)

        # Prefer calibrated driver stock (e.g. TSC TE244 'Label' 404x256 = 102.6x65.0mm)
        $matchedPaper = $null
        foreach ($ps in $doc.PrinterSettings.PaperSizes) {
            if ([Math]::Abs($ps.Width - $targetW) -le 15 -and [Math]::Abs($ps.Height - $targetH) -le 8) {
                if (-not $matchedPaper -or $ps.PaperName -eq 'Label') {
                    $matchedPaper = $ps
                }
            }
        }

        if ($matchedPaper) {
            $doc.DefaultPageSettings.PaperSize = $matchedPaper
        } else {
            $customPaper = New-Object System.Drawing.Printing.PaperSize('SunshineLabel', $targetW, $targetH)
            $doc.DefaultPageSettings.PaperSize = $customPaper
        }

        # Lock Landscape = $false so wide-feed thermal paper (e.g. 404x256) never auto-rotates 90 degrees
        $doc.DefaultPageSettings.Landscape = $false
        $doc.DefaultPageSettings.Margins = New-Object System.Drawing.Printing.Margins(0, 0, 0, 0)
        $doc.OriginAtMargins = $false
        $doc.PrintController = New-Object System.Drawing.Printing.StandardPrintController
        $doc.DocumentName = "Sunshine-Labels-$JobCode"

        $state = @{
            idx = 0
            items = $Labels
        }

        $handler = [System.Drawing.Printing.PrintPageEventHandler]{
            param($sender, $e)
            $curIdx = $state.idx
            $item = $state.items[$curIdx]
            $area = $e.PageSettings.PrintableArea
            $drawW = if ($area.Width -gt 40) { [float]$area.Width } else { [float]$e.PageBounds.Width }
            $drawH = if ($area.Height -gt 40) { [float]$area.Height } else { [float]$e.PageBounds.Height }

            Draw-SunshineLabel -Graphics $e.Graphics -AreaW $drawW -AreaH $drawH -LabelData $item

            $state.idx = $curIdx + 1
            $e.HasMorePages = ($state.idx -lt $state.items.Count)
        }.GetNewClosure()

        $doc.add_PrintPage($handler)
        $doc.Print()

        return @{
            ok = $true
            printed = $Labels.Count
            printer = $resolvedPrinter
            paper = $doc.DefaultPageSettings.PaperSize.PaperName
        }
    } finally {
        $doc.Dispose()
    }
}

function Send-HttpResponse {
    param(
        [System.Net.Sockets.NetworkStream]$Stream,
        [int]$StatusCode,
        [string]$StatusText,
        [string]$OriginHeader,
        [string]$BodyJson = ''
    )
    $allowOrigin = if ($OriginHeader) { $OriginHeader } else { '*' }
    $bodyBytes = if ($BodyJson) { [System.Text.Encoding]::UTF8.GetBytes($BodyJson) } else { [byte[]]@() }

    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append("HTTP/1.1 $StatusCode $StatusText`r`n")
    [void]$sb.Append("Access-Control-Allow-Origin: $allowOrigin`r`n")
    [void]$sb.Append("Access-Control-Allow-Methods: GET, POST, OPTIONS`r`n")
    [void]$sb.Append("Access-Control-Allow-Headers: Content-Type, Access-Control-Request-Private-Network`r`n")
    [void]$sb.Append("Access-Control-Allow-Private-Network: true`r`n")
    [void]$sb.Append("Access-Control-Max-Age: 86400`r`n")
    [void]$sb.Append("Vary: Origin`r`n")
    [void]$sb.Append("Connection: close`r`n")
    if ($bodyBytes.Length -gt 0) {
        [void]$sb.Append("Content-Type: application/json; charset=utf-8`r`n")
    }
    [void]$sb.Append("Content-Length: $($bodyBytes.Length)`r`n`r`n")

    $headerBytes = [System.Text.Encoding]::ASCII.GetBytes($sb.ToString())
    $Stream.Write($headerBytes, 0, $headerBytes.Length)
    if ($bodyBytes.Length -gt 0) {
        $Stream.Write($bodyBytes, 0, $bodyBytes.Length)
    }
    $Stream.Flush()
}

# Check if already running on this port
try {
    $listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, $Port)
    $listener.Start()
} catch {
    Write-Host "Sunshine Print Agent is ALREADY running on http://127.0.0.1:$Port" -ForegroundColor Yellow
    exit 0
}

$defaultPrinter = Resolve-TargetPrinter -RequestedName ''
Write-Host "=====================================================" -ForegroundColor Cyan
Write-Host "  SUNSHINE ERP - LOCAL LABEL PRINT AGENT" -ForegroundColor Green
Write-Host "=====================================================" -ForegroundColor Cyan
Write-Host "  Listening : http://127.0.0.1:$Port"
Write-Host "  Printer   : $defaultPrinter" -ForegroundColor Yellow
Write-Host "  Paper     : 100 x 65 mm (Sheet3 Extra Bold)"
Write-Host "  Status    : READY (Minimize window, do not close)" -ForegroundColor Green
Write-Host "=====================================================" -ForegroundColor Cyan

try {
    while ($true) {
        $client = $listener.AcceptTcpClient()
        try {
            $client.ReceiveTimeout = 5000
            $client.SendTimeout = 10000
            $stream = $client.GetStream()

            # Read HTTP request headers up to \r\n\r\n
            $mem = New-Object System.IO.MemoryStream
            $buf = New-Object byte[] 4096
            $headerEndIdx = -1

            while ($true) {
                $bytesRead = $stream.Read($buf, 0, $buf.Length)
                if ($bytesRead -le 0) { break }
                $mem.Write($buf, 0, $bytesRead)
                $rawStr = [System.Text.Encoding]::UTF8.GetString($mem.ToArray())
                $idx = $rawStr.IndexOf("`r`n`r`n")
                if ($idx -ge 0) {
                    $headerEndIdx = $idx
                    break
                }
                if ($mem.Length -gt 65536) { break }
            }

            if ($headerEndIdx -lt 0) {
                $client.Close()
                continue
            }

            $allBytes = $mem.ToArray()
            $headerText = [System.Text.Encoding]::ASCII.GetString($allBytes, 0, $headerEndIdx)
            $headerLines = $headerText -split "`r`n"
            $requestLine = $headerLines[0] -split ' '
            $method = $requestLine[0].ToUpper()
            $path = ($requestLine[1] -split '\?')[0]

            $origin = ''
            $contentLength = 0
            for ($h = 1; $h -lt $headerLines.Length; $h++) {
                $colon = $headerLines[$h].IndexOf(':')
                if ($colon -gt 0) {
                    $hk = $headerLines[$h].Substring(0, $colon).Trim().ToLower()
                    $hv = $headerLines[$h].Substring($colon + 1).Trim()
                    if ($hk -eq 'origin') { $origin = $hv }
                    elseif ($hk -eq 'content-length') { [int]::TryParse($hv, [ref]$contentLength) | Out-Null }
                }
            }

            # Read remaining HTTP body bytes if Content-Length > already buffered
            $bodyOffset = $headerEndIdx + 4
            $bodyBytes = New-Object byte[] $contentLength
            $alreadyHave = [Math]::Min($contentLength, $allBytes.Length - $bodyOffset)
            if ($alreadyHave -gt 0) {
                [Array]::Copy($allBytes, $bodyOffset, $bodyBytes, 0, $alreadyHave)
            }
            $totalBodyRead = $alreadyHave
            while ($totalBodyRead -lt $contentLength) {
                $n = $stream.Read($bodyBytes, $totalBodyRead, ($contentLength - $totalBodyRead))
                if ($n -le 0) { break }
                $totalBodyRead += $n
            }
            $bodyText = if ($totalBodyRead -gt 0) { [System.Text.Encoding]::UTF8.GetString($bodyBytes, 0, $totalBodyRead) } else { '' }

            if ($method -eq 'OPTIONS') {
                Send-HttpResponse -Stream $stream -StatusCode 204 -StatusText 'No Content' -OriginHeader $origin
            }
            elseif ($method -eq 'GET' -and ($path -eq '/status' -or $path -eq '/')) {
                $printers = @(Get-InstalledPrinterList)
                $defP = Resolve-TargetPrinter -RequestedName ''
                $json = @{
                    ok = $true
                    agent = 'Sunshine Print Agent'
                    version = '1.0.0'
                    defaultPrinter = $defP
                    printers = $printers
                } | ConvertTo-Json -Depth 4 -Compress
                Send-HttpResponse -Stream $stream -StatusCode 200 -StatusText 'OK' -OriginHeader $origin -BodyJson $json
            }
            elseif ($method -eq 'POST' -and $path -eq '/print') {
                try {
                    $payload = $bodyText | ConvertFrom-Json
                    $labelsArr = @($payload.labels)
                    if ($labelsArr.Count -eq 0) {
                        $errJson = @{ ok = $false; error = 'No labels provided.' } | ConvertTo-Json -Compress
                        Send-HttpResponse -Stream $stream -StatusCode 400 -StatusText 'Bad Request' -OriginHeader $origin -BodyJson $errJson
                    } else {
                        $wMm = if ($payload.widthMm) { [double]$payload.widthMm } else { 100.0 }
                        $hMm = if ($payload.heightMm) { [double]$payload.heightMm } else { 65.0 }
                        $jCode = if ($payload.jobCode) { [string]$payload.jobCode } else { 'Job' }
                        $pName = if ($payload.printerName) { [string]$payload.printerName } else { '' }

                        $ts = Get-Date -Format 'HH:mm:ss'
                        Write-Host "[$ts] Printing $($labelsArr.Count) label(s) for $jCode..." -NoNewline
                        $res = Invoke-PrintBatch -Labels $labelsArr -PrinterName $pName -WidthMm $wMm -HeightMm $hMm -JobCode $jCode
                        Write-Host " DONE ($($res.printer) / $($res.paper))" -ForegroundColor Green

                        $resJson = $res | ConvertTo-Json -Compress
                        Send-HttpResponse -Stream $stream -StatusCode 200 -StatusText 'OK' -OriginHeader $origin -BodyJson $resJson
                    }
                } catch {
                    $errMsg = $_.Exception.Message
                    Write-Host " ERROR: $errMsg" -ForegroundColor Red
                    $errJson = @{ ok = $false; error = $errMsg } | ConvertTo-Json -Compress
                    Send-HttpResponse -Stream $stream -StatusCode 500 -StatusText 'Internal Server Error' -OriginHeader $origin -BodyJson $errJson
                }
            }
            else {
                $nfJson = @{ ok = $false; error = 'Not found' } | ConvertTo-Json -Compress
                Send-HttpResponse -Stream $stream -StatusCode 404 -StatusText 'Not Found' -OriginHeader $origin -BodyJson $nfJson
            }
        } catch {
            Write-Host "Request error: $($_.Exception.Message)" -ForegroundColor Red
        } finally {
            $client.Close()
        }
    }
} finally {
    $listener.Stop()
}
