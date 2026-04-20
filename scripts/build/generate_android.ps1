# Script para generar el APK de BikeSquad para dispositivos Android
Write-Host "--- Generando APK de BikeSquad ---" -ForegroundColor Cyan

# Limpiar compilaciones anteriores
flutter clean

# Obtener dependencias
flutter pub get

# Generar el APK (Release mode)
Write-Host "Compilando APK (esto puede tardar unos minutos)..."
flutter build apk --release --split-per-abi

if ($LASTEXITCODE -eq 0) {
    Write-Host "`n[EXITO] APK generado correctamente en: build\app\outputs\flutter-apk\" -ForegroundColor Green
} else {
    Write-Host "`n[ERROR] Falló la compilación del APK." -ForegroundColor Red
}
