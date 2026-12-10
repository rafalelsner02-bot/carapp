# Local server for Family Car Log: serves index.html and stores data in data\carlog.json
# Run via start.bat (Windows PowerShell 5.1, no installs needed). Listens on localhost only.
$port = 8765
$root = $PSScriptRoot
$dataDir = Join-Path $root 'data'
$dbFile = Join-Path $dataDir 'carlog.json'
New-Item -ItemType Directory -Force -Path $dataDir | Out-Null

$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("http://localhost:$port/")
try { $listener.Start() } catch { Write-Host "Cannot start on port $port (already running?): $_"; Read-Host 'Press Enter'; exit 1 }
Write-Host "Family Car Log running at http://localhost:$port/  (data: $dbFile)"
Write-Host 'Close this window to stop the server.'
Start-Process "http://localhost:$port/"

function Send($ctx, [int]$code, [string]$type, [byte[]]$bytes) {
  $r = $ctx.Response
  $r.StatusCode = $code
  $r.ContentType = $type
  $r.Headers.Add('Cache-Control', 'no-store')
  $r.ContentLength64 = $bytes.Length
  $r.OutputStream.Write($bytes, 0, $bytes.Length)
  $r.OutputStream.Close()
}
$utf8 = New-Object System.Text.UTF8Encoding($false)

while ($listener.IsListening) {
  $ctx = $listener.GetContext()
  try {
    $req = $ctx.Request
    $path = $req.Url.AbsolutePath
    if ($path -eq '/' -or $path -eq '/index.html') {
      Send $ctx 200 'text/html; charset=utf-8' ([IO.File]::ReadAllBytes((Join-Path $root 'index.html')))
    }
    elseif ($path -eq '/api/data' -and $req.HttpMethod -eq 'GET') {
      $txt = if (Test-Path $dbFile) { [IO.File]::ReadAllText($dbFile, $utf8) } else { 'null' }
      Send $ctx 200 'application/json; charset=utf-8' ($utf8.GetBytes($txt))
    }
    elseif ($path -eq '/api/data' -and $req.HttpMethod -eq 'PUT') {
      $origin = $req.Headers['Origin']
      if ($origin -and $origin -ne "http://localhost:$port") { Send $ctx 403 'text/plain' ($utf8.GetBytes('forbidden')); continue }
      $sr = New-Object IO.StreamReader($req.InputStream, $utf8)
      $body = $sr.ReadToEnd()
      $ok = $false
      try { $o = $body | ConvertFrom-Json; $ok = ($null -ne $o.vehicles) } catch {}
      if (-not $ok) { Send $ctx 400 'text/plain' ($utf8.GetBytes('invalid data')); continue }
      $tmp = "$dbFile.tmp"
      [IO.File]::WriteAllText($tmp, $body, $utf8)
      if (Test-Path $dbFile) { Copy-Item $dbFile "$dbFile.bak" -Force }
      Move-Item $tmp $dbFile -Force
      Send $ctx 200 'application/json' ($utf8.GetBytes('{"ok":true}'))
    }
    else { Send $ctx 404 'text/plain' ($utf8.GetBytes('not found')) }
  } catch {
    try { Send $ctx 500 'text/plain' ($utf8.GetBytes("error: $_")) } catch {}
  }
}
