# Mise en ligne MANUELLE de www.web-worker.fr sur Hostinger (secours).
# En temps normal, le déploiement est automatique : GitHub Actions (.github/workflows/deploy.yml)
# met le site en ligne à chaque push sur page-portfolio.
#
#   .\tools\deploy.ps1 -Test      vérifie la connexion SSH
#   .\tools\deploy.ps1 -DryRun     construit le site et montre ce qui changerait, sans rien envoyer
#   .\tools\deploy.ps1             met en ligne
#
#   1. git : vérifie qu'on est sur la branche de production (page-portfolio), sans modification
#      non commitée, et la met à jour depuis GitHub
#   2. build Astro (npm ci si besoin, puis npm run build)
#   3. compare dist/ avec le serveur (empreintes MD5) : seuls les fichiers différents sont envoyés
#   4. sauvegarde dans backups/<date>.tar.gz des fichiers en ligne qui vont être remplacés
#   5. envoi en une seule archive, puis vérification HTTP
#
# Authentification par clé SSH (~/.ssh/id_ed25519) : aucun mot de passe stocké.
# Rien n'est jamais supprimé sur le serveur : games/, staging/, _OLD/, le fichier de
# validation Google, etc. ne sont pas touchés. Seuls les fichiers produits par le build sont envoyés.

param([switch]$Test, [switch]$DryRun, [switch]$AnyBranch)
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
Set-Location $repo

$cfg = Get-Content (Join-Path $PSScriptRoot 'deploy.config.json') -Raw | ConvertFrom-Json
$target = "$($cfg.user)@$($cfg.host)"
$sshOpts = @('-p', "$($cfg.port)", '-o', 'BatchMode=yes', '-o', 'StrictHostKeyChecking=accept-new')
$scpOpts = @('-P', "$($cfg.port)", '-o', 'BatchMode=yes', '-o', 'StrictHostKeyChecking=accept-new')
$remote = $cfg.remoteDir

function Invoke-Remote([string]$cmd) {
    $out = & ssh @sshOpts $target $cmd
    if ($LASTEXITCODE -ne 0) { throw "Commande distante échouée : $cmd" }
    $out
}
function Invoke-Checked {
    $exe, $rest = $args
    & $exe @rest
    if ($LASTEXITCODE -ne 0) { throw "$exe $rest a échoué" }
}

Write-Host "Connexion à $target (port $($cfg.port))..."
Invoke-Remote "test -f '$remote/index.html' && echo 'OK : $remote'"
if ($Test) { return }

# --- 1. Git -------------------------------------------------------------
$branch = (& git rev-parse --abbrev-ref HEAD).Trim()
if ($branch -ne $cfg.branch -and -not $AnyBranch) {
    throw "Branche courante : $branch. La production se déploie depuis $($cfg.branch) (git switch $($cfg.branch)), ou relance avec -AnyBranch."
}
if (& git status --porcelain) {
    throw "Il y a des modifications non commitées : commite-les (ou mets-les de côté) avant de déployer."
}
if (-not $DryRun) {
    Invoke-Checked git pull -q --ff-only
}
Write-Host "Git : $branch @ $(& git rev-parse --short HEAD)"

# --- 2. Build -----------------------------------------------------------
$lock = Get-Item 'package-lock.json'
$npmStamp = 'node_modules/.package-lock.json'
if (-not (Test-Path $npmStamp) -or (Get-Item $npmStamp).LastWriteTime -lt $lock.LastWriteTime) {
    Write-Host "npm ci..."
    Invoke-Checked npm ci --no-audit --no-fund --silent
}
Write-Host "Build Astro..."
Invoke-Checked npm run build --silent
$dist = (Resolve-Path 'dist').Path

# --- 3. Quels fichiers diffèrent ? -------------------------------------
# On ne compare que les fichiers et dossiers produits par le build.
$entries = Get-ChildItem $dist -Force | ForEach-Object { "'$($_.Name)'" }
$remoteSums = @{}
Invoke-Remote "cd '$remote' && (find $($entries -join ' ') -type f -exec md5sum {} + 2>/dev/null; true)" | ForEach-Object {
    if ($_ -match '^([0-9a-f]{32})\s+(?:\./)?(.+)$') { $remoteSums[$Matches[2]] = $Matches[1] }
}
$changed = foreach ($f in Get-ChildItem $dist -Recurse -File -Force) {
    $rel = $f.FullName.Substring($dist.Length + 1) -replace '\\', '/'
    $sum = (Get-FileHash $f.FullName -Algorithm MD5).Hash.ToLower()
    if ($remoteSums[$rel] -ne $sum) {
        [pscustomobject]@{ Rel = $rel; New = -not $remoteSums.ContainsKey($rel) }
    }
}
if (-not $changed) { Write-Host "Le site est déjà à jour : rien à envoyer."; return }

Write-Host "Fichiers à envoyer ($(@($changed).Count)) :"
$changed | ForEach-Object { Write-Host ("  {0} {1}" -f $(if ($_.New) { '+' } else { '~' }), $_.Rel) }
if ($DryRun) { Write-Host "(DryRun : rien n'a été envoyé)"; return }

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$tmpRemote = ".deploy-$stamp"

# --- 4. Sauvegarde des fichiers remplacés ------------------------------
$replaced = @($changed | Where-Object { -not $_.New } | ForEach-Object { "'$($_.Rel)'" })
if ($replaced.Count) {
    New-Item -ItemType Directory -Force 'backups' | Out-Null
    $backup = "backups/$stamp.tar.gz"
    Invoke-Remote "cd '$remote' && tar -czf ~/$tmpRemote-backup.tar.gz $($replaced -join ' ')" | Out-Null
    Invoke-Checked scp @scpOpts "${target}:$tmpRemote-backup.tar.gz" $backup
    Invoke-Remote "rm -f ~/$tmpRemote-backup.tar.gz" | Out-Null
    Write-Host "Anciennes versions sauvegardées dans $backup"
}

# --- 5. Envoi en une seule archive -------------------------------------
$list = Join-Path $env:TEMP "deploy-$stamp.txt"
$archive = Join-Path $env:TEMP "deploy-$stamp.tar.gz"
[IO.File]::WriteAllLines($list, [string[]]($changed | ForEach-Object { $_.Rel }))
Invoke-Checked tar -czf $archive -C $dist -T $list
Invoke-Checked scp @scpOpts $archive "${target}:$tmpRemote.tar.gz"
Invoke-Remote "tar -xzf ~/$tmpRemote.tar.gz -C '$remote' && rm -f ~/$tmpRemote.tar.gz" | Out-Null
Remove-Item $list, $archive
Write-Host "Envoyé."

# --- 6. Vérification ----------------------------------------------------
$base = $cfg.siteUrl.TrimEnd('/')
foreach ($path in '/', '/experiences/', '/competences/', '/mentions-legales/', '/sitemap.xml', '/robots.txt') {
    $r = Invoke-WebRequest -Uri "$base$path" -UseBasicParsing -Headers @{ 'Cache-Control' = 'no-cache' }
    Write-Host ("  HTTP {0}  {1}" -f $r.StatusCode, "$base$path")
}
Write-Host "Mise en ligne terminée. (Le CDN d'Hostinger peut servir l'ancienne version quelques minutes :"
Write-Host " videz le cache dans hPanel > Performance > CDN si besoin.)"
