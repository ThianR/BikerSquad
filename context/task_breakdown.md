1. Configuración del Entorno y Estructura Base
Tarea: Configurar el proyecto Flutter y definir la estructura de carpetas modular.

Inputs: Especificaciones del stack tecnológico.

Outputs: Repositorio base con carpetas core, modules y plugins.

Criterio de Finalización: El proyecto compila en Android e iOS sin errores.

2. Módulo de Identidad Local (Data Persistence)
Tarea: Implementar el almacenamiento persistente para el perfil del usuario (Nombre, UUID, Avatar).

Inputs: Datos de entrada del usuario en la UI.

Outputs: Repositorio de datos local (Hive o Shared Preferences).

Criterio de Finalización: Al reiniciar la aplicación, los datos del perfil persisten.

3. Servicio de Seguridad (AES-256 GCM)
Tarea: Desarrollar la lógica de cifrado y descifrado de buffers de datos.

Inputs: Buffer de bytes, clave de 32 bytes e IV.

Outputs: Buffer cifrado/descifrado.

Criterio de Finalización: Prueba unitaria donde decrypt(encrypt(data)) == data.

4. Descubrimiento de Red (mDNS Service)
Tarea: Implementar el anuncio y búsqueda de servicios en la red local.

Inputs: Nombre del enjambre (Swarm ID).

Outputs: Lista de direcciones IP de dispositivos que ofrecen el servicio.

Criterio de Finalización: Dos dispositivos en la misma red se detectan mutuamente.

5. Transporte de Datos: Sockets UDP y TCP
Tarea: Crear la capa de transporte para paquetes de audio (UDP) y mensajes de control (TCP).

Inputs: Dirección IP y puerto.

Outputs: Stream de datos bidireccional.

Criterio de Finalización: Envío de una cadena de texto entre dispositivos y recepción íntegra.

6. Motor de Audio: Captura, Codec Opus y Reproducción
Tarea: Integrar la captura de micrófono, codificación a Opus y reproducción en el receptor.

Inputs: Señal de micrófono en tiempo real.

Outputs: Flujo de audio comprimido listo para transmisión.

Criterio de Finalización: El audio capturado en un dispositivo se escucha en otro con latencia mínima.

7. Procesamiento de Voz (VAD y AEC) Nativo
Tarea: Implementar la detección de actividad de voz y cancelación de eco mediante Method Channels.

Inputs: Buffer de audio crudo (PCM).

Outputs: Booleano de actividad y buffer procesado.

Criterio de Finalización: El sistema solo envía datos cuando el usuario habla.

8. Gestión de Sesión y Generación de QR
Tarea: Lógica para generar y escanear el código QR que contiene los parámetros de red y seguridad.

Inputs: SessionConfig object.

Outputs: Imagen de QR y parser de datos escaneados.

Criterio de Finalización: El cliente obtiene la IP del Host y la clave AES tras escanear el código.

9. Lógica de Heartbeat y Migración de Host
Tarea: Implementar el intercambio de paquetes de estado y la lógica de elección de nuevo Host.

Inputs: RSSI y nivel de batería de los miembros.

Outputs: Cambio de rol de un miembro de Cliente a Host.

Criterio de Finalización: Al desconectar el Host original, un Cliente asume el rol y mantiene el grupo unido.

10. Servicio en Segundo Plano (Foreground Service)
Tarea: Configurar el servicio persistente para mantener la conexión de red activa con la pantalla apagada.

Inputs: Ciclo de vida de la aplicación.

Outputs: Notificación persistente en el sistema.

Criterio de Finalización: La comunicación de voz continúa tras bloquear el dispositivo.

11. Interfaz de Usuario: Matriz de Audio y Mezcla
Tarea: Crear la pantalla principal con la lista de miembros y controles de silencio individual.

Inputs: Lista de Member actualizada.

Outputs: UI interactiva sincronizada con el estado del audio.

Criterio de Finalización: El usuario puede mutear a un compañero específico desde la interfaz.