Nombre del Proyecto: BikeSquad

Stack Tecnológico:

Framework: Flutter (Dart).

Comunicación Nativa: Method Channels (para Foreground Services y Audio Nativo).

Protocolo de Red: UDP (Transporte de Audio) y TCP (Sincronización de estado y failover).

Cifrado: AES-256 GCM.

Background: Android Foreground Services / iOS Background Audio & VoIP modes.

Decisiones Previas:

Soporte para funcionamiento en segundo plano (pantalla apagada).

Algoritmo de Host Migration basado en la estabilidad de la conexión (RSSI) y capacidad de batería.

Clave de sesión compartida vía QR.