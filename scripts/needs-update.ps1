# Entscheidet, ob ein geplanter Lauf die Daten neu holen soll.
# Ja, wenn: einer der 4 festen Termine am Tag, oder ein Qualifying/Sprint/Rennen vor kurzem
# zu Ende gegangen ist (dann kommen die Ergebnisse). Ausgabe: run=true/false für GitHub Actions.
param([string]$Root = (Split-Path -Parent $PSScriptRoot), [string]$At = '')

$now = if ($At) { [DateTimeOffset]::Parse($At).UtcDateTime } else { [DateTime]::UtcNow }
$run = $false
$why = 'nichts zu tun'

# Feste Läufe: 04, 10, 16, 22 Uhr UTC (erster Lauf der Stunde)
if (@(4, 10, 16, 22) -contains $now.Hour -and $now.Minute -lt 20) { $run = $true; $why = 'fester Termin' }

function To-UtcDate($v) {
  if ($v -is [datetime]) { if ($v.Kind -eq 'Local') { return $v.ToUniversalTime() } return [DateTime]::SpecifyKind($v, 'Utc') }
  return [DateTimeOffset]::Parse([string]$v, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeUniversal).UtcDateTime
}

if (-not $run) {
  $file = Join-Path $Root 'data/events.json'
  $data = [IO.File]::ReadAllText($file, [Text.Encoding]::UTF8) | ConvertFrom-Json
  $wanted = @('quali', 'sprintquali', 'sprint', 'race', 'weekend')
  foreach ($ev in $data.events) {
    $sessions = @($ev.sessions | Where-Object { $_ })
    if (-not $sessions.Count) { $sessions = @([pscustomobject]@{ name = 'Rennwochenende'; type = 'weekend'; start = $ev.start; end = $ev.end; allDay = $true }) }
    foreach ($s in $sessions) {
      if ($wanted -notcontains $s.type) { continue }
      if ($s.allDay) {
        # Ohne Uhrzeit: am letzten Tag ab Nachmittag bis zum nächsten Morgen, stündlich
        $day = (To-UtcDate $s.end).Date
        $from = $day.AddHours(13); $to = $day.AddHours(28)
        if ($now -ge $from -and $now -le $to -and $now.Minute -lt 20) { $run = $true; $why = "$($ev.series) $($ev.name) – $($s.name)" }
      } else {
        $start = To-UtcDate $s.start; $end = To-UtcDate $s.end
        if ($end -le $start) { $end = $start.AddHours($(if ($s.type -eq 'race') { 2 } else { 1 })) }
        # Ergebnisse kommen meist 10–90 Minuten nach dem Ende; bis 4 Std. danach weiter prüfen
        if ($now -ge $end.AddMinutes(5) -and $now -le $end.AddHours(4)) { $run = $true; $why = "$($ev.series) $($ev.name) – $($s.name)" }
      }
      if ($run) { break }
    }
    if ($run) { break }
  }
}

Write-Host "Aktualisieren: $run ($why)"
if ($env:GITHUB_OUTPUT) { "run=$($run.ToString().ToLower())" | Out-File -FilePath $env:GITHUB_OUTPUT -Append -Encoding utf8 }
