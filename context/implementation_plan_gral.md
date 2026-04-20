Objetivo
Desarrollar el sistema de forma iterativa, garantizando que cada tarea entregue un componente funcional, probado y alineado con la arquitectura de capas definida.

Estructura por Tarea (Tareas 3 a 11)
Para cada una de las siguientes tareas, se seguirá este formato de salida:

Explicacion: Descripcion del componente y su responsabilidad.

Codigo: Implementacion en Dart/Flutter o codigo nativo (Kotlin/Swift).

Test Asociado: Pruebas unitarias o de integracion para validar la logica.

Validacion de Consistencia: Verificacion de que la implementacion respeta el technical_design.md.

Tarea 3: Servicio de Seguridad (AES-256 GCM)
Implementacion: Creacion de la clase SecurityProvider utilizando la libreria cryptography.

Validacion: Asegurar el uso de hardware acceleration para el cifrado de paquetes UDP.

Tarea 4: Descubrimiento de Red (mDNS Service)
Implementacion: Configuracion de multicast_dns para anunciar el servicio _bikesquad._udp.

Validacion: Verificacion de resolucion de nombres en red local sin servidor DNS.

Tarea 5: Transporte de Datos (Sockets UDP/TCP)
Implementacion: Creacion de RawDatagramSocket para audio y ServerSocket para control.

Validacion: Gestion de buffers para evitar saturacion de memoria.

Tarea 6: Motor de Audio (Captura, Codec Opus y Reproduccion)
Implementacion: Integracion de flutter_opus y manejo de streams de audio PCM.

Validacion: Medicion de latencia de extremo a extremo (objetivo < 100ms).

Tarea 7: Procesamiento de Voz (VAD y AEC) Nativo
Implementacion: Method Channels para conectar con Visualizer en Android y AVAudioEngine en iOS.

Validacion: Reduccion de transmision de datos en periodos de silencio.

Tarea 8: Gestion de Sesion y Generacion de QR
Implementacion: Uso de qr_flutter y mobile_scanner.

Validacion: Parser de configuracion de sesion seguro.

Tarea 9: Logica de Heartbeat y Migracion de Host
Implementacion: Maquina de estados para detectar caida del Host y negociar nuevo lider.

Validacion: Persistencia del grupo tras la salida forzada del Host original.

Tarea 10: Servicio en Segundo Plano (Foreground Service)
Implementacion: flutter_foreground_task para mantener la ejecucion de red.

Validacion: Continuidad del flujo de audio con la aplicacion minimizada.

Tarea 11: Interfaz de Usuario (Matriz de Audio y Mezcla)
Implementacion: UI responsiva con CustomPainter para visualizar actividad de voz.

Validacion: Control de volumen individual y estados de silencio.