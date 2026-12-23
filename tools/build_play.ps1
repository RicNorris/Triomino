# Makes the app file for Google Play: builds/tresquina.aab
#
#   tools/build_play.ps1 -NewKey    Once: creates the upload key, then stops.
#   tools/build_play.ps1            Every release: builds and signs the app file.
#
# The password is typed here and is never saved. The key lives outside the project,
# so it cannot end up on GitHub. Keep a second copy of it and of the password.
# Raise version/code in export_presets.cfg before every new upload.
param(
	[switch]$NewKey,
	[string]$KeyPath = (Join-Path $HOME 'tresquina-key\upload.jks'),
	[string]$Godot = $(if ($env:GODOT) { $env:GODOT } else { 'C:\Ricardo\Godot_v4.7.1-stable_win64.exe' })
)
$ErrorActionPreference = 'Stop'
$project = Split-Path $PSScriptRoot
$output = Join-Path $project 'builds\tresquina.aab'

function Read-KeyPassword([string]$prompt) {
	# TRESQUINA_KEY_PASSWORD is for automatic tests with a throwaway key.
	if ($env:TRESQUINA_KEY_PASSWORD) { return $env:TRESQUINA_KEY_PASSWORD }
	[Net.NetworkCredential]::new('', (Read-Host $prompt -AsSecureString)).Password
}

$names = 'KEY_PASS', 'GODOT_ANDROID_KEYSTORE_RELEASE_PATH', 'GODOT_ANDROID_KEYSTORE_RELEASE_USER', 'GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD'
try {
	if ($NewKey) {
		if (Test-Path $KeyPath) { throw "There is already a key at $KeyPath. Nothing was changed." }
		Write-Host 'Choose a password: at least 16 letters and digits, no spaces or symbols.'
		Write-Host 'Save it in your password manager first. Nothing appears while you type.'
		$password = Read-KeyPassword 'Password'
		# Other characters get lost on the way through the Windows build tools.
		if ($password -cnotmatch '^[A-Za-z0-9]{16,}$') { throw 'Use at least 16 characters, only A-Z, a-z and 0-9. No key was made.' }
		if ($password -cne (Read-KeyPassword 'The same password again')) { throw 'The two passwords differ. No key was made.' }
		New-Item -ItemType Directory -Force (Split-Path $KeyPath) | Out-Null
		$env:KEY_PASS = $password
		& keytool -genkeypair -keystore $KeyPath -storetype PKCS12 -alias upload -keyalg RSA -keysize 4096 -validity 10000 -dname 'CN=Tresquina' -storepass:env KEY_PASS
		if ($LASTEXITCODE -ne 0) { throw 'Making the key failed.' }
		Write-Host "`nDone. Your upload key is $KeyPath" -ForegroundColor Green
		Write-Host 'Copy that file somewhere safe as well, such as a USB stick.'
		return
	}

	if (-not (Test-Path $KeyPath)) { throw "No key at $KeyPath. Run this once with -NewKey first." }
	$password = Read-KeyPassword 'Upload key password'
	$env:KEY_PASS = $password
	& keytool -list -keystore $KeyPath -alias upload -storepass:env KEY_PASS | Out-Null
	if ($LASTEXITCODE -ne 0) { throw 'Wrong password, or the key file is damaged. Nothing was built.' }
	$env:GODOT_ANDROID_KEYSTORE_RELEASE_PATH = $KeyPath -replace '\\', '/'
	$env:GODOT_ANDROID_KEYSTORE_RELEASE_USER = 'upload'
	$env:GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD = $password

	Write-Host 'Building. This takes a few minutes.'
	if (Test-Path $output) { Remove-Item $output }
	$options = @('--headless', '--path', $project)
	if (-not (Test-Path (Join-Path $project 'android\build'))) { $options += '--install-android-build-template' }
	$options += '--export-release', 'Google Play', $output
	$log = & $Godot @options 2>&1 | ForEach-Object { "$_".Replace($password, '<password>') }
	if (-not (Test-Path $output)) {
		$log | Select-Object -Last 60 | Write-Host
		throw 'The build failed. See the messages above.'
	}
	$check = (& jarsigner -verify $output 2>&1) -join "`n"
	if ($check -notmatch 'jar verified') { throw "The app file is not signed properly:`n$check" }
	Write-Host "`nDone. Upload this file to Google Play: $output" -ForegroundColor Green
}
finally {
	$names | ForEach-Object { Remove-Item "Env:$_" -ErrorAction SilentlyContinue }
}
