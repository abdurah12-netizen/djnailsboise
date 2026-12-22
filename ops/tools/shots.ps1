# Screenshots of the booking calendar and DJ's dashboard in demo mode (?demo=1), using headless Edge
# driven over the DevTools protocol. No Node needed.
#   powershell -ExecutionPolicy Bypass -File ops\tools\shots.ps1 [-Widths 500,1200] [-Only public|booking|phone|admin|brand] [-Prefix before]
# The "phone" part (install + notifications) also needs Python, for a local http server.
param(
  [int[]]$Widths = @(500, 1200),
  [string]$Only = '',
  [string]$Prefix = 'brand',
  [string]$Out = (Join-Path $PSScriptRoot '..\reports\grant\shots')
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$base = 'file:///' + ($root -replace '\\', '/')
New-Item -ItemType Directory -Force $Out | Out-Null
$Out = (Resolve-Path $Out).Path

$edge = 'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe'
$port = 9333
$profileDir = Join-Path $env:TEMP ('djshots-' + [guid]::NewGuid().ToString('N'))
$proc = Start-Process $edge -PassThru -ArgumentList @('--headless=new', "--remote-debugging-port=$port", "--user-data-dir=$profileDir",
  '--no-first-run', '--no-default-browser-check', '--disable-extensions', '--hide-scrollbars', '--window-size=1200,900', 'about:blank')

$ws = $null
$script:nextId = 0
$ct = [Threading.CancellationToken]::None

function Receive-Message {
  $buf = New-Object byte[] 1048576
  $ms = New-Object IO.MemoryStream
  do {
    $seg = New-Object 'ArraySegment[byte]' -ArgumentList @(, $buf)
    $r = $ws.ReceiveAsync($seg, $ct).GetAwaiter().GetResult()
    $ms.Write($buf, 0, $r.Count)
  } while (-not $r.EndOfMessage)
  [Text.Encoding]::UTF8.GetString($ms.ToArray())
}

function Invoke-Cdp([string]$method, [hashtable]$params = @{}) {
  $script:nextId++
  $id = $script:nextId
  $json = (@{ id = $id; method = $method; params = $params } | ConvertTo-Json -Depth 10 -Compress)
  $bytes = [Text.Encoding]::UTF8.GetBytes($json)
  $seg = New-Object 'ArraySegment[byte]' -ArgumentList @(, $bytes)
  [void]$ws.SendAsync($seg, [Net.WebSockets.WebSocketMessageType]::Text, $true, $ct).GetAwaiter().GetResult()
  while ($true) {
    $msg = Receive-Message
    if ($msg -match ('^\{"id":' + $id + '[,}]')) {
      if ($msg -match '"error":\{') { throw "CDP $method failed: $msg" }
      return $msg
    }
  }
}

function Invoke-Js([string]$expr) {
  $m = Invoke-Cdp 'Runtime.evaluate' @{ expression = $expr; awaitPromise = $true; returnByValue = $true }
  if ($m -match '"exceptionDetails"') { throw "JS error in: $expr`n$m" }
  return ($m | ConvertFrom-Json).result.result.value
}

function Wait-Js([string]$cond, [int]$timeoutMs = 8000) {
  $sw = [Diagnostics.Stopwatch]::StartNew()
  while ($sw.ElapsedMilliseconds -lt $timeoutMs) {
    if (Invoke-Js "!!($cond)") { return }
    Start-Sleep -Milliseconds 150
  }
  throw "Timed out waiting for: $cond"
}

function Set-Viewport([int]$w, [int]$h) {
  Invoke-Cdp 'Emulation.setDeviceMetricsOverride' @{ width = $w; height = $h; deviceScaleFactor = 1; mobile = ($w -lt 700) } | Out-Null
}

function Show-Errors {
  try { $e = Invoke-Js "(window.__errs||[]).join(' | ')" } catch { return }
  if ($e) { Write-Host "  PAGE ERRORS: $e" -ForegroundColor Red }
}

function Open-Page([string]$path, [int]$w) {
  if ($script:opened) { Show-Errors }
  $script:opened = $true
  Set-Viewport $w 900
  Invoke-Cdp 'Page.navigate' @{ url = "$base/$path" } | Out-Null
  Start-Sleep -Milliseconds 400
  Wait-Js "document.readyState==='complete'"
  Invoke-Js 'document.fonts.ready.then(()=>true)' | Out-Null
  Start-Sleep -Milliseconds 500
}

function Save-Png([string]$msg, [string]$name) {
  if ($msg -notmatch '"data":"([^"]+)"') { throw "No screenshot data for $name" }
  $file = Join-Path $Out $name
  [IO.File]::WriteAllBytes($file, [Convert]::FromBase64String($Matches[1]))
  Write-Host "  saved $name"
}

# Screenshot of one element (whole element, even below the fold).
function Save-Element([string]$selector, [string]$name, [int]$pad = 16) {
  Invoke-Js "(document.querySelector('nav')||{style:{}}).style.position='static';true" | Out-Null
  Start-Sleep -Milliseconds 300
  $r = Invoke-Js "(()=>{const r=document.querySelector('$selector').getBoundingClientRect();return {x:Math.max(0,r.left+scrollX-$pad),y:Math.max(0,r.top+scrollY-$pad),w:r.width+2*$pad,h:r.height+2*$pad}})()"
  $w = [Math]::Min($r.w, (Invoke-Js 'document.documentElement.clientWidth') - $r.x)
  $m = Invoke-Cdp 'Page.captureScreenshot' @{ format = 'png'; captureBeyondViewport = $true; clip = @{ x = $r.x; y = $r.y; width = $w; height = $r.h; scale = 1 } }
  Save-Png $m $name
}

# Screenshot of the whole page, with fixed bars where a phone would show them.
function Save-FullPage([string]$name, [int]$w) {
  Start-Sleep -Milliseconds 300
  $h = [int](Invoke-Js 'Math.max(document.documentElement.scrollHeight, 700)')
  Set-Viewport $w ([Math]::Min($h, 6000))
  Start-Sleep -Milliseconds 300
  $m = Invoke-Cdp 'Page.captureScreenshot' @{ format = 'png' }
  Save-Png $m $name
  Set-Viewport $w 900
}

function Save-Viewport([string]$name) {
  Start-Sleep -Milliseconds 300
  Save-Png (Invoke-Cdp 'Page.captureScreenshot' @{ format = 'png' }) $name
}

try {
  $target = $null
  for ($i = 0; $i -lt 50 -and -not $target; $i++) {
    try { $target = (Invoke-RestMethod "http://127.0.0.1:$port/json" -UseBasicParsing) | Where-Object { $_.type -eq 'page' } | Select-Object -First 1 } catch { Start-Sleep -Milliseconds 200 }
  }
  if (-not $target) { throw 'Edge did not start' }
  $ws = New-Object Net.WebSockets.ClientWebSocket
  [void]$ws.ConnectAsync([Uri]$target.webSocketDebuggerUrl, $ct).GetAwaiter().GetResult()
  Invoke-Cdp 'Page.enable' | Out-Null
  Invoke-Cdp 'Runtime.enable' | Out-Null
  Invoke-Cdp 'Page.addScriptToEvaluateOnNewDocument' @{ source = "window.__errs=[];addEventListener('error',e=>__errs.push(e.message));addEventListener('unhandledrejection',e=>__errs.push(String(e.reason&&e.reason.message||e.reason)))" } | Out-Null

  foreach ($w in $Widths) {
    Write-Host "Width $w"
    if (-not $Only -or $Only -eq 'public') {
      # Without Supabase or demo: must look exactly like today.
      Open-Page 'index.html' $w
      Save-Element '#calendar' "01-public-not-configured-$w.png"
      Wait-Js "document.getElementById('reviews').hidden===true"
    }
    if (-not $Only -or $Only -eq 'booking') {
      Open-Page 'index.html?demo=1' $w
      Wait-Js "document.getElementById('bk')"
      Save-Element '#calendar' "02-booking-calendar-$w.png"
      Invoke-Js @"
(()=>{const s=document.getElementById('bkSvc');s.value='Acrylic full set';s.dispatchEvent(new Event('change',{bubbles:true}));
document.querySelector('.chips input[value="Chrome or cat eye"]').click();
const days=[...document.querySelectorAll('.day.open')];days[Math.min(2,days.length-1)].click();return true})()
"@ | Out-Null
      Save-Element '#calendar' "03-booking-pick-time-$w.png"
      Invoke-Js @"
(()=>{const sl=document.querySelectorAll('.slot');sl[Math.min(1,sl.length-1)].click();
document.getElementById('bkName').value='Taylor S.';document.getElementById('bkPhone').value='208-555-0199';
document.getElementById('bkNotes').value='Almond, medium. Gel polish on now.';document.getElementById('bk').dispatchEvent(new Event('change'));return true})()
"@ | Out-Null
      Save-Element '#calendar' "04-booking-details-$w.png"
      Invoke-Js "document.getElementById('bkGo').click();true" | Out-Null
      Wait-Js "document.querySelector('#calBox .done')"
      Save-Element '#calendar' "05-booking-sent-$w.png"
      Save-Element '#gallery' "06-gallery-from-supabase-$w.png" 0
      Invoke-Js "document.getElementById('rvOpen').click();true" | Out-Null
      Save-Element '#reviews' "07-reviews-$w.png" 0
    }
    if (-not $Only -or $Only -eq 'phone') {
      # "This phone" (install + notifications) needs a secure context for the service worker, so this part
      # runs over http://127.0.0.1 with Python's built-in static server instead of file://.
      if (-not $script:srv) {
        $script:srv = Start-Process python -PassThru -WindowStyle Hidden -ArgumentList @('-I', '-m', 'http.server', '8931', '--bind', '127.0.0.1', '--directory', $root)
        Start-Sleep -Milliseconds 1200
      }
      $http = 'http://127.0.0.1:8931'
      $android = 'Mozilla/5.0 (Linux; Android 14; SM-S921U) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36'
      $iphone = 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_2 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.2 Mobile/15E148 Safari/604.1'
      function Enter-Demo([string]$ua, [string]$inject) {
        Invoke-Cdp 'Emulation.setUserAgentOverride' @{ userAgent = $ua } | Out-Null
        $sid = $null
        if ($inject) { $sid = ((Invoke-Cdp 'Page.addScriptToEvaluateOnNewDocument' @{ source = $inject }) | ConvertFrom-Json).result.identifier }
        Set-Viewport $w 900
        Invoke-Cdp 'Page.navigate' @{ url = "$http/admin.html?demo=1" } | Out-Null
        Start-Sleep -Milliseconds 400
        Wait-Js "document.readyState==='complete'"
        Invoke-Js 'document.fonts.ready.then(()=>true)' | Out-Null
        Wait-Js "!document.getElementById('signin').hidden"
        Invoke-Js "document.getElementById('email').value='dj@example.com';document.getElementById('password').value='demo';document.querySelector('#signinForm button').click();true" | Out-Null
        Wait-Js "document.querySelector('#reqList [data-approve]') && document.getElementById('pushMsg').textContent"
        if ($sid) { Invoke-Cdp 'Page.removeScriptToEvaluateOnNewDocument' @{ identifier = $sid } | Out-Null }
      }
      try { Invoke-Cdp 'Browser.grantPermissions' @{ origin = $http; permissions = @('notifications') } | Out-Null } catch { Write-Host "  (could not pre-grant notifications: $_)" }
      # Android Chrome: the browser offers installation (simulated beforeinstallprompt).
      Enter-Demo $android ''
      Invoke-Js "(()=>{const e=new Event('beforeinstallprompt');e.prompt=()=>{};e.userChoice=Promise.resolve({outcome:'accepted'});dispatchEvent(e);return true})()" | Out-Null
      Start-Sleep -Milliseconds 300
      Save-Element '#device' "20-phone-android-off-$w.png"
      Invoke-Js "document.getElementById('pushToggle').click();true" | Out-Null
      Wait-Js "document.getElementById('pushToggle').checked && !document.getElementById('pushToggle').disabled"
      Save-Element '#device' "21-phone-android-on-$w.png"
      Invoke-Js "window.scrollTo(0,0);document.querySelector('nav').style.position='';true" | Out-Null
      Invoke-Js "location.hash='calendar';true" | Out-Null
      Wait-Js "!document.getElementById('tab-calendar').hidden"
      Invoke-Js "document.getElementById('bellBtn').click();true" | Out-Null
      Wait-Js "!document.getElementById('tab-requests').hidden"
      Start-Sleep -Milliseconds 900
      Save-Viewport "23-phone-bell-jumps-here-$w.png"
      # iPhone, Safari tab (not yet on the Home Screen): Safari tabs have no PushManager and never offer an install prompt.
      Enter-Demo $iphone "delete window.PushManager;addEventListener('beforeinstallprompt',e=>{e.preventDefault();e.stopImmediatePropagation()},true);"
      Save-Element '#device' "22-phone-iphone-safari-$w.png"
      Invoke-Cdp 'Emulation.setUserAgentOverride' @{ userAgent = '' } | Out-Null
    }
    if ($Only -eq 'brand') {
      # Brand check (logo and colours): home top, services, Visit, footer, admin sign-in and a tab.
      # Run with -Prefix before / after.
      Open-Page 'index.html' $w
      Save-Viewport "$Prefix-01-home-top-$w.png"
      Save-Element '#menu' "$Prefix-02-services-$w.png" 0
      Save-Element '#visit' "$Prefix-03-visit-$w.png" 0
      Save-Element 'body>footer' "$Prefix-04-footer-$w.png" 0
      Open-Page 'admin.html?demo=1' $w
      Wait-Js "!document.getElementById('signin').hidden"
      Save-Viewport "$Prefix-05-admin-sign-in-$w.png"
      Invoke-Js "document.getElementById('email').value='dj@example.com';document.getElementById('password').value='demo';document.querySelector('#signinForm button').click();true" | Out-Null
      Wait-Js "document.querySelector('#reqList [data-approve]')"
      Save-Viewport "$Prefix-06-admin-requests-$w.png"
    }
    if (-not $Only -or $Only -eq 'admin') {
      Open-Page 'admin.html?demo=1' $w
      Wait-Js "!document.getElementById('signin').hidden"
      Save-Viewport "10-admin-sign-in-$w.png"
      Invoke-Js "document.getElementById('email').value='dj@example.com';document.getElementById('password').value='demo';document.querySelector('#signinForm button').click();true" | Out-Null
      Wait-Js "document.querySelector('#reqList [data-approve]')"
      Save-FullPage "11-admin-requests-$w.png" $w
      Invoke-Js "document.querySelector('#reqList [data-approve]').click();true" | Out-Null
      Wait-Js "document.getElementById('sheet').open"
      Save-Viewport "12-admin-approve-text-$w.png"
      Invoke-Js "document.querySelector('#sheet [data-i]').click();true" | Out-Null
      Invoke-Js "document.querySelector('#reqList [data-decline]').click();true" | Out-Null
      Wait-Js "document.getElementById('sheet').open"
      Save-Viewport "13-admin-decline-$w.png"
      Invoke-Js "document.querySelectorAll('#sheet [data-i]')[2].click();true" | Out-Null
      foreach ($tab in 'calendar', 'hours', 'photos', 'reviews') {
        Invoke-Js "location.hash='$tab';true" | Out-Null
        Wait-Js "!document.getElementById('tab-$tab').hidden"
        Start-Sleep -Milliseconds 400
        $n = @{ calendar = 14; hours = 15; photos = 16; reviews = 17 }[$tab]
        Save-FullPage "$n-admin-$tab-$w.png" $w
      }
    }
  }
  Show-Errors
}
finally {
  if ($ws) { $ws.Dispose() }
  if ($script:srv -and -not $script:srv.HasExited) { Stop-Process -Id $script:srv.Id -Force }
  if ($proc -and -not $proc.HasExited) { Stop-Process -Id $proc.Id -Force }
  Get-CimInstance Win32_Process -Filter "Name='msedge.exe'" | Where-Object { $_.CommandLine -like "*$profileDir*" } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
  Start-Sleep -Milliseconds 500
  Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
}
