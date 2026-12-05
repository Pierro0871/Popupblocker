# ============================================================
#  Bloqueur - popups et Internet (Windows)
#  - Ferme automatiquement les popups choisies des applications
#  - Coupe Internet a une application (case a cocher, Pare-feu Windows)
#  - Mise a jour depuis GitHub
#  Lancer via "Lancer Bloqueur.bat".
# ============================================================
$Version = "2.2.0"
$Depot   = "Pierro0871/Popupblocker"
$Branche = "main"

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$LogErr = Join-Path $PSScriptRoot "erreur.log"
trap {
    "$(Get-Date)  $_`n$($_.ScriptStackTrace)" | Add-Content $LogErr
    [System.Windows.Forms.MessageBox]::Show("Erreur : $_`n`nDetails dans erreur.log", "Bloqueur") | Out-Null
    exit 1
}

# Droits administrateur (necessaires pour le Pare-feu)
$estAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $estAdmin) {
    Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File `"$PSCommandPath`""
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
}
"@

# ---------------- Configuration ----------------
# Une entree par application :
#   Processus (nom sans .exe), Chemin (.exe), Internet (coupe ou non), Popups (liste de {Titre, Classe})
$CfgPath = Join-Path $PSScriptRoot "config.json"
$Cfg = @{ Apps = @() }

function Nouvelle-App($proc, $chemin = "") {
    @{ Processus = [string]$proc; Chemin = [string]$chemin; Internet = $false; Popups = @() }
}

if (Test-Path $CfgPath) {
    $j = Get-Content $CfgPath -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($j.Apps) {
        $Cfg.Apps = @(foreach ($a in @($j.Apps)) {
            if (-not $a) { continue }
            $app = Nouvelle-App $a.Processus $a.Chemin
            $app.Internet = [bool]$a.Internet
            $app.Popups = @(foreach ($p in @($a.Popups)) { if ($p) { @{ Titre = [string]$p.Titre; Classe = [string]$p.Classe } } })
            $app
        })
    } else {
        # Ancien format (v1) : on convertit
        foreach ($p in @($j.Popups)) {
            if (-not $p) { continue }
            $app = $Cfg.Apps | Where-Object { $_.Processus -ieq $p.Processus } | Select-Object -First 1
            if (-not $app) { $app = Nouvelle-App $p.Processus; $Cfg.Apps += $app }
            $app.Popups += @{ Titre = [string]$p.Titre; Classe = [string]$p.Classe }
        }
        foreach ($chem in @($j.Internet)) {
            if (-not $chem) { continue }
            $nom = [IO.Path]::GetFileNameWithoutExtension($chem)
            $app = $Cfg.Apps | Where-Object { $_.Processus -ieq $nom } | Select-Object -First 1
            if (-not $app) { $app = Nouvelle-App $nom; $Cfg.Apps += $app }
            $app.Chemin = [string]$chem; $app.Internet = $true
        }
    }
}
function Sauver { $Cfg | ConvertTo-Json -Depth 6 | Set-Content $CfgPath -Encoding UTF8 }

function NomProcessus($procId) {
    $p = Get-Process -Id $procId -ErrorAction SilentlyContinue
    if ($p) { $p.ProcessName } else { "" }
}
function CheminProcessus($procId) {
    $p = Get-Process -Id $procId -ErrorAction SilentlyContinue
    if ($p) { [string]$p.Path } else { "" }
}

# ---------------- Pare-feu ----------------
$Groupe = "BloqueurPerso"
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
    } else {
        Debloquer-Exe $app.Chemin
        $app.Internet = $false
    }
    $true
}

# ---------------- Mise a jour depuis GitHub ----------------
function Mettre-A-Jour {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $base = "https://raw.githubusercontent.com/$Depot/$Branche"
    $anti = "?t=" + [DateTime]::Now.Ticks     # evite le cache
    try {
        $distante = (Invoke-WebRequest "$base/version.txt$anti" -UseBasicParsing -TimeoutSec 15).Content.Trim()
    } catch {
        [Windows.Forms.MessageBox]::Show("Impossible de joindre GitHub :`n$($_.Exception.Message)", "Mise a jour") | Out-Null
        return
    }
    if ([version]$distante -le [version]$Version) {
        [Windows.Forms.MessageBox]::Show("Tu as deja la derniere version ($Version).", "Mise a jour") | Out-Null
        return
    }
    $rep = [Windows.Forms.MessageBox]::Show("Nouvelle version $distante disponible (tu as $Version).`nInstaller maintenant ?",
        "Mise a jour", "YesNo", "Question")
    if ($rep -ne "Yes") { return }

    $tmp = Join-Path $env:TEMP "BloqueurApp_maj.ps1"
    Invoke-WebRequest "$base/BloqueurApp.ps1$anti" -UseBasicParsing -OutFile $tmp -TimeoutSec 30
    # Verifie que le fichier telecharge est un script valide avant de remplacer
    $erreurs = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($tmp, [ref]$null, [ref]$erreurs)
    if ($erreurs.Count -or (Get-Item $tmp).Length -lt 1000) {
        [Windows.Forms.MessageBox]::Show("Le fichier telecharge semble invalide, mise a jour annulee.", "Mise a jour") | Out-Null
        return
    }
    Copy-Item $PSCommandPath "$PSCommandPath.bak" -Force          # sauvegarde de l'ancienne version
    Copy-Item $tmp $PSCommandPath -Force
    try { Invoke-WebRequest "$base/Lancer%20Bloqueur.bat$anti" -UseBasicParsing -OutFile (Join-Path $PSScriptRoot "Lancer Bloqueur.bat") -TimeoutSec 15 } catch {}

    [Windows.Forms.MessageBox]::Show("Mise a jour installee. Le programme va redemarrer.", "Mise a jour") | Out-Null
    Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File `"$PSCommandPath`""
    $script:quitter = $true; $tray.Visible = $false; $form.Close()
}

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

# ---------------- Fenetre principale ----------------
$form = New-Object Windows.Forms.Form
$form.Text = "Bloqueur - popups et Internet  (v$Version)"
$form.Size = New-Object Drawing.Size(820, 500)
$form.MinimumSize = New-Object Drawing.Size(700, 400)
$form.StartPosition = "CenterScreen"
$form.Font = New-Object Drawing.Font("Segoe UI", 9)

$form.Controls.Add((Lbl "Coche la case Internet d'une application pour lui couper Internet. Double-clic sur une ligne pour la modifier." 10 10))

$grid = New-Object Windows.Forms.DataGridView
$grid.Location = New-Object Drawing.Point(10, 32); $grid.Size = New-Object Drawing.Size(580, 420)
$grid.Anchor = "Top,Bottom,Left,Right"
$grid.AllowUserToAddRows = $false; $grid.AllowUserToDeleteRows = $false; $grid.AllowUserToResizeRows = $false
$grid.ReadOnly = $true; $grid.MultiSelect = $false; $grid.RowHeadersVisible = $false
$grid.SelectionMode = "FullRowSelect"; $grid.BackgroundColor = [Drawing.SystemColors]::Window
$grid.AutoSizeColumnsMode = "Fill"
foreach ($c in @(@("Application", 30), @("Popups bloquees", 40), @("Programme", 30))) {
    $col = New-Object Windows.Forms.DataGridViewTextBoxColumn
    $col.HeaderText = $c[0]; $col.FillWeight = $c[1]; [void]$grid.Columns.Add($col)
}
$colNet = New-Object Windows.Forms.DataGridViewCheckBoxColumn
$colNet.HeaderText = "Internet coupe"; $colNet.AutoSizeMode = "None"; $colNet.Width = 95
[void]$grid.Columns.Add($colNet)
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
        $i = $grid.Rows.Add([string]$app.Processus, [string]$(if ($txt) { $txt } else { "-" }), $prog, [bool]$app.Internet)
        $grid.Rows[$i].Tag = $app
    }
}

# Clic sur la case Internet = couper / rendre Internet
$grid.Add_CellContentClick({
    param($s, $e)
    if ($e.RowIndex -lt 0 -or $e.ColumnIndex -ne 3) { return }
    $ligne = $grid.Rows[$e.RowIndex]; $app = $ligne.Tag
    $ok = $false
    try { $ok = Appliquer-Internet $app (-not [bool]$app.Internet) }
    catch { [Windows.Forms.MessageBox]::Show("Echec du Pare-feu : $($_.Exception.Message)", "Bloqueur") | Out-Null }
    Sauver
    $ligne.Cells[3].Value = [bool]$app.Internet
    $ligne.Cells[2].Value = [string]$(if ($app.Chemin) { Split-Path $app.Chemin -Leaf } else { "" })
    if (-not $ok) { [Windows.Forms.MessageBox]::Show("Programme introuvable : Internet n'a pas ete modifie.", "Bloqueur") | Out-Null }
})

# --- Saisie / modification d'une regle de popup ---
function Saisir-Regle($titre = "", $classe = "") {
    $d = New-Object Windows.Forms.Form
    $d.Text = "Regle de popup"; $d.Size = New-Object Drawing.Size(420, 220); $d.StartPosition = "CenterParent"
    $d.FormBorderStyle = "FixedDialog"; $d.MaximizeBox = $false; $d.Font = $form.Font
    $tb = New-Object Windows.Forms.TextBox; $tb.Location = New-Object Drawing.Point(10, 32); $tb.Width = 380; $tb.Text = $titre
    $tc = New-Object Windows.Forms.TextBox; $tc.Location = New-Object Drawing.Point(10, 82); $tc.Width = 380; $tc.Text = $classe
    $note = Lbl "Laisse vide ce qui ne sert pas (il faut au moins l'un des deux)." 10 110
    $note.ForeColor = [Drawing.Color]::Gray
    $ok = Bouton "OK" 210 138 85; $ok.DialogResult = "OK"
    $an = Bouton "Annuler" 305 138 85; $an.DialogResult = "Cancel"
    $d.Controls.AddRange(@((Lbl "Le titre de la popup contient :" 10 12), $tb,
        (Lbl "Type de fenetre (classe) - utile si la popup n'a pas de titre :" 10 62), $tc, $note, $ok, $an))
    $d.AcceptButton = $ok; $d.CancelButton = $an
    if ($d.ShowDialog() -eq "OK" -and ($tb.Text.Trim() -or $tc.Text.Trim())) {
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
    foreach ($x in ($lignes | Sort-Object App)) {
        $it = New-Object Windows.Forms.ListViewItem([string]$x.App)
        [void]$it.SubItems.Add([string]$(if ($x.Titre) { $x.Titre } else { "(sans titre)" }))
        [void]$it.SubItems.Add([string]$x.Classe); [void]$it.SubItems.Add([string]$x.Taille)
        $it.Tag = $x; [void]$l.Items.Add($it)
    }
    $ok = Bouton "Bloquer cette fenetre" 575 390; $ok.DialogResult = "OK"; $ok.Anchor = "Bottom,Right"
    $d.Controls.AddRange(@($l, $ok)); $l.Add_DoubleClick({ $d.DialogResult = "OK" })
    if ($d.ShowDialog() -eq "OK" -and $l.SelectedItems.Count) { return $l.SelectedItems[0].Tag }
    $null
}

# --- Ajouter / modifier une application ---
function Modifier-App($app) {
    $nouveau = -not $app
    $d = New-Object Windows.Forms.Form
    $d.Text = $(if ($nouveau) { "Ajouter une application" } else { "Modifier $($app.Processus)" })
    $d.Size = New-Object Drawing.Size(520, 470); $d.StartPosition = "CenterParent"
    $d.FormBorderStyle = "FixedDialog"; $d.MaximizeBox = $false; $d.Font = $form.Font

    $cb = New-Object Windows.Forms.ComboBox; $cb.Location = New-Object Drawing.Point(10, 32); $cb.Width = 480
    $procs = @{}
    foreach ($p in (Get-Process | Sort-Object ProcessName)) {
        if (-not $procs.ContainsKey($p.ProcessName)) { $procs[$p.ProcessName] = [string]$p.Path; [void]$cb.Items.Add([string]$p.ProcessName) }
    }
    $tp = New-Object Windows.Forms.TextBox; $tp.Location = New-Object Drawing.Point(10, 82); $tp.Width = 380
    $bp = Bouton "Parcourir..." 395 80 95
    $chk = New-Object Windows.Forms.CheckBox; $chk.Text = "Couper Internet a cette application"
    $chk.Location = New-Object Drawing.Point(10, 115); $chk.AutoSize = $true

    $lr = New-Object Windows.Forms.ListView
    $lr.View = "Details"; $lr.FullRowSelect = $true; $lr.GridLines = $true
    $lr.Location = New-Object Drawing.Point(10, 170); $lr.Size = New-Object Drawing.Size(380, 200)
    [void]$lr.Columns.Add("Titre contient", 220); [void]$lr.Columns.Add("Type (classe)", 150)
    $ba = Bouton "Ajouter" 395 170 95
    $bm = Bouton "Modifier" 395 205 95
    $br = Bouton "Retirer" 395 240 95
    $ok = Bouton "OK" 300 390 90; $ok.DialogResult = "OK"
    $an = Bouton "Annuler" 400 390 90; $an.DialogResult = "Cancel"

    function Ligne-Regle($r) {
        $it = New-Object Windows.Forms.ListViewItem([string]$r.Titre); [void]$it.SubItems.Add([string]$r.Classe); $it.Tag = $r; $it
    }
    if (-not $nouveau) {
        $cb.Text = $app.Processus; $tp.Text = $app.Chemin; $chk.Checked = [bool]$app.Internet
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
        (Lbl "Programme (.exe) - necessaire pour couper Internet :" 10 62), $tp, $bp, $chk,
        (Lbl "Popups a fermer automatiquement :" 10 150), $lr, $ba, $bm, $br, $ok, $an))
    $d.AcceptButton = $ok; $d.CancelButton = $an

    if ($d.ShowDialog() -ne "OK" -or -not $cb.Text.Trim()) { return }

    if ($nouveau) { $app = Nouvelle-App ""; $Cfg.Apps += $app }
    $ancienChemin = $app.Chemin; $ancienInternet = [bool]$app.Internet
    $app.Processus = $cb.Text.Trim()
    $app.Chemin = $tp.Text.Trim()
    $app.Popups = @(foreach ($it in $lr.Items) { $it.Tag })
    # Internet : on retire l'ancienne regle puis on applique la nouvelle
    if ($ancienInternet) { Debloquer-Exe $ancienChemin; $app.Internet = $false }
    if ($chk.Checked) {
        try { if (-not (Appliquer-Internet $app $true)) { [Windows.Forms.MessageBox]::Show("Programme introuvable : Internet n'a pas ete coupe.", "Bloqueur") | Out-Null } }
        catch { [Windows.Forms.MessageBox]::Show("Echec du Pare-feu : $($_.Exception.Message)", "Bloqueur") | Out-Null }
    }
    Sauver; Rafraichir
}

# ---------------- Applications au demarrage de Windows ----------------
# Meme methode que le Gestionnaire des taches (cles "StartupApproved") : reversible.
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
            [pscustomobject]@{ Nom = $nom; Commande = [string]$k.GetValue($nom); Lieu = $src.Lieu
                               Ruche = $src.Ruche; Appr = $src.Appr }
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
            [pscustomobject]@{ Nom = $fi.Name; Commande = $fi.FullName; Lieu = $dos.Lieu
                               Ruche = $dos.Ruche; Appr = "StartupFolder" }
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
function Fenetre-Demarrage {
    $d = New-Object Windows.Forms.Form
    $d.Text = "Applications lancees au demarrage de Windows"; $d.Size = New-Object Drawing.Size(820, 480)
    $d.StartPosition = "CenterParent"; $d.Font = $form.Font
    $info = Lbl "Decoche une application pour l'empecher de se lancer au demarrage (prend effet au prochain demarrage)." 10 10
    $l = New-Object Windows.Forms.ListView
    $l.View = "Details"; $l.FullRowSelect = $true; $l.GridLines = $true; $l.CheckBoxes = $true
    $l.Location = New-Object Drawing.Point(10, 34); $l.Size = New-Object Drawing.Size(785, 350); $l.Anchor = "Top,Bottom,Left,Right"
    [void]$l.Columns.Add("Application (case = se lance)", 200); [void]$l.Columns.Add("Commande", 390); [void]$l.Columns.Add("Emplacement", 180)
    $script:chargeDem = $false
    $remplir = {
        $script:chargeDem = $true; $l.Items.Clear()
        foreach ($e in (@(Lister-Demarrage) | Sort-Object Nom)) {
            $it = New-Object Windows.Forms.ListViewItem([string]$e.Nom)
            [void]$it.SubItems.Add([string]$e.Commande); [void]$it.SubItems.Add([string]$e.Lieu)
            $it.Checked = (Demarrage-Actif $e); $it.Tag = $e
            if (-not $it.Checked) { $it.ForeColor = [Drawing.Color]::Gray }
            [void]$l.Items.Add($it)
        }
        $script:chargeDem = $false
    }
    $l.Add_ItemChecked({
        param($s, $ev)
        if ($script:chargeDem) { return }
        try {
            Regler-Demarrage $ev.Item.Tag $ev.Item.Checked
            $ev.Item.ForeColor = $(if ($ev.Item.Checked) { [Drawing.SystemColors]::WindowText } else { [Drawing.Color]::Gray })
        } catch {
            [Windows.Forms.MessageBox]::Show("Impossible de modifier : $($_.Exception.Message)", "Demarrage") | Out-Null
        }
    })
    $bRaf = Bouton "Actualiser" 10 395 110; $bRaf.Anchor = "Bottom,Left"; $bRaf.Add_Click($remplir)
    $bOuv = Bouton "Ouvrir l'emplacement" 130 395 170; $bOuv.Anchor = "Bottom,Left"
    $bOuv.Add_Click({
        if (-not $l.SelectedItems.Count) { return }
        $e = $l.SelectedItems[0].Tag
        if ($e.Appr -eq "StartupFolder") { Start-Process explorer.exe "/select,`"$($e.Commande)`"" }
        else {
            $exe = $(if ($e.Commande -match '^\s*"([^"]+)"') { $matches[1] } else { ($e.Commande -split '\s+')[0] })
            if (Test-Path $exe) { Start-Process explorer.exe "/select,`"$exe`"" }
        }
    })
    $bFer = Bouton "Fermer" 695 395 100; $bFer.Anchor = "Bottom,Right"; $bFer.DialogResult = "OK"
    $d.Controls.AddRange(@($info, $l, $bRaf, $bOuv, $bFer))
    & $remplir
    [void]$d.ShowDialog()
}

# ---------------- Boutons de droite ----------------
$x = 600
$bPopup   = Bouton "Bloquer une popup ouverte" $x 32
$bAjout   = Bouton "Ajouter une application" $x 70
$bModif   = Bouton "Modifier" $x 108
$bSuppr   = Bouton "Supprimer" $x 146
$chkActif = New-Object Windows.Forms.CheckBox
$chkActif.Text = "Blocage des popups actif"; $chkActif.Location = New-Object Drawing.Point($x, 195); $chkActif.AutoSize = $false; $chkActif.Size = New-Object Drawing.Size(185, 24); $chkActif.Checked = $true
$lblInfo = New-Object Windows.Forms.Label
$lblInfo.Location = New-Object Drawing.Point($x, 222); $lblInfo.Size = New-Object Drawing.Size(190, 140)
$lblInfo.Text = "Popups bloquees : 0"
$bDem = Bouton "Demarrage de Windows..." $x 382
$bDem.Anchor = "Bottom,Right"
$bMaj = Bouton "Mise a jour" $x 420
$bMaj.Anchor = "Bottom,Right"
foreach ($c in $bPopup, $bAjout, $bModif, $bSuppr, $chkActif, $lblInfo) { $c.Anchor = "Top,Right" }
$form.Controls.AddRange(@($bPopup, $bAjout, $bModif, $bSuppr, $chkActif, $lblInfo, $bDem, $bMaj))

$bPopup.Add_Click({
    $f = Choisir-Fenetre; if (-not $f) { return }
    $r = $(if ($f.Titre) { Saisir-Regle $f.Titre "" } else { Saisir-Regle "" $f.Classe })
    if (-not $r) { return }
    $app = $Cfg.Apps | Where-Object { $_.Processus -ieq $f.App } | Select-Object -First 1
    if (-not $app) { $app = Nouvelle-App $f.App $f.Chemin; $Cfg.Apps += $app }
    if (-not $app.Chemin) { $app.Chemin = [string]$f.Chemin }
    $app.Popups = @($app.Popups) + $r
    Sauver; Rafraichir
})
$bAjout.Add_Click({ Modifier-App $null })
$bModif.Add_Click({ $app = App-Selectionnee; if ($app) { Modifier-App $app } })
$grid.Add_CellDoubleClick({ param($s, $e); if ($e.RowIndex -ge 0 -and $e.ColumnIndex -ne 3) { Modifier-App $grid.Rows[$e.RowIndex].Tag } })
$bSuppr.Add_Click({
    $app = App-Selectionnee; if (-not $app) { return }
    $rep = [Windows.Forms.MessageBox]::Show("Retirer $($app.Processus) ?$(if ($app.Internet) { "`nSon acces Internet sera retabli." })", "Bloqueur", "YesNo")
    if ($rep -ne "Yes") { return }
    if ($app.Internet) { Debloquer-Exe $app.Chemin }
    $Cfg.Apps = @($Cfg.Apps | Where-Object { -not [object]::ReferenceEquals($_, $app) })
    Sauver; Rafraichir
})
$bMaj.Add_Click({ Mettre-A-Jour })
$bDem.Add_Click({ Fenetre-Demarrage })

# ---------------- Surveillance des popups (toutes les 500 ms) ----------------
$script:nbBloquees = 0
$timer = New-Object Windows.Forms.Timer; $timer.Interval = 500
$timer.Add_Tick({
    if (-not $chkActif.Checked) { return }
    $regles = foreach ($app in $Cfg.Apps) { foreach ($r in @($app.Popups)) { if ($r) { @{ P = $app.Processus; T = $r.Titre; C = $r.Classe } } } }
    if (-not $regles) { return }
    foreach ($h in [Win]::Visibles()) {
        $t = [Win]::Titre($h); $c = $null; $n = $null
        foreach ($r in $regles) {
            if ($r.T -and $t.IndexOf($r.T, [StringComparison]::OrdinalIgnoreCase) -lt 0) { continue }
            if ($r.C) { if (-not $c) { $c = [Win]::Classe($h) }; if ($c -ne $r.C) { continue } }
            if (-not $n) { $n = NomProcessus ([Win]::Pid($h)) }
            if ($n -ieq $r.P) {
                [void][Win]::PostMessage($h, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)   # WM_CLOSE
                $script:nbBloquees++
                $lblInfo.Text = "Popups bloquees : $($script:nbBloquees)`n`nDerniere :`n[$n] $(if ($t) { $t } else { $c })"
                break
            }
        }
    }
})
$timer.Start()

# ---------------- Icone pres de l'horloge ----------------
$tray = New-Object Windows.Forms.NotifyIcon
$tray.Icon = [Drawing.SystemIcons]::Shield; $tray.Text = "Bloqueur"; $tray.Visible = $true
$menu = New-Object Windows.Forms.ContextMenuStrip
[void]$menu.Items.Add("Ouvrir", $null, { $form.Show(); $form.WindowState = "Normal"; $form.Activate() })
[void]$menu.Items.Add("Quitter", $null, { $script:quitter = $true; $tray.Visible = $false; $form.Close() })
$tray.ContextMenuStrip = $menu
$tray.Add_DoubleClick({ $form.Show(); $form.WindowState = "Normal"; $form.Activate() })

# Fermer la fenetre = continuer en arriere-plan (Quitter via l'icone)
$form.Add_FormClosing({
    if (-not $script:quitter) {
        $_.Cancel = $true; $form.Hide()
        $tray.ShowBalloonTip(2000, "Bloqueur", "Toujours actif ici. Clic droit > Quitter pour arreter.", "Info")
    }
})

$chkActif.BringToFront()
Rafraichir
[Windows.Forms.Application]::Run($form)
$tray.Dispose()
