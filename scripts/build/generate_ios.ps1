# Script para preparar la compilación de iOS
# NOTA: La compilación de iOS requiere macOS y Xcode instalado.

Write-Host "--- Preparando Proyecto iOS para BikeSquad ---" -ForegroundColor Cyan

# Limpiar compilaciones anteriores
flutter clean

# Obtener dependencias
flutter pub get

# Preparar los archivos de iOS
Write-Host "Generando archivos de iOS..."
flutter build ios --no-codesign

if ($LASTEXITCODE -eq 0) {
    Write-Host "`n[INFO] Archivos de iOS listos. Ahora abre 'ios/Runner.xcworkspace' en Xcode (solo en macOS) para firmar y desplegar." -ForegroundColor Yellow
} else {
    Write-Host "`n[ERROR] Falló la preparación de iOS. Asegúrate de estar en macOS o tener las herramientas de Flutter configuradas." -ForegroundColor Red
}
