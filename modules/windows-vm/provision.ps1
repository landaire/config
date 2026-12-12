# Runs once, elevated, at the first logon of the windows-vm guest
# (modules/windows-vm.mod.nix). Installs the OpenSSH server with key-only
# logon for the keys of keys.nix and replaces the initial password.
#
# It deliberately installs no build tools and changes no build-relevant
# setting such as long path support: the guest is a clean machine on which
# the Windows build of xenonite is tested.
$ErrorActionPreference = "Stop"

$Config = $PSScriptRoot
Start-Transcript -Path "C:\Windows\Temp\provision.log"

# The virtio drivers that Windows PE loaded are not all in the driver store
# of the installed system.
& pnputil.exe /add-driver (Join-Path $Config "drivers\*.inf") /subdirs /install
# pnputil returns 259 when no driver needed installing.
if ($LASTEXITCODE -ne 0 -and $LASTEXITCODE -ne 259 -and $LASTEXITCODE -ne 3010) {
    throw "pnputil failed with exit code $LASTEXITCODE."
}

$msi = Get-ChildItem -Path $Config -Filter "OpenSSH-Win64-*.msi" | Select-Object -First 1
$install = Start-Process -Wait -PassThru -FilePath msiexec.exe -ArgumentList @("/i", "`"$($msi.FullName)`"", "/qn", "/norestart")
if ($install.ExitCode -ne 0 -and $install.ExitCode -ne 3010) {
    throw "The OpenSSH installer failed with exit code $($install.ExitCode)."
}

# sshd reads the keys of members of Administrators from this file only, and
# only while Administrators and SYSTEM alone may write it.
$sshData = Join-Path $env:ProgramData "ssh"
New-Item -ItemType Directory -Force -Path $sshData | Out-Null
$keys = Join-Path $sshData "administrators_authorized_keys"
Copy-Item -Force -Path (Join-Path $Config "administrators_authorized_keys") -Destination $keys
& icacls.exe $keys /inheritance:r /grant "*S-1-5-32-544:F" /grant "*S-1-5-18:F" | Out-Null
if ($LASTEXITCODE -ne 0) {
    throw "icacls failed with exit code $LASTEXITCODE."
}

$sshdConfig = Join-Path $sshData "sshd_config"
if (-not (Test-Path $sshdConfig)) {
    Copy-Item -Path (Join-Path $env:ProgramFiles "OpenSSH\sshd_config_default") -Destination $sshdConfig
}
# Directives take their first value, so these must precede the Match block of
# the default configuration.
$text = Get-Content -Raw -Path $sshdConfig
$text = "PasswordAuthentication no`r`nKbdInteractiveAuthentication no`r`n" + $text
Set-Content -Encoding ascii -Path $sshdConfig -Value $text

New-ItemProperty -Force -Path "HKLM:\SOFTWARE\OpenSSH" -Name DefaultShell -PropertyType String `
    -Value (Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe") | Out-Null

if (-not (Get-NetFirewallRule -Name "OpenSSH-Server-In-TCP" -ErrorAction SilentlyContinue)) {
    New-NetFirewallRule -Name "OpenSSH-Server-In-TCP" -DisplayName "OpenSSH Server (sshd)" `
        -Enabled True -Direction Inbound -Protocol TCP -Action Allow -LocalPort 22 | Out-Null
}
Set-Service -Name sshd -StartupType Automatic
Restart-Service -Name sshd

# The host stops the guest with the ACPI power button.
& powercfg.exe /setacvalueindex SCHEME_CURRENT SUB_BUTTONS PBUTTONACTION 3
& powercfg.exe /change standby-timeout-ac 0
& powercfg.exe /change monitor-timeout-ac 0
& powercfg.exe /hibernate off

# Updates download but do not install or restart the guest during a build.
$au = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU"
New-Item -Force -Path $au | Out-Null
New-ItemProperty -Force -Path $au -Name AUOptions -PropertyType DWord -Value 3 | Out-Null
New-ItemProperty -Force -Path $au -Name NoAutoRebootWithLoggedOnUsers -PropertyType DWord -Value 1 | Out-Null

# Real-time scanning of build outputs makes builds several times slower.
New-Item -ItemType Directory -Force -Path "C:\src" | Out-Null
Add-MpPreference -ExclusionPath "C:\src"

# Logon is by key from here on. The password is random and not recorded.
$winlogon = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon"
Set-ItemProperty -Path $winlogon -Name AutoAdminLogon -Value "0"
Remove-ItemProperty -Path $winlogon -Name DefaultPassword -ErrorAction SilentlyContinue
$bytes = New-Object byte[] 32
[System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
$password = ConvertTo-SecureString -AsPlainText -Force ([Convert]::ToBase64String($bytes))
Set-LocalUser -Name $env:USERNAME -Password $password -PasswordNeverExpires $true

Stop-Transcript
