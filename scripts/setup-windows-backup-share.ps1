#Requires -RunAsAdministrator
<#
.SYNOPSIS
  Configura el recurs SMB HomelabBackups a %OFFSITE_BACKUP_DIR% per a la copia
  offsite de restic de la Raspberry Pi, amb usuari local limitat i regles de
  tallafocs nomes per al perfil Private/LAN.

.DESCRIPTION
  - Crea %OFFSITE_BACKUP_DIR% si no existeix.
  - Crea l'usuari local homelab-backup amb una contrasenya aleatoria forta
    (no es mostra mai per consola).
  - Comparteix la carpeta com a HomelabBackups amb permisos nomes per a aquest
    usuari i ACL NTFS restringida (SYSTEM, Administradors i homelab-backup).
  - Obre nomes TCP 445 i ICMPv4 echo (ping) des de LocalSubnet al perfil Private.
  - Desa les credencials CIFS a .local-secrets\smb-backup.credentials (ignorat
    per Git) i, si la clau SSH de la Pi funciona, les instal-la a la Pi a
    /etc/homelab/smb-backup.credentials (600 root).

  No modifica D:\GIT ni WindowsImageBackupOLD.
#>
[CmdletBinding()]
param(
    [string]$ShareName = 'HomelabBackups',
    [string]$Folder = '%OFFSITE_BACKUP_DIR%',
    [string]$UserName = 'homelab-backup',
    [string]$CredentialsOut,
    [string]$LogPath,
    [switch]$SkipPiDeploy
)

$ErrorActionPreference = 'Stop'
$script:LogPath = $null

function Write-Info {
    param([string]$Message)
    $line = "[HomelabBackups] $Message"
    Write-Host $line
    if ($script:LogPath) {
        try {
            Add-Content -LiteralPath $script:LogPath -Value ("{0} {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $line) -Encoding UTF8
        } catch { }
    }
}

function New-RandomSecret {
    param([int]$Length = 32)
    # Caracters segurs per a fitxers de credencials CIFS (sense comes, cometes ni barres).
    $chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789-_.'
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try {
        $sb = New-Object System.Text.StringBuilder
        # Garanteix majuscula, minuscula, digit i simbol.
        foreach ($c in 'Aa9-') { [void]$sb.Append($c) }
        while ($sb.Length -lt $Length) {
            $bytes = New-Object byte[] 64
            $rng.GetBytes($bytes)
            foreach ($b in $bytes) {
                if ($b -lt 228) {  # 228 = 4 * 57 per evitar biaix
                    [void]$sb.Append($chars[$b % $chars.Length])
                    if ($sb.Length -eq $Length) { break }
                }
            }
        }
        return $sb.ToString()
    } finally {
        $rng.Dispose()
    }
}

$repoRoot = Split-Path -Parent $PSScriptRoot
if (-not $CredentialsOut) {
    $CredentialsOut = Join-Path $repoRoot '.local-secrets\smb-backup.credentials'
}
if (-not $LogPath) {
    $LogPath = Join-Path $repoRoot '.local-secrets\setup-windows-backup-share.log'
}
$logDir = Split-Path -Parent $LogPath
if (-not (Test-Path -LiteralPath $logDir)) {
    New-Item -ItemType Directory -Path $logDir -Force | Out-Null
}
$script:LogPath = $LogPath
trap {
    Write-Info "ERROR: $($_.Exception.Message) (linia $($_.InvocationInfo.ScriptLineNumber))"
    exit 1
}
Write-Info "Inici configuracio HomelabBackups"

if (-not (Test-Path -LiteralPath $Folder)) {
    New-Item -ItemType Directory -Path $Folder -Force | Out-Null
    Write-Info "Creada la carpeta $Folder"
}

$credDir = Split-Path -Parent $CredentialsOut
if (-not (Test-Path -LiteralPath $credDir)) {
    New-Item -ItemType Directory -Path $credDir -Force | Out-Null
}

# 1) Usuari local limitat i credencials CIFS
$plainSecret = $null
$needWriteCreds = $false
$user = Get-LocalUser -Name $UserName -ErrorAction SilentlyContinue
if (-not $user) {
    $plainSecret = New-RandomSecret
    $secureSecret = ConvertTo-SecureString -String $plainSecret -AsPlainText -Force
    New-LocalUser -Name $UserName -Password $secureSecret -FullName 'Homelab backup SMB' `
        -Description 'Backup SMB Pi (limitat)' `
        -PasswordNeverExpires -UserMayNotChangePassword -AccountNeverExpires | Out-Null
    $needWriteCreds = $true
    Write-Info "Creat l'usuari local $UserName"
} else {
    Enable-LocalUser -Name $UserName -ErrorAction SilentlyContinue
    Set-LocalUser -Name $UserName -PasswordNeverExpires $true
    if (-not (Test-Path -LiteralPath $CredentialsOut)) {
        $plainSecret = New-RandomSecret
        $secureSecret = ConvertTo-SecureString -String $plainSecret -AsPlainText -Force
        Set-LocalUser -Name $UserName -Password $secureSecret
        $needWriteCreds = $true
        Write-Info "Contrasenya regenerada per a l'usuari existent $UserName (no hi havia fitxer de credencials)"
    } else {
        Write-Info "Usuari $UserName i credencials existents preservats"
    }
}

if ($needWriteCreds) {
    $credText = @(
        "username=$UserName"
        "password=$plainSecret"
        "domain=$env:COMPUTERNAME"
    ) -join "`n"
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($CredentialsOut, $credText + "`n", $utf8NoBom)
    $me = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    & icacls.exe $CredentialsOut /inheritance:r /grant:r '*S-1-5-18:F' '*S-1-5-32-544:F' "${me}:F" | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "No s'ha pogut ajustar l'ACL de $CredentialsOut" }
    Write-Info "Credencials CIFS desades a $CredentialsOut (contingut no mostrat)"
    $plainSecret = $null
}

# 2) Recurs compartit SMB nomes per a l'usuari de backup
$share = Get-SmbShare -Name $ShareName -ErrorAction SilentlyContinue
if ($share) {
    if ($share.Path -ne $Folder) {
        throw "Ja existeix el recurs $ShareName pero apunta a '$($share.Path)', no a '$Folder'"
    }
    Write-Info "Recurs SMB $ShareName ja existent a $Folder"
} else {
    New-SmbShare -Name $ShareName -Path $Folder -Description 'Homelab backups (Raspberry Pi)' | Out-Null
    Write-Info "Creat el recurs SMB $ShareName -> $Folder"
}
$backupPrincipal = "$env:COMPUTERNAME\$UserName"
$existingAccess = @(Get-SmbShareAccess -Name $ShareName)
foreach ($entry in $existingAccess) {
    Revoke-SmbShareAccess -Name $ShareName -AccountName $entry.AccountName -Force -ErrorAction SilentlyContinue | Out-Null
}
Grant-SmbShareAccess -Name $ShareName -AccountName $backupPrincipal -AccessRight Full -Force | Out-Null
Write-Info "Permisos SMB: nomes $backupPrincipal (Full)"

# 3) ACL NTFS: treu herencia i deixa nomes SYSTEM, Administradors i l'usuari de backup
& icacls.exe $Folder /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' "${backupPrincipal}:(OI)(CI)M" | Out-Null
if ($LASTEXITCODE -ne 0) { throw "No s'han pogut ajustar els permisos NTFS de $Folder" }
Write-Info "Permisos NTFS restringits a SYSTEM, Administradors i $backupPrincipal"

# 4) Tallafocs: nomes LAN privada (TCP 445 i ping)
$fwNameSmb = 'HomelabBackups-SMB445-PrivateLAN'
$fwNamePing = 'HomelabBackups-ICMPv4Echo-PrivateLAN'
Get-NetFirewallRule -DisplayName $fwNameSmb -ErrorAction SilentlyContinue | Remove-NetFirewallRule
Get-NetFirewallRule -DisplayName $fwNamePing -ErrorAction SilentlyContinue | Remove-NetFirewallRule
New-NetFirewallRule -DisplayName $fwNameSmb -Description 'Permet SMB 445 a HomelabBackups nomes des de la LAN privada' `
    -Direction Inbound -Action Allow -Protocol TCP -LocalPort 445 -Profile Private -RemoteAddress LocalSubnet -Enabled True | Out-Null
New-NetFirewallRule -DisplayName $fwNamePing -Description 'Permet ping (ICMPv4 echo) nomes des de la LAN privada' `
    -Direction Inbound -Action Allow -Protocol ICMPv4 -IcmpType 8 -Profile Private -RemoteAddress LocalSubnet -Enabled True | Out-Null
Write-Info "Tallafocs: regles $fwNameSmb i $fwNamePing actives nomes a Private/LocalSubnet"

$pcIp = (Get-NetIPAddress -AddressFamily IPv4 -InterfaceAlias 'Ethernet' -ErrorAction SilentlyContinue |
    Where-Object { $_.IPAddress -notlike '169.254.*' } | Select-Object -First 1).IPAddress
if ($pcIp) {
    Write-Info "IP LAN del PC: $pcIp"
}

# 5) Instal-lacio automatica de les credencials a la Pi per SSH (opcional pero per defecte)
$deployed = $false
if (-not $SkipPiDeploy) {
    $sshCmd = Get-Command ssh.exe -ErrorAction SilentlyContinue
    $scpCmd = Get-Command scp.exe -ErrorAction SilentlyContinue
    if ($sshCmd -and $scpCmd) {
        $remoteTmp = "/tmp/homelab-smb-backup-$([guid]::NewGuid().ToString('N'))"
        try {
            & $sshCmd.Source -o BatchMode=yes -o ConnectTimeout=10 homelab "umask 077; : > '$remoteTmp'" 2>$null
            if ($LASTEXITCODE -eq 0) {
                & $scpCmd.Source -q -o BatchMode=yes -o ConnectTimeout=10 $CredentialsOut "homelab:$remoteTmp" 2>$null
                if ($LASTEXITCODE -eq 0) {
                    $remoteInstall = "if sudo -n install -o root -g root -m 600 '$remoteTmp' /etc/homelab/smb-backup.credentials; then rm -f '$remoteTmp'; else rm -f '$remoteTmp'; exit 1; fi"
                    & $sshCmd.Source -o BatchMode=yes -o ConnectTimeout=10 homelab $remoteInstall 2>$null
                    if ($LASTEXITCODE -eq 0) { $deployed = $true }
                }
            }
        } catch {
            $deployed = $false
        }
        if (-not $deployed) {
            try { & $sshCmd.Source -o BatchMode=yes -o ConnectTimeout=8 homelab "rm -f '$remoteTmp'" 2>$null | Out-Null } catch { }
        }
    }
}
if ($deployed) {
    Write-Info "Credencials instal-lades automaticament a la Pi (/etc/homelab/smb-backup.credentials, 600 root)"
    Write-Info "Provant la primera copia offsite des de la Pi..."
    & $sshCmd.Source -o BatchMode=yes -o ConnectTimeout=15 homelab 'sudo -n /opt/homelab/scripts/sync-offsite.sh' 2>&1 |
        ForEach-Object { Write-Info "  Pi: $_" }
    if ($LASTEXITCODE -eq 0) {
        Write-Info "Primera sincronitzacio offsite completada correctament"
    } else {
        Write-Info "AVIS: la primera sincronitzacio offsite ha fallat (exit $LASTEXITCODE); revisa journalctl -t homelab-offsite a la Pi"
    }
} else {
    Write-Info "No s'ha pogut instal-lar automaticament a la Pi. Copia $CredentialsOut a /etc/homelab/smb-backup.credentials (chmod 600) des de l'usuari homelab-admin."
}

Write-Info "Fet. No s'ha mostrat cap contrasenya."
Write-Info "Log: $LogPath"
