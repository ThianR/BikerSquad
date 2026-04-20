1. Arquitectura General
Se utilizará una arquitectura de Capas (Layered Architecture) para separar la lógica de infraestructura de red de la interfaz de usuario.

Capas del Sistema:
Capa de Aplicación (UI): Gestión de estados de la interfaz y visualización del enjambre.

Capa de Dominio (Business Logic): Orquestación de la lógica de "quién habla", gestión de perfiles y reglas de failover.

Capa de Servicios (Infrastructure):

Network Service: Gestión de Sockets UDP/TCP y mDNS.

Audio Service: Interfaz con el hardware, procesamiento Opus y VAD.

Security Service: Cifrado/Descifrado de paquetes.

Capa Nativa (Platform Specific): Implementación de servicios en primer plano (Android) y gestión de permisos de audio de bajo nivel.

Modelo,Atributos Principales
Member,"id (UUID), name, avatarUrl, ipAddress, isHost, stabilityScore."
AudioPacket,"senderId, sequenceNumber, timestamp, encryptedPayload."
SessionConfig,"ssid, password, encryptionKey, swarmId."

3. Estrategia de Host Migration (Failover)
Para asegurar que el enjambre no muera si el Host se desconecta, se implementará un sistema de Heartbeat:

Cada Cliente envía un paquete de "estado" al Host cada 2 segundos incluyendo su nivel de batería y calidad de señal (RSSI).

El Host mantiene una lista priorizada de "Candidatos a Host".

Si el Host deja de emitir el Heartbeat, el candidato #1 activa automáticamente su Hotspot y los demás clientes se reconectan.

4. Contratos de Comunicación (Protocolo Local)
Handshake (TCP)
Request: JOIN_SWARM { userId, profileData }

Response: ACCEPT { sessionKey, currentMembersList }

Streaming (UDP)
Payload: [Header: 16 bytes] + [Encrypted Opus Data]

5. Manejo de Errores
Packet Loss: Se ignora en UDP (la pérdida de frames de audio es preferible al retraso).

Cierre Inesperado: El servicio en segundo plano (Foreground Service) intentará reiniciar el socket automáticamente.

Conflicto de IP: Uso de asignación estática dentro del rango del Hotspot o gestión por el servicio mDNS.

6. Decisiones Técnicas Justificadas
AES-GCM sobre hardware: Se elige para no penalizar el rendimiento del procesador mientras el audio se procesa en tiempo real.

Method Channels para VAD: La detección de actividad de voz se realizará en código nativo (Kotlin/Swift) para acceder a las APIs de procesamiento de señales del sistema, que son más eficientes que procesar bytes crudos en Dart.

Foreground Service: Obligatorio en Android para evitar que el sistema operativo mate el proceso de red cuando la aplicación pierda el foco.