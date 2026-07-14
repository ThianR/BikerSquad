# BikerSquad 🚴‍♂️📶🔊

BikerSquad nacio por una de mis pasiones el cual es el motociclismo, en mi grupo de amigos cada uno tenia su propio intercom lo cual dificltaba la conexion entre los pilotos y pasajero en los viajes que haciamos y con esta aplicacion busque resolver el problema, es una aplicación móvil desarrollada en Flutter diseñada para actuar como un intercomunicador de voz (Walkie-Talkie) tipo P2P (Peer-to-Peer) en red local para grupos de motociclistas/ciclistas. Permite la comunicación por voz en tiempo real y sin necesidad de conexión a Internet ni cobertura móvil, lo cual es ideal para rutas de montaña, senderos boscosos o carreteras remotas.

---

## 🚀 Características Principales

- **Comunicación Offline P2P**: Conexión de voz directa entre dispositivos usando tecnología Wi-Fi local, sin depender de servidores centralizados ni de acceso a Internet.
- **Emparejamiento Rápido mediante QR**: El creador del enjambre genera un punto de acceso (Hotspot) y un código QR auto-configurable. Los demás miembros se unen instantáneamente escaneando el código QR con su cámara.
- **Procesamiento de Audio Avanzado (Nativo)**:
  - **Compresión Opus**: Optimiza el ancho de banda del canal Wi-Fi transmitiendo audio comprimido de alta calidad.
  - **Detección de Actividad de Voz (VAD)**: Transmite audio únicamente cuando detecta que el piloto habla, ahorrando batería y descongestionando la red.
  - **Cancelación Acústica de Eco (AEC)**: Elimina el retorno de audio en altavoces y manos libres.
- **Seguridad y Privacidad**: Cifrado simétrico AES-256 de extremo a extremo en los paquetes de voz transmitidos.
- **Descubrimiento y Presencia Dinámica (P2P)**:
  - Sistema de presencia mediante Heartbeats UDP que registra automáticamente el estado de conexión de cada miembro.
  - Descubrimiento de hosts híbrido (UDP Broadcast junto a un sistema agresivo de Pings TCP directos a Gateways habituales de Hotspots) para garantizar la compatibilidad con sistemas restrictivos como Android 14+.
- **Control Fino de Audio**: Posibilidad de silenciar (Mute) o dejar de escuchar (Deafen) a miembros de forma individual o general desde la interfaz de sesión.
- **Resiliencia ante Caídas (Migración de Host)**: Lógica interna para la migración del liderazgo del enjambre si el host se desconecta.

---

## 📂 Arquitectura del Proyecto

El código fuente sigue una estructura limpia y modularizada en Flutter:

```text
lib/
├── core/                         # Capas transversales y lógica central
│   ├── audio/                    # Motor de audio nativo (MethodChannels/Opus/VAD/AEC)
│   │   └── audio_engine.dart
│   ├── models/                   # Modelos de datos del dominio
│   │   ├── member.dart           # Representación de un piloto
│   │   ├── peer.dart             # Información de red y preferencias de un par
│   │   └── session_config.dart   # Configuración de sesión empaquetada en el QR
│   ├── network/                  # Sockets UDP, TCP, Heartbeats y Descubrimiento
│   │   ├── mdns_service.dart
│   │   └── network_service.dart
│   ├── security/                 # Cifrado AES-256 para paquetes de audio
│   │   └── security_provider.dart
│   └── services/                 # Servicios generales del sistema
│       └── shared_prefs_service.dart
├── modules/                      # Módulos de pantallas e interfaz de usuario
│   ├── home/                     # Módulo vacío (preparado para expansiones)
│   ├── profile/                  # Configuración y guardado del piloto local
│   │   └── profile_repository.dart
│   └── session/                  # Gestión de enjambre y panel de control activo
│       ├── active_swarm_screen.dart
│       └── swarm_manager.dart
└── main.dart                     # Punto de entrada de la aplicación y navegación
```

---

## 🛠️ Requisitos Previos y Configuración

### Requisitos del Sistema

- **Flutter SDK**: `>= 3.0.0 < 4.0.0`
- **Dart SDK**: compatible con la versión de Flutter.
- Dispositivo físico Android o iOS (se requiere hardware Wi-Fi, Cámara y Micrófono reales para probar las sesiones P2P).

### Permisos Requeridos (Android)

La aplicación solicita dinámicamente los siguientes permisos en tiempo de ejecución:

1. **Cámara (`Permission.camera`)**: Para escanear el código QR de un enjambre existente.
2. **Ubicación (`Permission.location`)**: Necesario en Android para escanear y conectarse a redes Wi-Fi locales.
3. **Dispositivos Cercanos (`Permission.nearbyWifiDevices`)**: Requerido en Android 13+ para la manipulación y obtención de estado de dispositivos Wi-Fi locales sin requerir permisos de ubicación estrictos.

---

## 📦 Dependencias Clave

El archivo [pubspec.yaml](file:///d:/Personales/SISTEMAS/BikeSquad/pubspec.yaml) utiliza las siguientes librerías de la comunidad:

- `shared_preferences`: Persistencia local de credenciales del Hotspot y datos del piloto.
- `uuid`: Generación de identificadores de sesión y usuarios únicos globales.
- `encrypt`: Implementación de cifrado AES-256 sobre los bytes de audio Opus.
- `qr_flutter`: Renderizado del código QR con los metadatos del enjambre.
- `wifi_iot`: Conexión directa a redes Wi-Fi del Hotspot de forma programática.
- `network_info_plus`: Obtención de información de la subred local (IP, Gateway, SSID).
- `permission_handler`: Gestión unificada de permisos en Android e iOS.
- `mobile_scanner`: Escaneo rápido de códigos QR a través del visor de cámara nativo.

---

## 🚲 Modo de Uso

### 1. Configuración de Perfil

Al iniciar la aplicación por primera vez en la pestaña **Perfil**, puedes establecer el nombre con el que te verán los demás pilotos del enjambre. Estos datos se almacenan en las preferencias locales del teléfono.

### 2. Crear Enjambre (Host / Lider de Ruta)

1. Ve a la pantalla principal y selecciona **Crear Enjambre**.
2. Ingresa el **Nombre del Hotspot (SSID)** y la **Contraseña** del punto de acceso Wi-Fi que vas a compartir.
3. Presiona **Generar Código QR**.
4. La aplicación iniciará el servidor TCP/UDP local. Se te pedirá activar manualmente el "Hotspot" o "Anclaje de red" en los ajustes del teléfono con las credenciales indicadas.
5. Una vez activado, tus compañeros podrán escanear el QR mostrado en tu pantalla para unirse.

### 3. Unirse a un Enjambre (Cliente / Acompañante)

1. En la pantalla principal, selecciona **Unirme a Enjambre**.
2. Otorga los permisos solicitados si es la primera vez.
3. Escanea el código QR de la pantalla del Host.
4. La aplicación configurará el adaptador Wi-Fi de tu móvil para conectarse automáticamente a la red Wi-Fi del creador y buscará al Host en los puertos indicados.
5. Al detectar al Host, te conectarás a la sesión de voz.

### 4. Sesión de Voz Activa

- **Silenciar micrófono (Mute)**: Icono de micrófono en la parte superior. Al activarlo, no se enviarán paquetes de voz a los demás pilotos.
- **Desactivar audio entrante (Deafen)**: Icono de auriculares. Al activarlo, ignorarás los audios de la red local.
- **Configuración individual por Piloto**: Puedes tocar cualquier miembro del listado para abrir un menú inferior que permite silenciarlo a él específicamente o evitar que tu voz le llegue de manera directa (Unicast selectivo).

---

## 🔒 Seguridad

Los datos de voz capturados por el micrófono son procesados y comprimidos usando el códec **Opus** a nivel nativo. Los bytes resultantes son cifrados con **AES-256** mediante una clave compartida generada dinámicamente en el enjambre y distribuida de forma segura a través del código QR (`SessionConfig.encryptionKey`). Esto previene que dispositivos externos que escuchen la red local UDP puedan interceptar la conversación.
