# ============================================================
#  Bloqueur - popups, Internet et demarrage (Windows)
#  - Ferme automatiquement les popups choisies des applications
#  - Coupe Internet a une application (case a cocher, Pare-feu Windows)
#  - Peut interdire le lancement d'une application
#  - Gere les applis, services et taches lances au demarrage
#  - Mise a jour depuis GitHub
#  Lancer via "Lancer Bloqueur.bat".
# ============================================================
param([switch]$Demarrage, [switch]$Attendre)

$Version = "3.1.0"
$Depot   = "Pierro0871/Popupblocker"
$Branche = "main"
$ProgressPreference = "SilentlyContinue"

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$LogErr = Join-Path $PSScriptRoot "erreur.log"
trap {
    "$(Get-Date)  $_`n$($_.ScriptStackTrace)" | Add-Content $LogErr
    [System.Windows.Forms.MessageBox]::Show("Erreur : $_`n`nDetails dans erreur.log", "Bloqueur") | Out-Null
    exit 1
}

function Arguments-Lancement($extra = "") {
    "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File `"$PSCommandPath`" $extra"
}

# Droits administrateur (necessaires pour le Pare-feu)
$estAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $estAdmin) {
    Start-Process powershell.exe -Verb RunAs -ArgumentList (Arguments-Lancement $(if ($Demarrage) { "-Demarrage" } else { "" }))
    exit
}

# Une seule copie du programme a la fois
$mutex = New-Object Threading.Mutex($false, "Global\BloqueurPopupsInternet")
$acquis = $false
try { $acquis = $mutex.WaitOne($(if ($Attendre) { 20000 } else { 0 })) }
catch [Threading.AbandonedMutexException] { $acquis = $true }
if (-not $acquis) {
    if (-not $Demarrage) {
        [System.Windows.Forms.MessageBox]::Show("Le Bloqueur est deja lance (icone bouclier pres de l'horloge).", "Bloqueur") | Out-Null
    }
    exit
}

[System.Windows.Forms.Application]::EnableVisualStyles()
# Toute erreur dans un bouton : message clair + erreur.log, sans planter
[Windows.Forms.Application]::SetUnhandledExceptionMode([Windows.Forms.UnhandledExceptionMode]::CatchException)
[Windows.Forms.Application]::add_ThreadException({
    param($s, $e)
    $ex = $e.Exception; while ($ex.InnerException) { $ex = $ex.InnerException }
    "$(Get-Date)  $($ex.Message)`n$($ex.StackTrace)`n$($e.Exception)" | Add-Content $LogErr
    [Windows.Forms.MessageBox]::Show("Erreur : $($ex.Message)`n`nDetails dans erreur.log", "Bloqueur") | Out-Null
})

Add-Type @"
using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public class Win {
    public delegate bool EnumProc(IntPtr h, IntPtr p);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
    [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr h, int a, ref int v, int s);
    public static List<IntPtr> Visibles() {
        var l = new List<IntPtr>();
        EnumWindows(delegate(IntPtr h, IntPtr p) { if (IsWindowVisible(h)) l.Add(h); return true; }, IntPtr.Zero);
        return l;
    }
    public static string Titre(IntPtr h) { var s = new StringBuilder(512); GetWindowText(h, s, 512); return s.ToString(); }
    public static string Classe(IntPtr h) { var s = new StringBuilder(256); GetClassName(h, s, 256); return s.ToString(); }
    public static string Taille(IntPtr h) { RECT r; GetWindowRect(h, out r); return (r.R - r.L) + "x" + (r.B - r.T); }
    public static int Largeur(IntPtr h) { RECT r; GetWindowRect(h, out r); return r.R - r.L; }
    public static uint Pid(IntPtr h) { uint p; GetWindowThreadProcessId(h, out p); return p; }
    public static void TitreSombre(IntPtr h, bool on) {
        int v = on ? 1 : 0;
        try { if (DwmSetWindowAttribute(h, 20, ref v, 4) != 0) DwmSetWindowAttribute(h, 19, ref v, 4); } catch {}
    }
}
"@

# ---------------- Historique ----------------
$HistPath = Join-Path $PSScriptRoot "historique.log"
function Journal($type, $texte) {
    try { "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')`t$type`t$texte" | Add-Content $HistPath -Encoding UTF8 } catch {}
}
if ((Test-Path $HistPath) -and (Get-Item $HistPath).Length -gt 1MB) {
    $garder = Get-Content $HistPath -Tail 3000 -Encoding UTF8
    $garder | Set-Content $HistPath -Encoding UTF8
}

# ---------------- Configuration ----------------
# Apps : Processus (nom sans .exe), Chemin (.exe), Internet, Interdite, Popups (liste de {Titre, Classe})
# Options : ProtegerPrincipale, Theme ("clair" / "sombre"), MajAuto, NePasInstaller
$CfgPath = Join-Path $PSScriptRoot "config.json"

function Nouvelle-App($proc, $chemin = "") {
    @{ Processus = [string]$proc; Chemin = [string]$chemin; Internet = $false; Interdite = $false; Popups = @() }
}
function Charger-Config($chemin) {
    $c = @{ Apps = @(); Options = @{ ProtegerPrincipale = $true; Theme = "clair"; MajAuto = $true; NePasInstaller = $false } }
    if (-not (Test-Path $chemin)) { return $c }
    $j = Get-Content $chemin -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($j.Options) {
        if ($null -ne $j.Options.ProtegerPrincipale) { $c.Options.ProtegerPrincipale = [bool]$j.Options.ProtegerPrincipale }
        if ($j.Options.Theme) { $c.Options.Theme = [string]$j.Options.Theme }
        if ($null -ne $j.Options.MajAuto) { $c.Options.MajAuto = [bool]$j.Options.MajAuto }
        if ($null -ne $j.Options.NePasInstaller) { $c.Options.NePasInstaller = [bool]$j.Options.NePasInstaller }
    }
    if ($j.Apps) {
        $c.Apps = @(foreach ($a in @($j.Apps)) {
            if (-not $a) { continue }
            $app = Nouvelle-App $a.Processus $a.Chemin
            $app.Internet = [bool]$a.Internet
            $app.Interdite = [bool]$a.Interdite
            $app.Popups = @(foreach ($p in @($a.Popups)) { if ($p) { @{ Titre = [string]$p.Titre; Classe = [string]$p.Classe } } })
            $app
        })
    } else {
        # Ancien format (v1) : on convertit
        foreach ($p in @($j.Popups)) {
            if (-not $p) { continue }
            $app = $c.Apps | Where-Object { $_.Processus -ieq $p.Processus } | Select-Object -First 1
            if (-not $app) { $app = Nouvelle-App $p.Processus; $c.Apps += $app }
            $app.Popups += @{ Titre = [string]$p.Titre; Classe = [string]$p.Classe }
        }
        foreach ($chem in @($j.Internet)) {
            if (-not $chem) { continue }
            $nom = [IO.Path]::GetFileNameWithoutExtension($chem)
            $app = $c.Apps | Where-Object { $_.Processus -ieq $nom } | Select-Object -First 1
            if (-not $app) { $app = Nouvelle-App $nom; $c.Apps += $app }
            $app.Chemin = [string]$chem; $app.Internet = $true
        }
    }
    $c
}
$Cfg = Charger-Config $CfgPath
function Sauver { $Cfg | ConvertTo-Json -Depth 6 | Set-Content $CfgPath -Encoding UTF8 }

# ---------------- Installation dans un dossier dedie ----------------
$DossierInstall = Join-Path $env:ProgramFiles "Bloqueur"
function Creer-Raccourci($chemin) {
    $sh = New-Object -ComObject WScript.Shell
    $r = $sh.CreateShortcut($chemin)
    $r.TargetPath = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
    $r.Arguments = "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File `"$DossierInstall\BloqueurApp.ps1`""
    $r.WorkingDirectory = $DossierInstall
    $r.IconLocation = "$env:SystemRoot\System32\imageres.dll,101"
    $r.WindowStyle = 7
    $r.Description = "Bloqueur - popups, Internet et demarrage"
    $r.Save()
}
function Installer-Bloqueur {
    New-Item $DossierInstall -ItemType Directory -Force | Out-Null
    Copy-Item $PSCommandPath (Join-Path $DossierInstall "BloqueurApp.ps1") -Force
    $bat = Join-Path $PSScriptRoot "Lancer Bloqueur.bat"
    if (Test-Path $bat) { Copy-Item $bat $DossierInstall -Force }
    foreach ($fic in "config.json", "historique.log") {
        $src = Join-Path $PSScriptRoot $fic
        if (Test-Path $src) { Move-Item $src (Join-Path $DossierInstall $fic) -Force }
    }
    Creer-Raccourci (Join-Path ([Environment]::GetFolderPath("Desktop")) "Bloqueur.lnk")
    Creer-Raccourci (Join-Path ([Environment]::GetFolderPath("Programs")) "Bloqueur.lnk")
}
if (-not $Demarrage -and -not $Cfg.Options.NePasInstaller -and
    ($PSScriptRoot.TrimEnd('\') -ne $DossierInstall.TrimEnd('\'))) {
    $rep = [Windows.Forms.MessageBox]::Show(
        "Installer le Bloqueur dans son propre dossier ?`n`n$DossierInstall`n`n" +
        "Tes reglages y seront deplaces, et des raccourcis seront crees sur le Bureau et dans le menu Demarrer. " +
        "Tu pourras ensuite supprimer le dossier actuel :`n$PSScriptRoot",
        "Installation", "YesNoCancel", "Question")
    if ($rep -eq "Yes") {
        Installer-Bloqueur
        try { $mutex.ReleaseMutex() } catch {}
        Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File `"$DossierInstall\BloqueurApp.ps1`" -Attendre"
        [Windows.Forms.MessageBox]::Show("Bloqueur installe dans :`n$DossierInstall`n`nUtilise maintenant le raccourci Bloqueur du Bureau.", "Installation") | Out-Null
        exit
    }
    if ($rep -eq "No") {
        $Cfg.Options.NePasInstaller = $true
        $Cfg | ConvertTo-Json -Depth 6 | Set-Content $CfgPath -Encoding UTF8
    }
}

function NomProcessus($procId) {
    $p = Get-Process -Id $procId -ErrorAction SilentlyContinue
    if ($p) { $p.ProcessName } else { "" }
}
function CheminProcessus($procId) {
    $p = Get-Process -Id $procId -ErrorAction SilentlyContinue
    if ($p) { [string]$p.Path } else { "" }
}
function Msg($texte, $titre = "Bloqueur") { [Windows.Forms.MessageBox]::Show($texte, $titre) | Out-Null }
function Question($texte, $titre = "Bloqueur") { [Windows.Forms.MessageBox]::Show($texte, $titre, "YesNo", "Question") -eq "Yes" }

# ---------------- Pare-feu ----------------
$Groupe      = "BloqueurPerso"
$GroupeAdobe = "BloqueurAdobe"
function Bloquer-Exe($chemin) {
    Remove-NetFirewallRule -DisplayName "Bloque - $chemin" -ErrorAction SilentlyContinue
    foreach ($dir in "Outbound", "Inbound") {
        New-NetFirewallRule -DisplayName "Bloque - $chemin" -Group $Groupe -Direction $dir `
            -Program $chemin -Action Block -Profile Any | Out-Null
    }
}
function Debloquer-Exe($chemin) {
    if ($chemin) { Remove-NetFirewallRule -DisplayName "Bloque - $chemin" -ErrorAction SilentlyContinue }
}
# Trouve le .exe de l'appli (enregistre, sinon processus ouvert, sinon on demande)
function Trouver-Chemin($app) {
    if ($app.Chemin -and (Test-Path $app.Chemin)) { return $app.Chemin }
    $p = Get-Process -Name $app.Processus -ErrorAction SilentlyContinue | Where-Object { $_.Path } | Select-Object -First 1
    if ($p) { return [string]$p.Path }
    $o = New-Object Windows.Forms.OpenFileDialog
    $o.Title = "Ou se trouve le programme de $($app.Processus) ?"; $o.Filter = "Programmes (*.exe)|*.exe"
    if ($o.ShowDialog() -eq "OK") { return $o.FileName }
    ""
}
# Applique l'etat Internet d'une appli. Renvoie $false si impossible.
function Appliquer-Internet($app, [bool]$couper) {
    if ($couper) {
        $chem = Trouver-Chemin $app
        if (-not $chem) { return $false }
        Bloquer-Exe $chem
        $app.Chemin = $chem; $app.Internet = $true
        Journal "Internet" "Coupe pour $($app.Processus)"
    } else {
        Debloquer-Exe $app.Chemin
        $app.Internet = $false
        Journal "Internet" "Rendu a $($app.Processus)"
    }
    $true
}
# Si le programme a ete ferme pendant une pause, on remet les regles en route
Enable-NetFirewallRule -Group $Groupe -ErrorAction SilentlyContinue
Enable-NetFirewallRule -Group $GroupeAdobe -ErrorAction SilentlyContinue

# ---------------- Tout Adobe ----------------
function Dossiers-Adobe {
    @("$env:ProgramFiles\Adobe", "${env:ProgramFiles(x86)}\Adobe",
      "$env:ProgramFiles\Common Files\Adobe", "${env:ProgramFiles(x86)}\Common Files\Adobe") |
        Where-Object { $_ -and (Test-Path $_) } | Select-Object -Unique
}
function Nb-Regles-Adobe { @(Get-NetFirewallRule -Group $GroupeAdobe -ErrorAction SilentlyContinue).Count }
function Couper-Adobe {
    $dossiers = @(Dossiers-Adobe)
    if (-not $dossiers.Count) { Msg "Aucun dossier Adobe trouve dans Program Files."; return }
    $form.Cursor = "WaitCursor"
    $exes = @(Get-ChildItem -Path $dossiers -Recurse -Filter *.exe -File -ErrorAction SilentlyContinue |
              Select-Object -ExpandProperty FullName -Unique)
    $form.Cursor = "Default"
    if (-not $exes.Count) { Msg "Aucun programme Adobe trouve."; return }
    if (-not (Question ("$($exes.Count) programmes Adobe trouves.`n`nLeur couper Internet a tous ?`n`n" +
        "Attention : Adobe peut alors ne plus verifier ta licence ni te connecter a ton compte. " +
        "Tu pourras tout retablir avec Outils > Rendre Internet a tout Adobe."))) { return }
    Remove-NetFirewallRule -Group $GroupeAdobe -ErrorAction SilentlyContinue
    $fw = New-Object -ComObject HNetCfg.FwPolicy2
    $i = 0
    $form.Cursor = "WaitCursor"
    foreach ($exe in $exes) {
        $r = New-Object -ComObject HNetCfg.FWRule
        $r.Name = "Bloque Adobe - $exe"; $r.ApplicationName = $exe; $r.Grouping = $GroupeAdobe
        $r.Action = 0; $r.Direction = 2; $r.Profiles = 0x7FFFFFFF; $r.Enabled = $true
        $fw.Rules.Add($r)
        $i++
        if ($i % 20 -eq 0) { $lblEtat.Text = "Adobe : $i / $($exes.Count)..."; [Windows.Forms.Application]::DoEvents() }
    }
    $form.Cursor = "Default"
    Journal "Internet" "Coupe pour tout Adobe ($($exes.Count) programmes)"
    Maj-Etat
    Msg "Internet coupe pour $($exes.Count) programmes Adobe."
}
function Rendre-Adobe {
    $n = Nb-Regles-Adobe
    if (-not $n) { Msg "Internet n'est pas coupe pour Adobe."; return }
    Remove-NetFirewallRule -Group $GroupeAdobe -ErrorAction SilentlyContinue
    Journal "Internet" "Rendu a tout Adobe"
    Maj-Etat
    Msg "Internet retabli pour tout Adobe."
}

# ---------------- Pause ----------------
$script:pauseFin = [DateTime]::MinValue
function En-Pause { [DateTime]::Now -lt $script:pauseFin }
function Mettre-En-Pause($minutes) {
    $script:pauseFin = [DateTime]::Now.AddMinutes($minutes)
    Disable-NetFirewallRule -Group $Groupe -ErrorAction SilentlyContinue
    Disable-NetFirewallRule -Group $GroupeAdobe -ErrorAction SilentlyContinue
    Journal "Pause" "Tous les blocages suspendus $minutes min"
    Maj-Etat
}
function Reprendre {
    $script:pauseFin = [DateTime]::MinValue
    Enable-NetFirewallRule -Group $Groupe -ErrorAction SilentlyContinue
    Enable-NetFirewallRule -Group $GroupeAdobe -ErrorAction SilentlyContinue
    Journal "Pause" "Blocages repris"
    Maj-Etat
}

# ---------------- Lancer le Bloqueur avec Windows (tache planifiee, sans demande admin) ----------------
$NomTache = "Bloqueur (demarrage)"
function Bloqueur-Au-Demarrage { [bool](Get-ScheduledTask -TaskName $NomTache -ErrorAction SilentlyContinue) }
function Regler-Bloqueur-Au-Demarrage([bool]$actif) {
    if ($actif) {
        $utilisateur = "$env:USERDOMAIN\$env:USERNAME"
        $act   = New-ScheduledTaskAction -Execute "powershell.exe" -Argument (Arguments-Lancement "-Demarrage")
        $trig  = New-ScheduledTaskTrigger -AtLogOn -User $utilisateur
        $princ = New-ScheduledTaskPrincipal -UserId $utilisateur -LogonType Interactive -RunLevel Highest
        $set   = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero)
        Register-ScheduledTask -TaskName $NomTache -Action $act -Trigger $trig -Principal $princ -Settings $set -Force | Out-Null
    } else {
        Unregister-ScheduledTask -TaskName $NomTache -Confirm:$false -ErrorAction SilentlyContinue
    }
}
# Si le dossier du programme a change, on remet la tache a jour
$tacheExistante = Get-ScheduledTask -TaskName $NomTache -ErrorAction SilentlyContinue
if ($tacheExistante -and ($tacheExistante.Actions[0].Arguments -notlike "*$PSCommandPath*")) {
    try { Regler-Bloqueur-Au-Demarrage $true } catch {}
}

# ---------------- Mise a jour depuis GitHub ----------------
$script:majDispo = $null
# Telecharge un fichier du depot sans cache : API GitHub d'abord, sinon raw.githubusercontent.com
function Lire-Depot($fichier, $sortie = $null) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $entetes = @{ "Cache-Control" = "no-cache"; "Pragma" = "no-cache"; "User-Agent" = "Bloqueur" }
    $nomUrl = [uri]::EscapeDataString($fichier)
    $sources = @(
        @{ Url = "https://api.github.com/repos/$Depot/contents/$($nomUrl)?ref=$Branche"; Accept = "application/vnd.github.raw" }
        @{ Url = "https://raw.githubusercontent.com/$Depot/$Branche/$($nomUrl)?t=$([DateTime]::Now.Ticks)"; Accept = "*/*" }
    )
    foreach ($src in $sources) {
        $h = $entetes.Clone(); $h["Accept"] = $src.Accept
        try {
            if ($sortie) { Invoke-WebRequest $src.Url -Headers $h -UseBasicParsing -OutFile $sortie -TimeoutSec 30; return $true }
            $r = Invoke-WebRequest $src.Url -Headers $h -UseBasicParsing -TimeoutSec 10
            $c = $r.Content
            if ($c -is [byte[]]) { $c = [Text.Encoding]::UTF8.GetString($c) }
            return [string]$c
        } catch {}
    }
    $null
}
function Version-Distante {
    $t = Lire-Depot "version.txt"
    if (-not $t) { return $null }
    $t = $t.Trim().TrimStart([char]0xFEFF)
    try { [version]$t | Out-Null; $t } catch { $null }
}
function Mettre-A-Jour([switch]$Silencieux) {
    $distante = Version-Distante
    if (-not $distante) { if (-not $Silencieux) { Msg "Impossible de joindre GitHub." "Mise a jour" }; return }
    if ([version]$distante -le [version]$Version) {
        if (-not $Silencieux) { Msg "Tu as deja la derniere version ($Version)." "Mise a jour" }
        return
    }
    if ($Silencieux) {
        $script:majDispo = $distante
        $bMaj.Text = "Mise a jour ($distante dispo)"
        $tray.ShowBalloonTip(8000, "Bloqueur", "Nouvelle version $distante disponible. Clique ici pour l'installer.", "Info")
        return
    }
    if (-not (Question "Nouvelle version $distante disponible (tu as $Version).`nInstaller maintenant ?" "Mise a jour")) { return }

    $tmp = Join-Path $env:TEMP "BloqueurApp_maj.ps1"
    if (-not (Lire-Depot "BloqueurApp.ps1" $tmp)) { Msg "Telechargement impossible." "Mise a jour"; return }
    # Verifie que le fichier telecharge est un script valide avant de remplacer
    $erreurs = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($tmp, [ref]$null, [ref]$erreurs)
    if ($erreurs.Count -or (Get-Item $tmp).Length -lt 1000) { Msg "Le fichier telecharge semble invalide, mise a jour annulee." "Mise a jour"; return }
    Copy-Item $PSCommandPath "$PSCommandPath.bak" -Force          # sauvegarde de l'ancienne version
    Copy-Item $tmp $PSCommandPath -Force
    [void](Lire-Depot "Lancer Bloqueur.bat" (Join-Path $PSScriptRoot "Lancer Bloqueur.bat"))
    Journal "Mise a jour" "$Version -> $distante"

    Msg "Mise a jour installee. Le programme va redemarrer." "Mise a jour"
    Start-Process powershell.exe -ArgumentList (Arguments-Lancement "-Attendre")
    $script:quitter = $true; $tray.Visible = $false; $form.Close()
}

# ---------------- Theme clair / sombre ----------------
function Peindre($c, [bool]$sombre) {
    $fond  = $(if ($sombre) { [Drawing.Color]::FromArgb(32, 32, 32) }   else { [Drawing.SystemColors]::Control })
    $fond2 = $(if ($sombre) { [Drawing.Color]::FromArgb(45, 45, 48) }   else { [Drawing.SystemColors]::Window })
    $texte = $(if ($sombre) { [Drawing.Color]::FromArgb(230, 230, 230) } else { [Drawing.SystemColors]::ControlText })
    $bord  = $(if ($sombre) { [Drawing.Color]::FromArgb(80, 80, 80) }   else { [Drawing.SystemColors]::ControlDark })
    if ($c -is [Windows.Forms.DataGridView]) {
        $c.EnableHeadersVisualStyles = -not $sombre
        $c.BackgroundColor = $fond2; $c.GridColor = $bord
        $c.DefaultCellStyle.BackColor = $fond2; $c.DefaultCellStyle.ForeColor = $texte
        $c.DefaultCellStyle.SelectionBackColor = $(if ($sombre) { [Drawing.Color]::FromArgb(0, 90, 158) } else { [Drawing.SystemColors]::Highlight })
        $c.DefaultCellStyle.SelectionForeColor = $(if ($sombre) { [Drawing.Color]::White } else { [Drawing.SystemColors]::HighlightText })
        $c.ColumnHeadersDefaultCellStyle.BackColor = $fond; $c.ColumnHeadersDefaultCellStyle.ForeColor = $texte
    } elseif ($c -is [Windows.Forms.ListView] -or $c -is [Windows.Forms.TextBox] -or $c -is [Windows.Forms.ComboBox]) {
        $c.BackColor = $fond2; $c.ForeColor = $texte
    } elseif ($c -is [Windows.Forms.Button]) {
        if ($sombre) { $c.FlatStyle = "Flat"; $c.FlatAppearance.BorderColor = $bord; $c.BackColor = $fond2 }
        else { $c.FlatStyle = "Standard"; $c.BackColor = [Drawing.SystemColors]::Control; $c.UseVisualStyleBackColor = $true }
        $c.ForeColor = $texte
    } elseif ($c -is [Windows.Forms.ToolStrip]) {
        $c.BackColor = $fond; $c.ForeColor = $texte
        foreach ($it in $c.Items) { Peindre-Item $it $fond $texte }
    } else {
        $c.BackColor = $fond; $c.ForeColor = $texte
    }
    foreach ($enfant in $c.Controls) { Peindre $enfant $sombre }
}
function Peindre-Item($it, $fond, $texte) {
    $it.BackColor = $fond; $it.ForeColor = $texte
    if ($it -is [Windows.Forms.ToolStripMenuItem]) {
        $it.DropDown.BackColor = $fond
        foreach ($s in $it.DropDownItems) { Peindre-Item $s $fond $texte }
    }
}
function Appliquer-Theme($f) {
    $sombre = $Cfg.Options.Theme -eq "sombre"
    Peindre $f $sombre
    if ($f -is [Windows.Forms.Form]) { [Win]::TitreSombre($f.Handle, $sombre) }
}
function Afficher($d) { Appliquer-Theme $d; $d.ShowDialog() }

# ---------------- Petits outils d'interface ----------------
function Bouton($texte, $x, $y, $w = 180) {
    $b = New-Object Windows.Forms.Button
    $b.Text = $texte; $b.Location = New-Object Drawing.Point($x, $y); $b.Size = New-Object Drawing.Size($w, 30)
    $b
}
function Lbl($texte, $x, $y) {
    $l = New-Object Windows.Forms.Label
    $l.Text = $texte; $l.Location = New-Object Drawing.Point($x, $y); $l.AutoSize = $true
    $l
}
function Texte-Regle($r) {
    if ($r.Titre -and $r.Classe) { return "`"$($r.Titre)`" [$($r.Classe)]" }
    if ($r.Titre) { return "`"$($r.Titre)`"" }
    "[type $($r.Classe)]"
}
function Item-Menu($texte, $action) {
    $i = New-Object Windows.Forms.ToolStripMenuItem($texte)
    if ($action) { $i.Add_Click($action) }
    $i
}

# ---------------- Fenetre principale ----------------
$form = New-Object Windows.Forms.Form
$form.Text = "Bloqueur - popups, Internet et demarrage  (v$Version)"
$form.Size = New-Object Drawing.Size(880, 580)
$form.MinimumSize = New-Object Drawing.Size(760, 480)
$form.StartPosition = "CenterScreen"
$form.Font = New-Object Drawing.Font("Segoe UI", 9)

$form.Controls.Add((Lbl "Coche Bloquer Internet ou Bloquer lancement pour une application. Double-clic sur une ligne pour la modifier." 10 34))

$grid = New-Object Windows.Forms.DataGridView
$grid.Location = New-Object Drawing.Point(10, 56); $grid.Size = New-Object Drawing.Size(640, 470)
$grid.Anchor = "Top,Bottom,Left,Right"
$grid.AllowUserToAddRows = $false; $grid.AllowUserToDeleteRows = $false; $grid.AllowUserToResizeRows = $false
$grid.ReadOnly = $true; $grid.MultiSelect = $false; $grid.RowHeadersVisible = $false
$grid.SelectionMode = "FullRowSelect"
$grid.AutoSizeColumnsMode = "Fill"
foreach ($def in @(@("Application", 30), @("Popups bloquees", 40), @("Programme", 30))) {
    $col = New-Object Windows.Forms.DataGridViewTextBoxColumn
    $col.HeaderText = $def[0]; $col.FillWeight = $def[1]; [void]$grid.Columns.Add($col)
}
foreach ($titreCol in "Bloquer Internet", "Bloquer lancement") {
    $col = New-Object Windows.Forms.DataGridViewCheckBoxColumn
    $col.HeaderText = $titreCol; $col.AutoSizeMode = "None"; $col.Width = 125
    [void]$grid.Columns.Add($col)
}
$form.Controls.Add($grid)

function App-Selectionnee {
    if ($grid.SelectedRows.Count) { return $grid.SelectedRows[0].Tag }
    $null
}
function Rafraichir {
    $grid.Rows.Clear()
    foreach ($app in $Cfg.Apps) {
        $txt = (@($app.Popups) | ForEach-Object { Texte-Regle $_ }) -join " ; "
        $prog = [string]$(if ($app.Chemin) { Split-Path $app.Chemin -Leaf } else { "" })
        $i = $grid.Rows.Add([string]$app.Processus, [string]$(if ($txt) { $txt } else { "-" }), $prog, [bool]$app.Internet, [bool]$app.Interdite)
        $grid.Rows[$i].Tag = $app
    }
}

# Clic sur une case : Internet (colonne 3) ou lancement interdit (colonne 4)
$grid.Add_CellContentClick({
    param($s, $e)
    if ($e.RowIndex -lt 0 -or $e.ColumnIndex -lt 3) { return }
    $ligne = $grid.Rows[$e.RowIndex]; $app = $ligne.Tag
    if ($e.ColumnIndex -eq 3) {
        $ok = $false
        try { $ok = Appliquer-Internet $app (-not [bool]$app.Internet) }
        catch { Msg "Echec du Pare-feu : $($_.Exception.Message)" }
        if (-not $ok) { Msg "Programme introuvable : Internet n'a pas ete modifie." }
    } else {
        if (-not $app.Interdite) {
            if (-not (Question "$($app.Processus) sera ferme immediatement a chaque lancement.`nContinuer ?")) { return }
            $app.Interdite = $true; Journal "Lancement" "Interdit : $($app.Processus)"
        } else {
            $app.Interdite = $false; Journal "Lancement" "Autorise : $($app.Processus)"
        }
    }
    Sauver
    $ligne.Cells[3].Value = [bool]$app.Internet
    $ligne.Cells[4].Value = [bool]$app.Interdite
    $ligne.Cells[2].Value = [string]$(if ($app.Chemin) { Split-Path $app.Chemin -Leaf } else { "" })
})

# --- Saisie / modification d'une regle de popup ---
function Saisir-Regle($titre = "", $classe = "") {
    $d = New-Object Windows.Forms.Form
    $d.Text = "Regle de popup"; $d.Size = New-Object Drawing.Size(420, 220); $d.StartPosition = "CenterParent"
    $d.FormBorderStyle = "FixedDialog"; $d.MaximizeBox = $false; $d.Font = $form.Font
    $tb = New-Object Windows.Forms.TextBox; $tb.Location = New-Object Drawing.Point(10, 32); $tb.Width = 380; $tb.Text = $titre
    $tc = New-Object Windows.Forms.TextBox; $tc.Location = New-Object Drawing.Point(10, 82); $tc.Width = 380; $tc.Text = $classe
    $note = Lbl "Laisse vide ce qui ne sert pas (il faut au moins l'un des deux)." 10 110
    $ok = Bouton "OK" 210 138 85; $ok.DialogResult = "OK"
    $an = Bouton "Annuler" 305 138 85; $an.DialogResult = "Cancel"
    $d.Controls.AddRange(@((Lbl "Le titre de la popup contient :" 10 12), $tb,
        (Lbl "Type de fenetre (classe) - utile si la popup n'a pas de titre :" 10 62), $tc, $note, $ok, $an))
    $d.AcceptButton = $ok; $d.CancelButton = $an
    if ((Afficher $d) -eq "OK" -and ($tb.Text.Trim() -or $tc.Text.Trim())) {
        return @{ Titre = $tb.Text.Trim(); Classe = $tc.Text.Trim() }
    }
    $null
}

# --- Choisir une fenetre ouverte ---
function Choisir-Fenetre {
    $d = New-Object Windows.Forms.Form
    $d.Text = "Clique sur la popup a bloquer"; $d.Size = New-Object Drawing.Size(780, 470); $d.StartPosition = "CenterParent"
    $d.Font = $form.Font
    $l = New-Object Windows.Forms.ListView
    $l.View = "Details"; $l.FullRowSelect = $true; $l.Location = New-Object Drawing.Point(10, 10); $l.Size = New-Object Drawing.Size(745, 370)
    $l.Anchor = "Top,Bottom,Left,Right"
    [void]$l.Columns.Add("Application", 150); [void]$l.Columns.Add("Titre de la fenetre", 290)
    [void]$l.Columns.Add("Type (classe)", 200); [void]$l.Columns.Add("Taille", 80)
    $lignes = foreach ($h in [Win]::Visibles()) {
        if ([Win]::Largeur($h) -lt 60) { continue }
        $procId = [Win]::Pid($h)
        $n = NomProcessus $procId; if (-not $n -or $n -eq "powershell") { continue }
        [pscustomobject]@{ App = $n; Chemin = (CheminProcessus $procId); Titre = [Win]::Titre($h); Classe = [Win]::Classe($h); Taille = [Win]::Taille($h) }
    }
    foreach ($ln in ($lignes | Sort-Object App)) {
        $it = New-Object Windows.Forms.ListViewItem([string]$ln.App)
        [void]$it.SubItems.Add([string]$(if ($ln.Titre) { $ln.Titre } else { "(sans titre)" }))
        [void]$it.SubItems.Add([string]$ln.Classe); [void]$it.SubItems.Add([string]$ln.Taille)
        $it.Tag = $ln; [void]$l.Items.Add($it)
    }
    $ok = Bouton "Bloquer cette fenetre" 575 390; $ok.DialogResult = "OK"; $ok.Anchor = "Bottom,Right"
    $d.Controls.AddRange(@($l, $ok)); $l.Add_DoubleClick({ $d.DialogResult = "OK" })
    if ((Afficher $d) -eq "OK" -and $l.SelectedItems.Count) { return $l.SelectedItems[0].Tag }
    $null
}
function Bloquer-Popup-Ouverte {
    $f = Choisir-Fenetre; if (-not $f) { return }
    $r = $(if ($f.Titre) { Saisir-Regle $f.Titre "" } else { Saisir-Regle "" $f.Classe })
    if (-not $r) { return }
    $app = $Cfg.Apps | Where-Object { $_.Processus -ieq $f.App } | Select-Object -First 1
    if (-not $app) { $app = Nouvelle-App $f.App $f.Chemin; $Cfg.Apps += $app }
    if (-not $app.Chemin) { $app.Chemin = [string]$f.Chemin }
    $app.Popups = @($app.Popups) + $r
    Journal "Regle" "Popup ajoutee pour $($f.App) : $(Texte-Regle $r)"
    Sauver; Rafraichir
}

# --- Ajouter / modifier une application ---
function Modifier-App($app) {
    $nouveau = -not $app
    $d = New-Object Windows.Forms.Form
    $d.Text = $(if ($nouveau) { "Ajouter une application" } else { "Modifier $($app.Processus)" })
    $d.Size = New-Object Drawing.Size(520, 480); $d.StartPosition = "CenterParent"
    $d.FormBorderStyle = "FixedDialog"; $d.MaximizeBox = $false; $d.Font = $form.Font

    $cb = New-Object Windows.Forms.ComboBox; $cb.Location = New-Object Drawing.Point(10, 32); $cb.Width = 480
    $procs = @{}
    foreach ($p in (Get-Process | Sort-Object ProcessName)) {
        if (-not $procs.ContainsKey($p.ProcessName)) { $procs[$p.ProcessName] = [string]$p.Path; [void]$cb.Items.Add([string]$p.ProcessName) }
    }
    $tp = New-Object Windows.Forms.TextBox; $tp.Location = New-Object Drawing.Point(10, 82); $tp.Width = 380
    $bp = Bouton "Parcourir..." 395 80 95
    $chk = New-Object Windows.Forms.CheckBox; $chk.Text = "Couper Internet a cette application"
    $chk.Location = New-Object Drawing.Point(10, 112); $chk.AutoSize = $true
    $chkI = New-Object Windows.Forms.CheckBox; $chkI.Text = "Interdire son lancement (fermee des qu'elle s'ouvre)"
    $chkI.Location = New-Object Drawing.Point(10, 136); $chkI.AutoSize = $true

    $lr = New-Object Windows.Forms.ListView
    $lr.View = "Details"; $lr.FullRowSelect = $true; $lr.GridLines = $true
    $lr.Location = New-Object Drawing.Point(10, 188); $lr.Size = New-Object Drawing.Size(380, 190)
    [void]$lr.Columns.Add("Titre contient", 220); [void]$lr.Columns.Add("Type (classe)", 150)
    $ba = Bouton "Ajouter" 395 188 95
    $bm = Bouton "Modifier" 395 223 95
    $br = Bouton "Retirer" 395 258 95
    $ok = Bouton "OK" 300 398 90; $ok.DialogResult = "OK"
    $an = Bouton "Annuler" 400 398 90; $an.DialogResult = "Cancel"

    function Ligne-Regle($r) {
        $it = New-Object Windows.Forms.ListViewItem([string]$r.Titre); [void]$it.SubItems.Add([string]$r.Classe); $it.Tag = $r; $it
    }
    if (-not $nouveau) {
        $cb.Text = $app.Processus; $tp.Text = $app.Chemin; $chk.Checked = [bool]$app.Internet; $chkI.Checked = [bool]$app.Interdite
        foreach ($r in @($app.Popups)) { [void]$lr.Items.Add((Ligne-Regle $r)) }
    }
    $cb.Add_SelectedIndexChanged({ if (-not $tp.Text -and $procs[$cb.Text]) { $tp.Text = $procs[$cb.Text] } })
    $bp.Add_Click({
        $o = New-Object Windows.Forms.OpenFileDialog; $o.Filter = "Programmes (*.exe)|*.exe"
        if ($o.ShowDialog() -eq "OK") {
            $tp.Text = $o.FileName
            if (-not $cb.Text) { $cb.Text = [IO.Path]::GetFileNameWithoutExtension($o.FileName) }
        }
    })
    $ba.Add_Click({ $r = Saisir-Regle; if ($r) { [void]$lr.Items.Add((Ligne-Regle $r)) } })
    $bm.Add_Click({
        if (-not $lr.SelectedItems.Count) { return }
        $it = $lr.SelectedItems[0]; $r = Saisir-Regle $it.Tag.Titre $it.Tag.Classe
        if ($r) { $lr.Items[$it.Index] = (Ligne-Regle $r) }
    })
    $br.Add_Click({ if ($lr.SelectedItems.Count) { $lr.Items.Remove($lr.SelectedItems[0]) } })

    $d.Controls.AddRange(@((Lbl "Application (nom du processus) :" 10 12), $cb,
        (Lbl "Programme (.exe) - necessaire pour couper Internet :" 10 62), $tp, $bp, $chk, $chkI,
        (Lbl "Popups a fermer automatiquement :" 10 168), $lr, $ba, $bm, $br, $ok, $an))
    $d.AcceptButton = $ok; $d.CancelButton = $an

    if ((Afficher $d) -ne "OK" -or -not $cb.Text.Trim()) { return }

    if ($nouveau) { $app = Nouvelle-App ""; $Cfg.Apps += $app }
    $ancienChemin = $app.Chemin; $ancienInternet = [bool]$app.Internet
    $app.Processus = $cb.Text.Trim()
    $app.Chemin = $tp.Text.Trim()
    $app.Interdite = $chkI.Checked
    $app.Popups = @(foreach ($it in $lr.Items) { $it.Tag })
    # Internet : on retire l'ancienne regle puis on applique la nouvelle
    if ($ancienInternet) { Debloquer-Exe $ancienChemin; $app.Internet = $false }
    if ($chk.Checked) {
        try { if (-not (Appliquer-Internet $app $true)) { Msg "Programme introuvable : Internet n'a pas ete coupe." } }
        catch { Msg "Echec du Pare-feu : $($_.Exception.Message)" }
    }
    Sauver; Rafraichir
}

# ---------------- Demarrage de Windows : applis, services, taches ----------------
# Applis : meme methode que le Gestionnaire des taches (cles "StartupApproved") : reversible.
$CleApprouve = "Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved"
function Lister-Demarrage {
    $sources = @(
        @{ Ruche = "HKCU"; Cle = "Software\Microsoft\Windows\CurrentVersion\Run";             Appr = "Run";   Lieu = "Registre (utilisateur)" }
        @{ Ruche = "HKLM"; Cle = "Software\Microsoft\Windows\CurrentVersion\Run";             Appr = "Run";   Lieu = "Registre (tous)" }
        @{ Ruche = "HKLM"; Cle = "Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run"; Appr = "Run32"; Lieu = "Registre (tous, 32 bits)" }
    )
    foreach ($src in $sources) {
        $k = Get-Item "$($src.Ruche):\$($src.Cle)" -ErrorAction SilentlyContinue
        if (-not $k) { continue }
        foreach ($nom in $k.GetValueNames()) {
            if (-not $nom) { continue }
            [pscustomobject]@{ Nom = $nom; Commande = [string]$k.GetValue($nom); Lieu = $src.Lieu; Ruche = $src.Ruche; Appr = $src.Appr }
        }
    }
    $dossiers = @(
        @{ Ruche = "HKCU"; Chemin = [Environment]::GetFolderPath("Startup");       Lieu = "Dossier Demarrage (utilisateur)" }
        @{ Ruche = "HKLM"; Chemin = [Environment]::GetFolderPath("CommonStartup"); Lieu = "Dossier Demarrage (tous)" }
    )
    foreach ($dos in $dossiers) {
        if (-not $dos.Chemin -or -not (Test-Path $dos.Chemin)) { continue }
        foreach ($fi in (Get-ChildItem $dos.Chemin -File -ErrorAction SilentlyContinue)) {
            if ($fi.Name -ieq "desktop.ini") { continue }
            [pscustomobject]@{ Nom = $fi.Name; Commande = $fi.FullName; Lieu = $dos.Lieu; Ruche = $dos.Ruche; Appr = "StartupFolder" }
        }
    }
}
function Demarrage-Actif($e) {
    $v = (Get-ItemProperty "$($e.Ruche):\$CleApprouve\$($e.Appr)" -Name $e.Nom -ErrorAction SilentlyContinue).($e.Nom)
    if (-not $v -or $v.Length -lt 1) { return $true }
    ($v[0] -band 1) -eq 0          # 02 = active, 03 = desactive
}
function Regler-Demarrage($e, [bool]$actif) {
    $cle = "$($e.Ruche):\$CleApprouve\$($e.Appr)"
    if (-not (Test-Path $cle)) { New-Item $cle -Force | Out-Null }
    $octets = New-Object byte[] 12
    if ($actif) { $octets[0] = 2 } else {
        $octets[0] = 3
        [BitConverter]::GetBytes([DateTime]::Now.ToFileTimeUtc()).CopyTo($octets, 4)
    }
    Set-ItemProperty $cle -Name $e.Nom -Value $octets -Type Binary
}

# Chaque onglet : une liste a cases. $remplir renvoie des @{Textes; Coche; Tag},
# $basculer recoit (Tag, coche) et peut renvoyer un nouveau texte pour la 2e colonne.
function Remplir-Liste($l) {
    $l.Tag.Charge = $true
    $l.BeginUpdate(); $l.Items.Clear()
    foreach ($x in @(& $l.Tag.Remplir)) {
        if (-not $x) { continue }
        $it = New-Object Windows.Forms.ListViewItem([string]$x.Textes[0])
        for ($k = 1; $k -lt $x.Textes.Count; $k++) { [void]$it.SubItems.Add([string]$x.Textes[$k]) }
        $it.Checked = [bool]$x.Coche; $it.Tag = $x.Tag
        if (-not $it.Checked) { $it.ForeColor = [Drawing.Color]::Gray }
        [void]$l.Items.Add($it)
    }
    $l.EndUpdate()
    $l.Tag.Charge = $false
}
function Onglet-Liste($tabs, $titre, $info, $cols, $remplir, $basculer) {
    $tp = New-Object Windows.Forms.TabPage; $tp.Text = $titre; $tp.Size = New-Object Drawing.Size(812, 392)
    $l = New-Object Windows.Forms.ListView
    $l.View = "Details"; $l.FullRowSelect = $true; $l.GridLines = $true; $l.CheckBoxes = $true
    $l.Location = New-Object Drawing.Point(6, 30); $l.Size = New-Object Drawing.Size(798, 356); $l.Anchor = "Top,Bottom,Left,Right"
    foreach ($c in $cols) { [void]$l.Columns.Add($c[0], $c[1]) }
    $l.Tag = @{ Charge = $false; Remplir = $remplir; Basculer = $basculer }
    $l.Add_ItemChecked({
        param($s, $ev)
        if ($s.Tag.Charge) { return }
        try {
            $nouveau = & $s.Tag.Basculer $ev.Item.Tag $ev.Item.Checked
            if ($nouveau) { $ev.Item.SubItems[1].Text = [string]$nouveau }
            $ev.Item.ForeColor = $(if ($ev.Item.Checked) { $s.ForeColor } else { [Drawing.Color]::Gray })
        } catch {
            Msg "Impossible de modifier : $($_.Exception.Message)" "Demarrage"
            $s.Tag.Charge = $true; $ev.Item.Checked = -not $ev.Item.Checked; $s.Tag.Charge = $false
        }
    })
    $tp.Controls.AddRange(@((Lbl $info 6 8), $l))
    $tabs.TabPages.Add($tp)
    $l
}
function Fenetre-Demarrage {
    $d = New-Object Windows.Forms.Form
    $d.Text = "Demarrage de Windows"; $d.Size = New-Object Drawing.Size(860, 520)
    $d.StartPosition = "CenterParent"; $d.Font = $form.Font
    $tabs = New-Object Windows.Forms.TabControl
    $tabs.Location = New-Object Drawing.Point(10, 10); $tabs.Size = New-Object Drawing.Size(825, 420); $tabs.Anchor = "Top,Bottom,Left,Right"

    $lApps = Onglet-Liste $tabs "Applications" "Decoche une application pour l'empecher de se lancer au demarrage (effet au prochain demarrage)." `
        @(@("Application (case = se lance)", 210), @("Commande", 380), @("Emplacement", 180)) `
        { foreach ($e in (@(Lister-Demarrage) | Sort-Object Nom)) { @{ Textes = @($e.Nom, $e.Commande, $e.Lieu); Coche = (Demarrage-Actif $e); Tag = $e } } } `
        { param($e, $coche)
          Regler-Demarrage $e $coche
          Journal "Demarrage" "$(if ($coche) { 'Active' } else { 'Bloque' }) : $($e.Nom)"
          $null }

    $lSvc = Onglet-Liste $tabs "Services" "Services non-Windows. Decoche = service desactive et arrete. Attention aux pilotes et antivirus." `
        @(@("Service (case = demarrage auto)", 250), @("Mode", 80), @("Etat", 80), @("Programme", 360)) `
        { $svcs = Get-CimInstance Win32_Service -ErrorAction SilentlyContinue | Where-Object { $_.PathName -and $_.PathName -notmatch '\\Windows\\' } | Sort-Object DisplayName
          foreach ($s in $svcs) {
              @{ Textes = @($s.DisplayName, $s.StartMode, $s.State, $s.PathName); Coche = ($s.StartMode -eq "Auto")
                 Tag = [pscustomobject]@{ Nom = $s.Name; Affiche = $s.DisplayName; Commande = $s.PathName } } } } `
        { param($s, $coche)
          if ($coche) { Set-Service -Name $s.Nom -StartupType Automatic -ErrorAction Stop; $mode = "Auto" }
          else {
              Set-Service -Name $s.Nom -StartupType Disabled -ErrorAction Stop
              Stop-Service -Name $s.Nom -Force -ErrorAction SilentlyContinue
              $mode = "Disabled"
          }
          Journal "Service" "$(if ($coche) { 'Active' } else { 'Desactive' }) : $($s.Affiche)"
          $mode }

    $lTach = Onglet-Liste $tabs "Taches planifiees" "Taches non-Windows (mises a jour Adobe, Google, etc.). Decoche = tache desactivee." `
        @(@("Tache (case = active)", 260), @("Declencheurs", 170), @("Programme", 360)) `
        { $taches = Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.TaskPath -notlike "\Microsoft\*" } | Sort-Object TaskName
          foreach ($t in $taches) {
              $decl = (@($t.Triggers) | Where-Object { $_ } | ForEach-Object {
                  switch -Wildcard ($_.CimClass.CimClassName) {
                      "*Logon*" { "Connexion" } "*Boot*" { "Demarrage" } "*Daily*" { "Quotidien" } "*Weekly*" { "Hebdo" }
                      "*Time*" { "Heure fixe" } "*Idle*" { "Inactivite" } "*Event*" { "Evenement" } default { "Autre" } } }) -join ", "
              $prog = (@($t.Actions) | Where-Object { $_.Execute } | ForEach-Object { [Environment]::ExpandEnvironmentVariables($_.Execute) }) -join " ; "
              @{ Textes = @($t.TaskName, $decl, $prog); Coche = ([string]$t.State -ne "Disabled")
                 Tag = [pscustomobject]@{ Nom = $t.TaskName; Dossier = $t.TaskPath; Commande = $prog } } } } `
        { param($t, $coche)
          if ($coche) { Enable-ScheduledTask -TaskName $t.Nom -TaskPath $t.Dossier -ErrorAction Stop | Out-Null }
          else { Disable-ScheduledTask -TaskName $t.Nom -TaskPath $t.Dossier -ErrorAction Stop | Out-Null }
          Journal "Tache" "$(if ($coche) { 'Activee' } else { 'Desactivee' }) : $($t.Nom)"
          $null }

    $listes = @($lApps, $lSvc, $lTach)
    $bRaf = Bouton "Actualiser" 10 440 110; $bRaf.Anchor = "Bottom,Left"
    $bRaf.Add_Click({ Remplir-Liste $listes[$tabs.SelectedIndex] })
    $bOuv = Bouton "Ouvrir l'emplacement" 130 440 170; $bOuv.Anchor = "Bottom,Left"
    $bOuv.Add_Click({
        $l = $listes[$tabs.SelectedIndex]
        if (-not $l.SelectedItems.Count) { return }
        $cmd = [Environment]::ExpandEnvironmentVariables([string]$l.SelectedItems[0].Tag.Commande)
        $exe = $(if (Test-Path -LiteralPath $cmd -ErrorAction SilentlyContinue) { $cmd }
                 elseif ($cmd -match '^\s*"([^"]+)"') { $matches[1] }
                 elseif ($cmd -match '^(.+?\.exe)') { $matches[1] }
                 else { ($cmd -split '\s+')[0] })
        if ($exe -and (Test-Path -LiteralPath $exe)) { Start-Process explorer.exe "/select,`"$exe`"" }
        else { Msg "Emplacement introuvable :`n$cmd" }
    })
    $bFer = Bouton "Fermer" 735 440 100; $bFer.Anchor = "Bottom,Right"; $bFer.DialogResult = "OK"
    $d.Controls.AddRange(@($tabs, $bRaf, $bOuv, $bFer))
    $d.Cursor = "WaitCursor"
    foreach ($l in $listes) { Remplir-Liste $l }
    $d.Cursor = "Default"
    [void](Afficher $d)
}

# ---------------- Historique ----------------
function Fenetre-Historique {
    $d = New-Object Windows.Forms.Form
    $d.Text = "Historique"; $d.Size = New-Object Drawing.Size(760, 480); $d.StartPosition = "CenterParent"; $d.Font = $form.Font
    $l = New-Object Windows.Forms.ListView
    $l.View = "Details"; $l.FullRowSelect = $true; $l.GridLines = $true
    $l.Location = New-Object Drawing.Point(10, 10); $l.Size = New-Object Drawing.Size(725, 380); $l.Anchor = "Top,Bottom,Left,Right"
    [void]$l.Columns.Add("Date", 140); [void]$l.Columns.Add("Type", 110); [void]$l.Columns.Add("Detail", 450)
    if (Test-Path $HistPath) {
        $lignes = @(Get-Content $HistPath -Tail 1000 -Encoding UTF8)
        [array]::Reverse($lignes)
        $l.BeginUpdate()
        foreach ($ln in $lignes) {
            $p = $ln -split "`t", 3
            if ($p.Count -lt 3) { continue }
            $it = New-Object Windows.Forms.ListViewItem($p[0]); [void]$it.SubItems.Add($p[1]); [void]$it.SubItems.Add($p[2])
            [void]$l.Items.Add($it)
        }
        $l.EndUpdate()
    }
    $bEff = Bouton "Effacer l'historique" 10 400 160; $bEff.Anchor = "Bottom,Left"
    $bEff.Add_Click({ if (Question "Effacer tout l'historique ?") { Remove-Item $HistPath -ErrorAction SilentlyContinue; $l.Items.Clear() } })
    $bFer = Bouton "Fermer" 635 400 100; $bFer.Anchor = "Bottom,Right"; $bFer.DialogResult = "OK"
    $d.Controls.AddRange(@($l, $bEff, $bFer))
    [void](Afficher $d)
}

# ---------------- Export / import des reglages ----------------
function Exporter-Reglages {
    $s = New-Object Windows.Forms.SaveFileDialog
    $s.Filter = "Reglages Bloqueur (*.json)|*.json"; $s.FileName = "bloqueur-reglages.json"
    if ($s.ShowDialog() -ne "OK") { return }
    Sauver
    Copy-Item $CfgPath $s.FileName -Force
    Msg "Reglages exportes dans :`n$($s.FileName)"
}
function Importer-Reglages {
    $o = New-Object Windows.Forms.OpenFileDialog; $o.Filter = "Reglages Bloqueur (*.json)|*.json"
    if ($o.ShowDialog() -ne "OK") { return }
    try { $nouv = Charger-Config $o.FileName } catch { Msg "Ce fichier n'est pas un fichier de reglages valide."; return }
    if (-not (Question "Remplacer tes reglages actuels par ceux de ce fichier ($(@($nouv.Apps).Count) applications) ?")) { return }
    Remove-NetFirewallRule -Group $Groupe -ErrorAction SilentlyContinue
    $script:Cfg = $nouv
    $manquants = @()
    foreach ($app in $Cfg.Apps) {
        if (-not $app.Internet) { continue }
        if ($app.Chemin -and (Test-Path $app.Chemin)) { Bloquer-Exe $app.Chemin }
        else { $app.Internet = $false; $manquants += $app.Processus }
    }
    Sauver
    Journal "Reglages" "Importes depuis $($o.FileName)"
    Maj-Options; Appliquer-Theme $form; Rafraichir; Maj-Etat
    if ($manquants.Count) { Msg "Reglages importes.`nInternet n'a pas pu etre coupe (programme absent sur ce PC) pour :`n$($manquants -join ', ')" }
    else { Msg "Reglages importes." }
}

# ---------------- Menus ----------------
$ms = New-Object Windows.Forms.MenuStrip
$mFichier = Item-Menu "Fichier"
[void]$mFichier.DropDownItems.Add((Item-Menu "Exporter les reglages..." { Exporter-Reglages }))
[void]$mFichier.DropDownItems.Add((Item-Menu "Importer des reglages..." { Importer-Reglages }))
[void]$mFichier.DropDownItems.Add((New-Object Windows.Forms.ToolStripSeparator))
[void]$mFichier.DropDownItems.Add((Item-Menu "Quitter" { $script:quitter = $true; $tray.Visible = $false; $form.Close() }))

$mOutils = Item-Menu "Outils"
[void]$mOutils.DropDownItems.Add((Item-Menu "Bloquer une popup ouverte..." { Bloquer-Popup-Ouverte }))
[void]$mOutils.DropDownItems.Add((Item-Menu "Demarrage de Windows..." { Fenetre-Demarrage }))
[void]$mOutils.DropDownItems.Add((Item-Menu "Historique..." { Fenetre-Historique }))
[void]$mOutils.DropDownItems.Add((New-Object Windows.Forms.ToolStripSeparator))
[void]$mOutils.DropDownItems.Add((Item-Menu "Couper Internet a tout Adobe" { Couper-Adobe }))
[void]$mOutils.DropDownItems.Add((Item-Menu "Rendre Internet a tout Adobe" { Rendre-Adobe }))

$mOptions = Item-Menu "Options"
$oProteger = Item-Menu "Ne jamais fermer la fenetre principale d'une appli" {
    $Cfg.Options.ProtegerPrincipale = $oProteger.Checked; Sauver }
$oDemarrage = Item-Menu "Lancer le Bloqueur avec Windows" {
    try { Regler-Bloqueur-Au-Demarrage $oDemarrage.Checked; Journal "Options" "Lancement avec Windows : $($oDemarrage.Checked)" }
    catch { Msg "Impossible : $($_.Exception.Message)"; $oDemarrage.Checked = -not $oDemarrage.Checked } }
$oMaj = Item-Menu "Verifier les mises a jour au lancement" {
    $Cfg.Options.MajAuto = $oMaj.Checked; Sauver }
$oSombre = Item-Menu "Theme sombre" {
    $Cfg.Options.Theme = $(if ($oSombre.Checked) { "sombre" } else { "clair" }); Sauver; Appliquer-Theme $form; Rafraichir; Maj-Etat }
foreach ($o in $oProteger, $oDemarrage, $oMaj, $oSombre) { $o.CheckOnClick = $true; [void]$mOptions.DropDownItems.Add($o) }
function Maj-Options {
    $oProteger.Checked  = [bool]$Cfg.Options.ProtegerPrincipale
    $oDemarrage.Checked = Bloqueur-Au-Demarrage
    $oMaj.Checked       = [bool]$Cfg.Options.MajAuto
    $oSombre.Checked    = $Cfg.Options.Theme -eq "sombre"
}

$mAide = Item-Menu "Aide"
[void]$mAide.DropDownItems.Add((Item-Menu "Mettre a jour..." { Mettre-A-Jour }))
[void]$mAide.DropDownItems.Add((Item-Menu "Ouvrir le dossier du programme" { Start-Process explorer.exe "`"$PSScriptRoot`"" }))
[void]$mAide.DropDownItems.Add((Item-Menu "A propos" { Msg "Bloqueur v$Version`nhttps://github.com/$Depot" }))

[void]$ms.Items.AddRange(@($mFichier, $mOutils, $mOptions, $mAide))
$form.MainMenuStrip = $ms
$form.Controls.Add($ms)

# ---------------- Boutons de droite ----------------
$x = 660
$bPopup   = Bouton "Bloquer une popup ouverte" $x 56
$bAjout   = Bouton "Ajouter une application" $x 94
$bModif   = Bouton "Modifier" $x 132
$bSuppr   = Bouton "Supprimer" $x 170
$chkActif = New-Object Windows.Forms.CheckBox
$chkActif.Text = "Blocage des popups actif"; $chkActif.Location = New-Object Drawing.Point($x, 214)
$chkActif.AutoSize = $false; $chkActif.Size = New-Object Drawing.Size(185, 24); $chkActif.Checked = $true
$bPause   = Bouton "Pause..." $x 244
$lblEtat = New-Object Windows.Forms.Label
$lblEtat.Location = New-Object Drawing.Point($x, 282); $lblEtat.Size = New-Object Drawing.Size(190, 40)
$lblInfo = New-Object Windows.Forms.Label
$lblInfo.Location = New-Object Drawing.Point($x, 326); $lblInfo.Size = New-Object Drawing.Size(190, 110)
$lblInfo.Text = "Popups bloquees : 0"
$bDem = Bouton "Demarrage de Windows..." $x 458
$bMaj = Bouton "Mise a jour" $x 496
foreach ($c in $bPopup, $bAjout, $bModif, $bSuppr, $chkActif, $bPause, $lblEtat, $lblInfo) { $c.Anchor = "Top,Right" }
foreach ($c in $bDem, $bMaj) { $c.Anchor = "Bottom,Right" }
$form.Controls.AddRange(@($bPopup, $bAjout, $bModif, $bSuppr, $chkActif, $bPause, $lblEtat, $lblInfo, $bDem, $bMaj))

$menuPause = New-Object Windows.Forms.ContextMenuStrip
[void]$menuPause.Items.Add("Pause 15 minutes", $null, { Mettre-En-Pause 15 })
[void]$menuPause.Items.Add("Pause 1 heure", $null, { Mettre-En-Pause 60 })
[void]$menuPause.Items.Add("Reprendre maintenant", $null, { Reprendre })
$bPause.Add_Click({ Peindre $menuPause ($Cfg.Options.Theme -eq "sombre"); $menuPause.Show($bPause, 0, $bPause.Height) })

$script:nbBloquees = 0; $script:nbFermees = 0
function Maj-Etat {
    if (En-Pause) {
        $lblEtat.Text = "EN PAUSE jusqu'a $($script:pauseFin.ToString('HH:mm'))`n(Internet retabli, rien n'est bloque)"
        $lblEtat.ForeColor = [Drawing.Color]::DarkOrange
        $tray.Text = "Bloqueur (en pause)"
    } else {
        $nA = Nb-Regles-Adobe
        $lblEtat.Text = "Protection active$(if ($nA) { "`nAdobe : Internet coupe ($nA prog.)" })"
        $lblEtat.ForeColor = $(if ($Cfg.Options.Theme -eq "sombre") { [Drawing.Color]::LightGreen } else { [Drawing.Color]::DarkGreen })
        $tray.Text = "Bloqueur"
    }
}

$bPopup.Add_Click({ Bloquer-Popup-Ouverte })
$bAjout.Add_Click({ Modifier-App $null })
$bModif.Add_Click({ $app = App-Selectionnee; if ($app) { Modifier-App $app } })
$grid.Add_CellDoubleClick({ param($s, $e); if ($e.RowIndex -ge 0 -and $e.ColumnIndex -lt 3) { Modifier-App $grid.Rows[$e.RowIndex].Tag } })
$bSuppr.Add_Click({
    $app = App-Selectionnee; if (-not $app) { return }
    if (-not (Question "Retirer $($app.Processus) ?$(if ($app.Internet) { "`nSon acces Internet sera retabli." })")) { return }
    if ($app.Internet) { Debloquer-Exe $app.Chemin }
    $Cfg.Apps = @($Cfg.Apps | Where-Object { -not [object]::ReferenceEquals($_, $app) })
    Journal "Regle" "Application retiree : $($app.Processus)"
    Sauver; Rafraichir
})
$bMaj.Add_Click({ Mettre-A-Jour })
$bDem.Add_Click({ Fenetre-Demarrage })

# ---------------- Surveillance (toutes les 500 ms) ----------------
$script:tick = 0
$timer = New-Object Windows.Forms.Timer; $timer.Interval = 500
$timer.Add_Tick({
    if ($script:pauseFin -ne [DateTime]::MinValue) {
        if (En-Pause) { return }
        Reprendre
    }
    $script:tick++

    # 1) Applications interdites : fermees des qu'elles s'ouvrent (toutes les secondes)
    if ($script:tick % 2 -eq 0) {
        foreach ($app in $Cfg.Apps) {
            if (-not $app.Interdite -or -not $app.Processus) { continue }
            foreach ($p in @(Get-Process -Name $app.Processus -ErrorAction SilentlyContinue)) {
                try {
                    $p.Kill(); $script:nbFermees++
                    Journal "Lancement" "Ferme : $($app.Processus)"
                    $lblInfo.Text = "Popups bloquees : $($script:nbBloquees)`nApplis fermees : $($script:nbFermees)`n`nDerniere :`n$($app.Processus) (lancement interdit)"
                } catch {}
            }
        }
    }

    # 2) Popups
    if (-not $chkActif.Checked) { return }
    $regles = foreach ($app in $Cfg.Apps) { foreach ($r in @($app.Popups)) { if ($r) { @{ P = $app.Processus; T = $r.Titre; C = $r.Classe } } } }
    if (-not $regles) { return }
    foreach ($h in [Win]::Visibles()) {
        $t = [Win]::Titre($h); $cl = $null; $n = $null
        foreach ($r in $regles) {
            if ($r.T -and $t.IndexOf($r.T, [StringComparison]::OrdinalIgnoreCase) -lt 0) { continue }
            if ($r.C) { if (-not $cl) { $cl = [Win]::Classe($h) }; if ($cl -ne $r.C) { continue } }
            $procId = [Win]::Pid($h)
            if (-not $n) { $n = NomProcessus $procId }
            if ($n -ine $r.P) { continue }
            if ($Cfg.Options.ProtegerPrincipale) {
                $pp = Get-Process -Id $procId -ErrorAction SilentlyContinue
                if ($pp -and $pp.MainWindowHandle -eq $h) { break }     # fenetre principale : on n'y touche pas
            }
            [void][Win]::PostMessage($h, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)   # WM_CLOSE
            $script:nbBloquees++
            $quoi = $(if ($t) { $t } else { $cl })
            Journal "Popup" "[$n] $quoi"
            $lblInfo.Text = "Popups bloquees : $($script:nbBloquees)`nApplis fermees : $($script:nbFermees)`n`nDerniere :`n[$n] $quoi"
            break
        }
    }
})

# ---------------- Icone pres de l'horloge ----------------
$tray = New-Object Windows.Forms.NotifyIcon
$tray.Icon = [Drawing.SystemIcons]::Shield; $tray.Text = "Bloqueur"; $tray.Visible = $true
$menu = New-Object Windows.Forms.ContextMenuStrip
[void]$menu.Items.Add("Ouvrir", $null, { $form.Show(); $form.WindowState = "Normal"; $form.Activate() })
[void]$menu.Items.Add("Pause 15 minutes", $null, { Mettre-En-Pause 15 })
[void]$menu.Items.Add("Reprendre", $null, { Reprendre })
[void]$menu.Items.Add("Quitter", $null, { $script:quitter = $true; $tray.Visible = $false; $form.Close() })
$tray.ContextMenuStrip = $menu
$tray.Add_DoubleClick({ $form.Show(); $form.WindowState = "Normal"; $form.Activate() })
$tray.Add_BalloonTipClicked({ if ($script:majDispo) { Mettre-A-Jour } })

# Fermer la fenetre = continuer en arriere-plan (Quitter via l'icone)
$form.Add_FormClosing({
    if (-not $script:quitter) {
        $_.Cancel = $true; $form.Hide()
        $tray.ShowBalloonTip(2000, "Bloqueur", "Toujours actif ici. Clic droit > Quitter pour arreter.", "Info")
    }
})
# Lance au demarrage de Windows : on reste discret pres de l'horloge
if ($Demarrage) { $form.Add_Shown({ $form.Hide() }) }

# Verification des mises a jour, quelques secondes apres le lancement
$timerMaj = New-Object Windows.Forms.Timer; $timerMaj.Interval = 5000
$timerMaj.Add_Tick({ $timerMaj.Stop(); if ($Cfg.Options.MajAuto) { Mettre-A-Jour -Silencieux } })

Maj-Options
Rafraichir
Appliquer-Theme $form
Maj-Etat
$chkActif.BringToFront()
$timer.Start(); $timerMaj.Start()
Journal "Programme" "Demarre (v$Version)"
[Windows.Forms.Application]::Run($form)
$tray.Dispose()
try { $mutex.ReleaseMutex() } catch {}
