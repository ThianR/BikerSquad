Objetivo
Asegurar que el sistema completo sea robusto, seguro y eficiente en condiciones reales de uso al aire libre.

1. Tests Unitarios y de Integracion
Criptografia: Pruebas de colision de IV y validacion de integridad de paquetes GCM.

Red: Simulacion de perdida de paquetes (Packet Loss) para evaluar la resiliencia del codec Opus.

Sincronizacion: Validacion del offset de tiempo entre dispositivos para reproduccion multimedia.

2. Validaciones de Datos
Handshake: Verificacion de que solo dispositivos con la clave AES correcta puedan unirse al flujo de datos.

Perfiles: Limpieza de caracteres especiales y validacion de tamaño de imagenes de avatar para no saturar el ancho de banda.

3. Casos Borde (Edge Cases)
Abandono Repentino del Host: Validacion de que el enjambre no entre en un estado de "split-brain" (multiples hosts).

Interferencia de Wi-Fi: Comportamiento del sistema cuando el RSSI baja de -80 dBm.

Llamadas Entrantes: Gestion del foco de audio cuando el sistema operativo recibe una llamada telefonica.

Cambio de Red: Comportamiento si el usuario activa accidentalmente sus datos moviles o se conecta a otra red Wi-Fi.

4. Pruebas de Carga
Conexion Maxima: Validacion de la estabilidad de la red con 10 dispositivos transmitiendo voz y musica simultaneamente.