# Собирает APK с вашим ключом и обновляет папку выпуска.
# -From <файл>: подписать готовый APK без подписи (ветка apk-unsigned), Godot не нужен.
# Первый запуск создаёт ключ, следующие используют его же.
param([string]$Version = '1.4', [string]$KeyFile = '', [string]$From = '')
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$data = Join-Path $root 'godot-editor\app\editor_data'
$java = Join-Path $data 'java-sdk-17'
if (-not $KeyFile) { $KeyFile = Join-Path $root 'keys\release.keystore' }

function Read-Secret([string]$Text) {
    $s = Read-Host $Text -AsSecureString
    (New-Object Net.NetworkCredential('', $s)).Password
}

try {
    $pass = $env:WARKEY_KEY_PASSWORD
    $new = -not (Test-Path -LiteralPath $KeyFile)
    if (-not $pass) {
        if ($new) { Write-Host 'Придумайте пароль для ключа: не короче 8 знаков, латинские буквы и цифры.' }
        while ($true) { # опечатка не прерывает работу, выход: Ctrl+C
            $pass = Read-Secret 'Пароль ключа'
            if ($pass -notmatch '^[\x21-\x7e]{8,}$') { Write-Host "Введено знаков: $($pass.Length). Нужно не меньше 8, без пробелов и русских букв. Ещё раз."; continue }
            if ($new -and $pass -cne (Read-Secret 'Повторите пароль')) { Write-Host 'Пароли не совпали. Ещё раз с начала.'; continue }
            break
        }
    }
    if ($pass -notmatch '^[\x21-\x7e]{8,}$') { throw 'Пароль должен быть не короче 8 знаков, без пробелов и русских букв' }
    $env:WARKEY_STORE = $pass
    $keytool = Join-Path $java 'bin\keytool.exe'
    $ErrorActionPreference = 'Continue'
    if ($new) {
        New-Item -ItemType Directory -Force (Split-Path $KeyFile) | Out-Null
        & $keytool -genkeypair -keystore $KeyFile -alias warkey -storepass:env WARKEY_STORE -keypass:env WARKEY_STORE -keyalg RSA -keysize 4096 -validity 10000 -dname 'CN=LMC' 2>$null
        if ($LASTEXITCODE) { throw 'Не удалось создать ключ' }
    }
    & $keytool -list -keystore $KeyFile -alias warkey -storepass:env WARKEY_STORE *> $null
    if ($LASTEXITCODE) { throw 'Неверный пароль ключа' }

    $env:JAVA_HOME = $java
    $env:GODOT_ANDROID_KEYSTORE_RELEASE_PATH = $KeyFile
    $env:GODOT_ANDROID_KEYSTORE_RELEASE_USER = 'warkey'
    $env:GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD = $pass
    $godot = (Get-ChildItem -LiteralPath (Join-Path $root 'godot-editor\app') -Filter '*console*.exe' | Select-Object -First 1).FullName
    $apk = Join-Path $root 'builds\android\Warkey.apk'
    $before = Get-Date
    $signer = Join-Path $data 'android-sdk\build-tools\36.1.0\lib\apksigner.jar'
    if ($From) {
        Write-Host 'Подписываю APK...'
        New-Item -ItemType Directory -Force (Split-Path $apk) | Out-Null
        & (Join-Path $java 'bin\java.exe') -jar $signer sign --ks $KeyFile --ks-key-alias warkey --ks-pass env:WARKEY_STORE --key-pass env:WARKEY_STORE --v4-signing-enabled false --out $apk $From
        if ($LASTEXITCODE) { throw 'Не удалось подписать APK' }
    } else {
        Write-Host 'Собираю APK, это около минуты...'
        & $godot --headless --path (Join-Path $root 'warkey') --export-release Android *> $null
    }
    $file = Get-Item -LiteralPath $apk -ErrorAction SilentlyContinue
    if (-not $file -or $file.LastWriteTime -lt $before) { throw 'Godot не собрал APK' }
    $info = & (Join-Path $java 'bin\java.exe') -jar $signer verify --print-certs $apk
    if ($LASTEXITCODE -or -not ($info -match 'CN=LMC')) { throw 'APK подписан не вашим ключом' }
    if ($From) { # копия рядом с остальными файлами выпуска
        $out = Join-Path $root "release\v$Version"
        New-Item -ItemType Directory -Force $out | Out-Null
        Copy-Item -LiteralPath $apk (Join-Path $out "Warkey-$Version-android.apk") -Force
    } else {
        & python -B (Join-Path $root 'make_release.py') $Version
        if ($LASTEXITCODE) { throw 'Не удалось собрать папку выпуска' }
    }
    Write-Host "Готово. Сохраните копию ключа и пароль в надёжном месте: $KeyFile"
    Write-Host 'Без них нельзя будет выпускать обновления. Никому не передавайте ключ.'
}
catch { Write-Host "Ошибка: $_"; exit 1 }
finally {
    $pass = $null
    foreach ($n in 'WARKEY_STORE', 'GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD', 'GODOT_ANDROID_KEYSTORE_RELEASE_USER', 'GODOT_ANDROID_KEYSTORE_RELEASE_PATH') { Remove-Item "env:$n" -ErrorAction SilentlyContinue }
}
