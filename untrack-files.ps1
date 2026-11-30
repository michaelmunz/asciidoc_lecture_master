<#
.SYNOPSIS
    Entfernt in mehreren Repositories folgende Dateien aus Git, behaelt sie aber lokal:
      - alles unter out/
      - *.html direkt unter modules/ (nicht rekursiv)
    Beide Eintraege werden in die .gitignore aufgenommen.
    Ablauf pro Repo: git pull -> untracken -> .gitignore -> commit -> git push

.PARAMETER DryRun
    Zeigt nur an, was passieren wuerde. Es wird nichts geaendert, committet oder gepusht
    (ausser dem initialen git pull).

.EXAMPLE
    .\untrack-files.ps1 -DryRun
    .\untrack-files.ps1
#>
param(
    [switch]$DryRun
)

# ------------------------------------------------------------------
# Hier die Pfade der Repositories eintragen
# ------------------------------------------------------------------
$Repos = @(
    "C:\Users\mmunz\Documents\Lehre\IAML\IAML_lab",
    "C:\Users\mmunz\Documents\Lehre\IAML\IAML_lecture",
    "C:\Users\mmunz\Documents\Lehre\SOMD\SOMD_lab",
    "C:\Users\mmunz\Documents\Lehre\SOMD\SOMD_lecture",
    "C:\Users\mmunz\Documents\Lehre\SOMD\SOMD_projects",
    "C:\Users\mmunz\Documents\Lehre\SOTE2\SOTE2_exam",
    "C:\Users\mmunz\Documents\Lehre\SOTE2\SOTE2_lab",
    "C:\Users\mmunz\Documents\Lehre\SOTE2\SOTE2_lecture",
    "C:\Users\mmunz\Documents\Lehre\MALE\MALE_lab",
    "C:\Users\mmunz\Documents\Lehre\MALE\MALE_lecture"
)

$CommitMessage   = "Stop tracking out/ and modules/*.html, add to .gitignore"
$IgnoreEntries   = @("/out/", "/modules/*.html", "*.doc.xml")   # * matcht in .gitignore kein '/', also nicht rekursiv
$Utf8NoBom       = New-Object System.Text.UTF8Encoding($false)

# git gibt Dateinamen als UTF-8 aus. Windows PowerShell 5.1 dekodiert die Ausgabe
# nativer Programme aber mit der Konsolen-Codepage (z.B. 850) -> Umlaute in Dateinamen
# (z.B. "datensaetze" mit ae als Umlaut) werden zerstoert und "git rm" findet die Datei
# nicht ("pathspec ... did not match any files"). Daher auf UTF-8 umstellen.
$PrevConsoleEncoding      = [Console]::OutputEncoding
[Console]::OutputEncoding = $Utf8NoBom
$OutputEncoding           = $Utf8NoBom

function Invoke-Git {
    param([Parameter(ValueFromRemainingArguments = $true)][string[]]$GitArgs)
    $output = & git @GitArgs 2>&1
    return [pscustomobject]@{
        Ok     = ($LASTEXITCODE -eq 0)
        Output = ($output | Out-String).Trim()
    }
}

function Add-GitIgnoreEntries {
    param([string]$RepoRoot, [string[]]$Entries)

    $path     = Join-Path $RepoRoot ".gitignore"
    $content  = if (Test-Path $path) { [System.IO.File]::ReadAllText($path) } else { "" }
    $existing = $content -split "\r?\n" | ForEach-Object { $_.Trim() }
    $missing  = $Entries | Where-Object { $existing -notcontains $_ }

    if (-not $missing) { return @() }

    if (-not $DryRun) {
        $toAppend = ""
        if ($content.Length -gt 0 -and -not $content.EndsWith("`n")) { $toAppend += "`n" }
        $toAppend += ($missing -join "`n") + "`n"
        [System.IO.File]::AppendAllText($path, $toAppend, $Utf8NoBom)
    }
    return $missing
}

$summary = @()

foreach ($repo in $Repos) {
    Write-Host ""
    Write-Host "=== $repo ===" -ForegroundColor Cyan

    if (-not (Test-Path $repo)) {
        Write-Host "  Pfad existiert nicht - uebersprungen." -ForegroundColor Red
        $summary += [pscustomobject]@{ Repo = $repo; Status = "Pfad fehlt" }
        continue
    }

    Push-Location $repo
    try {
        $root = Invoke-Git rev-parse --show-toplevel
        if (-not $root.Ok) {
            Write-Host "  Kein Git-Repository - uebersprungen." -ForegroundColor Red
            $summary += [pscustomobject]@{ Repo = $repo; Status = "Kein Git-Repo" }
            continue
        }
        Set-Location $root.Output

        # Bereits gestagte Aenderungen wuerden sonst mitcommittet
        & git diff --cached --quiet
        if ($LASTEXITCODE -ne 0) {
            Write-Host "  Es gibt bereits gestagte Aenderungen - uebersprungen." -ForegroundColor Yellow
            $summary += [pscustomobject]@{ Repo = $repo; Status = "Gestagte Aenderungen vorhanden" }
            continue
        }

        # 1. Pull
        Write-Host "  git pull ..."
        $pull = Invoke-Git pull --ff-only
        if (-not $pull.Ok) {
            Write-Host "  git pull fehlgeschlagen:`n$($pull.Output)" -ForegroundColor Red
            $summary += [pscustomobject]@{ Repo = $repo; Status = "Pull fehlgeschlagen" }
            continue
        }

        # 2. Getrackte Dateien ermitteln
        $tracked  = (& git -c core.quotepath=off ls-files) -split "`n" | Where-Object { $_ }
        $toRemove = @($tracked | Where-Object {
            $_ -like "out/*" -or $_ -match '^modules/[^/]+\.html$'
        })

        if ($toRemove.Count -gt 0) {
            Write-Host "  Aus Git entfernen ($($toRemove.Count) Dateien):"
            $toRemove | ForEach-Object { Write-Host "    $_" }
            if (-not $DryRun) {
                $failed = $false
                # in Bloecken, damit die Kommandozeile nicht zu lang wird
                for ($i = 0; $i -lt $toRemove.Count; $i += 100) {
                    $chunk = $toRemove[$i..([Math]::Min($i + 99, $toRemove.Count - 1))]
                    $rm = Invoke-Git rm --cached --quiet -- @chunk
                    if (-not $rm.Ok) { Write-Host "  git rm fehlgeschlagen:`n$($rm.Output)" -ForegroundColor Red; $failed = $true; break }
                }
                if ($failed) {
                    & git reset --quiet
                    $summary += [pscustomobject]@{ Repo = $repo; Status = "git rm fehlgeschlagen" }
                    continue
                }
            }
        } else {
            Write-Host "  Keine getrackten Dateien unter out/ oder modules/*.html."
        }

        # 3. .gitignore
        $added = Add-GitIgnoreEntries -RepoRoot (Get-Location).Path -Entries $IgnoreEntries
        if ($added) {
            Write-Host "  .gitignore ergaenzt: $($added -join ', ')"
            if (-not $DryRun) { [void](Invoke-Git add .gitignore) }
        }

        if ($DryRun) {
            $summary += [pscustomobject]@{ Repo = $repo; Status = "DryRun: $($toRemove.Count) Dateien, $(@($added).Count) Ignore-Eintraege" }
            continue
        }

        # 4. Commit (nur wenn es etwas zu committen gibt)
        & git diff --cached --quiet
        if ($LASTEXITCODE -ne 0) {
            $commit = Invoke-Git commit -m $CommitMessage
            if (-not $commit.Ok) {
                Write-Host "  Commit fehlgeschlagen:`n$($commit.Output)" -ForegroundColor Red
                $summary += [pscustomobject]@{ Repo = $repo; Status = "Commit fehlgeschlagen" }
                continue
            }
            Write-Host "  Commit erstellt."
        } else {
            Write-Host "  Nichts zu committen."
        }

        # 5. Push
        Write-Host "  git push ..."
        $push = Invoke-Git push
        if (-not $push.Ok) {
            Write-Host "  git push fehlgeschlagen:`n$($push.Output)" -ForegroundColor Red
            $summary += [pscustomobject]@{ Repo = $repo; Status = "Push fehlgeschlagen" }
            continue
        }

        Write-Host "  Fertig." -ForegroundColor Green
        $summary += [pscustomobject]@{ Repo = $repo; Status = "OK ($($toRemove.Count) Dateien entfernt)" }
    }
    finally {
        Pop-Location
    }
}

Write-Host ""
Write-Host "=== Zusammenfassung ===" -ForegroundColor Cyan
$summary | Format-Table -AutoSize

[Console]::OutputEncoding = $PrevConsoleEncoding