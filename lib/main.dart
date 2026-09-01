import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'core/models/member.dart';
import 'core/models/session_config.dart';
import 'modules/profile/profile_repository.dart';
import 'core/network/network_service.dart';
import 'package:wifi_iot/wifi_iot.dart';
import 'core/services/shared_prefs_service.dart';
import 'dart:io';
import 'package:permission_handler/permission_handler.dart';
import 'modules/session/active_swarm_screen.dart';
import 'modules/session/permission_flow_screen.dart';
import 'modules/session/network_diagnostic_screen.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'modules/session/connection_progress_widget.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterForegroundTask.initCommunicationPort();
  runApp(const SplashEntry());
}

class SplashEntry extends StatelessWidget {
  const SplashEntry({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(scaffoldBackgroundColor: const Color(0xFF121212)),
      home: const SplashScreen(),
    );
  }
}

class SplashScreen extends StatefulWidget {
  const SplashScreen({Key? key}) : super(key: key);

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  late AnimationController _fadeController;
  late Animation<double> _fadeAnim;

  @override
  void initState() {
    super.initState();
    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _fadeAnim = CurvedAnimation(parent: _fadeController, curve: Curves.easeIn);
    _fadeController.forward();
    _loadAndNavigate();
  }

  void _loadAndNavigate() async {
    ProfileRepository repo = ProfileRepository();
    Member prof = await repo.getLocalProfile();
    // Tiempo minimo para que el logo sea visible tras el spinner del sistema
    await Future.delayed(const Duration(milliseconds: 800));
    if (mounted) {
      Navigator.of(context).pushReplacement(
        PageRouteBuilder(
          transitionDuration: const Duration(milliseconds: 400),
          pageBuilder: (_, __, ___) => BikeSquadApp(profile: prof),
          transitionsBuilder: (_, anim, __, child) =>
              FadeTransition(opacity: anim, child: child),
        ),
      );
    }
  }

  @override
  void dispose() {
    _fadeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      body: Center(
        child: FadeTransition(
          opacity: _fadeAnim,
          child: Image.asset(
            'assets/icons/icon1.png',
            width: 180,
            fit: BoxFit.contain,
          ),
        ),
      ),
    );
  }
}

class BikeSquadApp extends StatelessWidget {
  final Member profile;
  BikeSquadApp({required this.profile});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'BikeSquad',
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF121212),
        colorScheme: const ColorScheme.dark(
          primary: Colors.orangeAccent,
          secondary: Colors.orange,
          surface: Color(0xFF1E1E1E),
        ),
        bottomNavigationBarTheme: const BottomNavigationBarThemeData(
          backgroundColor: Color(0xFF121212),
          selectedItemColor: Colors.orangeAccent,
          unselectedItemColor: Colors.white38,
          elevation: 0,
        ),
      ),
      home: MainNavigation(profile: profile),
    );
  }
}

class MainNavigation extends StatefulWidget {
  final Member profile;
  MainNavigation({required this.profile});

  @override
  _MainNavigationState createState() => _MainNavigationState();
}

class _MainNavigationState extends State<MainNavigation> {
  int _selectedIndex = 0;
  late Member _currentProfile;

  @override
  void initState() {
    super.initState();
    _currentProfile = widget.profile;
  }

  void _onProfileUpdate(Member updated) {
    setState(() {
      _currentProfile = updated;
    });
  }

  @override
  Widget build(BuildContext context) {
    List<Widget> _screens = [
      HomeScreen(profile: _currentProfile),
      ProfileScreen(profile: _currentProfile, onUpdate: _onProfileUpdate),
    ];

    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      body: _screens[_selectedIndex],
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: Colors.white.withOpacity(0.05))),
        ),
        child: BottomNavigationBar(
          currentIndex: _selectedIndex,
          onTap: (index) => setState(() => _selectedIndex = index),
          items: const [
            BottomNavigationBarItem(icon: Icon(Icons.group_rounded), label: 'Enjambre'),
            BottomNavigationBarItem(icon: Icon(Icons.person_rounded), label: 'Perfil'),
          ],
        ),
      ),
    );
  }
}

class HomeScreen extends StatelessWidget {
  final Member profile;
  HomeScreen({required this.profile});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 32.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: Colors.orangeAccent.withOpacity(0.2),
                    child: Text(
                      profile.name.isNotEmpty ? profile.name[0].toUpperCase() : 'B',
                      style: const TextStyle(color: Colors.orangeAccent, fontSize: 24, fontWeight: FontWeight.bold),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text("Bienvenido, piloto", style: TextStyle(color: Colors.white54, fontSize: 14)),
                      Text(profile.name, style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ],
              ),
              Expanded(
                child: Center(
                  child: Opacity(
                    opacity: 0.8,
                    child: Image.asset(
                      'assets/icons/icon2.png',
                      width: 140,
                    ),
                  ),
                ),
              ),
              _buildMenuCard(
                context,
                "Crear Enjambre",
                "Inicia un hotspot y lidera la ruta",
                Icons.wifi_tethering_rounded,
                Colors.orangeAccent,
                true,
                () => Navigator.push(context, MaterialPageRoute(builder: (c) => CreateSwarmScreen(currentProfile: profile))),
              ),
              const SizedBox(height: 16),
              _buildMenuCard(
                context,
                "Unirme a Enjambre",
                "Escanea el QR de un amigo",
                Icons.qr_code_scanner_rounded,
                Colors.white,
                false,
                () => Navigator.push(context, MaterialPageRoute(builder: (c) => ScanQRPage(currentProfile: profile))),
              ),
              const SizedBox(height: 16),
              _buildSecondaryButton(
                context,
                "Diagnosticar Red",
                Icons.network_check_rounded,
                () => Navigator.push(context, MaterialPageRoute(builder: (c) => NetworkDiagnosticScreen())),
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMenuCard(BuildContext context, String title, String subtitle, IconData icon, Color accentColor, bool isPrimary, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(24),
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: const Color(0xFF1E1E1E),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: isPrimary ? accentColor.withOpacity(0.3) : Colors.white.withOpacity(0.05)),
          boxShadow: [
            if (isPrimary)
              BoxShadow(
                color: accentColor.withOpacity(0.15),
                blurRadius: 30,
                offset: const Offset(0, 10),
              )
            else
              BoxShadow(
                color: Colors.black.withOpacity(0.5),
                blurRadius: 20,
                offset: const Offset(0, 10),
              )
          ],
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: accentColor.withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 32, color: accentColor),
            ),
            const SizedBox(width: 20),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.white)),
                  const SizedBox(height: 6),
                  Text(subtitle, style: TextStyle(color: Colors.white.withOpacity(0.6), fontSize: 14)),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: Colors.white.withOpacity(0.3)),
          ],
        ),
      ),
    );
  }

  Widget _buildSecondaryButton(BuildContext context, String title, IconData icon, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 20),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.03),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white.withOpacity(0.08)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 20, color: Colors.white54),
            const SizedBox(width: 12),
            Text(title, style: const TextStyle(color: Colors.white54, fontSize: 16, fontWeight: FontWeight.w500)),
          ],
        ),
      ),
    );
  }
}

class ScanQRPage extends StatefulWidget {
  final Member currentProfile;
  const ScanQRPage({Key? key, required this.currentProfile}) : super(key: key);

  @override
  _ScanQRPageState createState() => _ScanQRPageState();
}

class _ScanQRPageState extends State<ScanQRPage> {
  final MobileScannerController controller = MobileScannerController();
  bool _isConnecting = false;
  final ValueNotifier<ConnectionStep> _connectionStep = ValueNotifier(ConnectionStep.wifi);
  String? _connectionError;

  @override
  void dispose() {
    controller.dispose();
    _connectionStep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text("Escaneando Enjambre")),
      body: Stack(
        children: [
          if (!_isConnecting)
            MobileScanner(
              controller: controller,
              onDetect: _onDetect,
            ),
          if (!_isConnecting)
            Center(
              child: Container(
                width: 300,
                height: 300,
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.orange, width: 10),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          if (_isConnecting)
            Container(
              color: Colors.black87,
              child: ConnectionProgressWidget(
                currentStep: _connectionStep,
                errorMessage: _connectionError,
              ),
            ),
        ],
      ),
    );
  }

  void _onDetect(BarcodeCapture capture) async {
    final List<Barcode> barcodes = capture.barcodes;
    if (barcodes.isNotEmpty && barcodes.first.rawValue != null) {
      final String code = barcodes.first.rawValue!;

      controller.stop();
      
      bool granted = await Navigator.push(
        context,
        MaterialPageRoute(builder: (c) => PermissionFlowScreen(
          requiredPermissions: [Permission.camera, Permission.location, Permission.nearbyWifiDevices, Permission.microphone],
        ))
      ) ?? false;

      if (!granted) {
        controller.start();
        return;
      }

      SessionConfig config;
      try {
        config = SessionConfig.fromQrString(code);
      } catch (e) {
        if (mounted) setState(() => _connectionError = "El codigo QR no es valido para BikeSquad.");
        return;
      }

      setState(() {
        _isConnecting = true;
        _connectionError = null;
        _connectionStep.value = ConnectionStep.wifi;
      });

      // --- PASO 1: Verificar si ya estamos en la red del Hotspot ---
      bool enRedCorrecta = await _verificarConexionHotspot(config.ssid);

      if (!enRedCorrecta) {
        // Intentar conexion automatica (funciona en Android 9 y anteriores)
        await WiFiForIoTPlugin.connect(
          config.ssid,
          password: config.password,
          security: NetworkSecurity.WPA,
          joinOnce: false,
          withInternet: false,
        );
        await Future.delayed(const Duration(seconds: 3));
        enRedCorrecta = await _verificarConexionHotspot(config.ssid);
      }

      // Si sigue sin estar conectado, pedimos al usuario que lo haga manualmente
      if (!enRedCorrecta) {
        bool continuar = await _mostrarDialogoConexionManual(config.ssid) ?? false;
        if (!continuar) {
          if (mounted) setState(() { _isConnecting = false; _connectionError = null; });
          controller.start();
          return;
        }
        // Verificacion final tras confirmacion del usuario
        enRedCorrecta = await _verificarConexionHotspot(config.ssid);
        if (!enRedCorrecta) {
          if (mounted) setState(() => _connectionError = "Aun no se detecta conexion al Hotspot '${config.ssid}'.\nVerifica que tu WiFi este conectado a esa red.");
          return;
        }
      }

      // CRITICO: En Android 10+, aunque estemos conectados al Hotspot,
      // el sistema operativo sigue enrutando el trafico TCP por datos moviles (LTE).
      // Forzamos que TODO el trafico de red pase por la interfaz WiFi del Hotspot.
      try {
        await WiFiForIoTPlugin.forceWifiUsage(true);
      } catch (_) {}
      // Pequena espera para que Android complete el cambio de ruta de red
      await Future.delayed(const Duration(milliseconds: 500));

      // --- PASO 2: Descubrimiento del Host en la red local ---
      _connectionStep.value = ConnectionStep.discovery;
      final NetworkService networkService = NetworkService();
      // Propagar los puertos del QR al servicio si el host los publicó
      if (config.controlPort != null) networkService.controlPort = config.controlPort!;
      if (config.audioPort != null) networkService.audioPort = config.audioPort!;
      if (config.discoveryPort != null) networkService.discoveryPort = config.discoveryPort!;

      String? lastSocketError;
      try {
        // Si el Host nos envio sus IPs en el QR, probamos conectarnos directamente a ellas
        bool connectedDirectly = false;
        if (config.hostIp != null && config.hostIp!.isNotEmpty) {
          List<String> targetIps = config.hostIp!.split(",");
          for (String ip in targetIps) {
             try {
                await networkService.joinAsClient(
                  ip,
                  userName: widget.currentProfile.name,
                  onProgress: (step) {
                    if (!mounted) return;
                    if (step == "handshake") _connectionStep.value = ConnectionStep.handshake;
                    if (step == "done") _connectionStep.value = ConnectionStep.done;
                  }
                );
                connectedDirectly = true;
                break; // Conexión exitosa, salir del loop
             } catch (e) {
                lastSocketError = e.toString();
             }
          }
        }
        
        // Si no pudimos conectar directo (o el QR no tenía IPs), caemos en discoverAndJoin
        if (!connectedDirectly) {
           await networkService.discoverAndJoin(
             hostIps: config.hostIp,
             userName: widget.currentProfile.name,
             onProgress: (step) {
               if (!mounted) return;
               if (step == "discovery") _connectionStep.value = ConnectionStep.discovery;
               if (step == "handshake") _connectionStep.value = ConnectionStep.handshake;
               if (step == "done") _connectionStep.value = ConnectionStep.done;
             }
           );
        }
        if (mounted) {
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(builder: (context) => ActiveSwarmScreen(networkService: networkService, currentProfile: widget.currentProfile, config: config))
          );
        }
      } catch (e) {
        if (mounted) {
          setState(() {
             _connectionError = "Error: ${e.toString()}";
             if (lastSocketError != null) {
                _connectionError = "${_connectionError!}\nDetalle TCP: $lastSocketError";
             }
          });
        }
      }
    }
  }

  // Verifica si el dispositivo tiene la interfaz WiFi activa (wlan0).
  // Esto es confiable aunque Android mantenga LTE activo en paralelo.
  Future<bool> _verificarConexionHotspot(String ssidEsperado) async {
    try {
      final interfaces = await NetworkInterface.list(includeLoopback: false);
      for (var iface in interfaces) {
        // En Android, la interfaz WiFi siempre se llama "wlan0" o similar
        if (iface.name.toLowerCase().contains('wlan') || iface.name.toLowerCase().contains('wifi')) {
          for (var addr in iface.addresses) {
            if (addr.type == InternetAddressType.IPv4) {
              return true; // Interfaz WiFi activa con IP asignada
            }
          }
        }
      }
    } catch (_) {}
    return false;
  }

  Future<bool?> _mostrarDialogoConexionManual(String ssid) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        backgroundColor: Colors.grey[900],
        title: Text("Conexion Manual Requerida", style: TextStyle(color: Colors.orange)),
        content: Text(
          "No se pudo conectar automaticamente al Hotspot.\n\nPor favor, ve a los Ajustes de WiFi de tu telefono y conectate manualmente a:\n\nRed: $ssid\n\nLuego regresa aqui y presiona 'YA CONECTADO'.",
          style: TextStyle(color: Colors.white),
        ),
        actions: [
          TextButton(
            child: Text("CANCELAR", style: TextStyle(color: Colors.white54)),
            onPressed: () => Navigator.pop(c, false),
          ),
          TextButton(
            child: Text("YA CONECTADO", style: TextStyle(color: Colors.orange)),
            onPressed: () => Navigator.pop(c, true),
          ),
        ],
      ),
    );
  }

}

class CreateSwarmScreen extends StatefulWidget {
  final Member currentProfile;
  const CreateSwarmScreen({Key? key, required this.currentProfile}) : super(key: key);

  @override
  _CreateSwarmScreenState createState() => _CreateSwarmScreenState();
}

class _CreateSwarmScreenState extends State<CreateSwarmScreen> {
  SessionConfig? config;
  final NetworkService _networkService = NetworkService();

  final TextEditingController _ssidController = TextEditingController();
  final TextEditingController _passController = TextEditingController();
  final SharedPrefsService _prefs = SharedPrefsService();

  @override
  void initState() {
    super.initState();
    _loadSavedCredentials();
  }

  void _loadSavedCredentials() async {
    final creds = await _prefs.getHotspotCredentials();
    setState(() {
      _ssidController.text = creds['ssid'] ?? "BikeSquad_Hotspot";
      _passController.text = creds['pass'] ?? "secure_ride!";
    });
  }

  void _generateSwarm() async {
    bool granted = await Navigator.push(
      context,
      MaterialPageRoute(builder: (c) => PermissionFlowScreen(
        requiredPermissions: [Permission.location, Permission.nearbyWifiDevices, Permission.microphone],
      ))
    ) ?? false;

    if (!granted) return;

    bool hotspotActive = await _showHotspotDialog();
    if (!hotspotActive) return;

    await _prefs.saveHotspotCredentials(_ssidController.text, _passController.text);

    // Iniciar Servidor de BikeSquad
    await _networkService.startAsHost(userName: widget.currentProfile.name);
    
    final ports = _networkService.getActivePorts();

    // Recolectar TODAS las IPs posibles del Host para ponerlas en el QR
    // Así el cliente las prueba todas en ráfaga (TCP Ping)
    List<String> allIps = [];
    try {
      final interfaces = await NetworkInterface.list(includeLoopback: false);
      for (var iface in interfaces) {
         for (var addr in iface.addresses) {
            if (addr.type == InternetAddressType.IPv4 && !addr.isLoopback) {
               String ipStr = addr.address;
               if (ipStr.startsWith('192.') || ipStr.startsWith('10.') || ipStr.startsWith('172.')) {
                  allIps.add(ipStr);
               }
            }
         }
      }
    } catch (_) {}
    setState(() {
      config = SessionConfig(
        ssid: _ssidController.text,
        password: _passController.text,
        encryptionKey: "A" * 32,
        swarmId: "Swarm_${DateTime.now().millisecondsSinceEpoch}",
        audioPort: ports['audioPort'] ?? 44444,
        controlPort: ports['controlPort'] ?? 44445,
        discoveryPort: ports['discoveryPort'] ?? 44446,
        presencePort: ports['presencePort'] ?? 44447,
        hostIp: allIps.isNotEmpty ? allIps.join(",") : null,
      );
    });
    
    if (mounted && config != null) {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (context) => ActiveSwarmScreen(networkService: _networkService, currentProfile: widget.currentProfile, config: config!))
      );
    }
  }

  Future<bool> _showHotspotDialog() async {
    bool isChecking = false;
    String errorMsg = "";

    return await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (c) => StatefulBuilder(
        builder: (context, setModalState) {
          return AlertDialog(
            backgroundColor: Colors.grey[900],
            title: Text("Paso Importante", style: TextStyle(color: Colors.orange)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text("Por favor, baja la barra de notificaciones y enciende tu 'Hotspot' o 'Punto de Acceso' con estos datos:\n\nSSID: ${_ssidController.text}\nPassword: ${_passController.text}", style: TextStyle(color: Colors.white)),
                SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.orange.withValues(alpha: 0.1),
                    border: Border.all(color: Colors.orange.withValues(alpha: 0.5)),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.tips_and_updates, color: Colors.orange, size: 20),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          "Consejo de alcance: Configura la 'Banda' de tu Hotspot en 2.4 GHz (Ajustes de tu celular) para obtener el doble de distancia en la ruta.",
                          style: TextStyle(color: Colors.orange, fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ),
                if (isChecking) ...[
                  SizedBox(height: 16),
                  CircularProgressIndicator(color: Colors.orange),
                ],
                if (errorMsg.isNotEmpty) ...[
                  SizedBox(height: 16),
                  Text(errorMsg, style: TextStyle(color: Colors.red)),
                ]
              ],
            ),
            actions: [
              TextButton(
                child: Text("CANCELAR", style: TextStyle(color: Colors.white54)),
                onPressed: () {
                  Navigator.pop(c, false);
                },
              ),
              TextButton(
                child: Text("YA LO ACTIVÉ"),
                onPressed: isChecking ? null : () async {
                  setModalState(() {
                    isChecking = true;
                    errorMsg = "";
                  });
                  
                  bool active = await _verifyHotspotActive();
                  
                  if (active) {
                    Navigator.pop(c, true);
                  } else {
                    setModalState(() {
                      isChecking = false;
                      errorMsg = "No se detectó un Hotspot activo. Verifica que esté encendido.";
                    });
                  }
                },
              )
            ],
          );
        }
      )
    ) ?? false;
  }

  Future<bool> _verifyHotspotActive() async {
    try {
      final interfaces = await NetworkInterface.list();
      for (var interface in interfaces) {
        for (var addr in interface.addresses) {
          // Buscamos cualquier IP activa asignada al dispositivo que no sea localhost.
          // Al encender Hotspot, Android asigna una IP al dispositivo en esa red.
          if (addr.type == InternetAddressType.IPv4 && !addr.isLoopback) {
             return true;
          }
        }
      }
    } catch (_) {}
    return false;
  }

  @override
  void dispose() {
    _networkService.dispose();
    _ssidController.dispose();
    _passController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text("Crear Enjambre")),
      body: SingleChildScrollView(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.gps_fixed, size: 80, color: config != null ? Colors.green : Colors.orange),
                SizedBox(height: 24),
                Text(config == null ? "Listo para iniciar" : "Enjambre Activo", 
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                SizedBox(height: 12),
                Text(config == null 
                  ? "Ingresa los datos de tu Hotspot y actívalo manualmente."
                  : "Tus compañeros deben escanear este código:", 
                  textAlign: TextAlign.center, style: TextStyle(color: Colors.white70)),
                SizedBox(height: 24),
                if (config == null) ...[
                  TextField(
                    controller: _ssidController,
                    decoration: InputDecoration(
                      labelText: "Nombre del Hotspot (SSID)",
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      prefixIcon: Icon(Icons.wifi),
                    ),
                  ),
                  SizedBox(height: 16),
                  TextField(
                    controller: _passController,
                    decoration: InputDecoration(
                      labelText: "Contraseña del Hotspot",
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      prefixIcon: Icon(Icons.lock),
                    ),
                  ),
                ],
                SizedBox(height: 32),
                if (config != null) ...[
                  QrImageView(
                    data: config!.toQrString(),
                    version: QrVersions.auto,
                    size: 200.0,
                    eyeStyle: const QrEyeStyle(
                      eyeShape: QrEyeShape.square,
                      color: Colors.white,
                    ),
                    dataModuleStyle: const QrDataModuleStyle(
                      dataModuleShape: QrDataModuleShape.square,
                      color: Colors.white,
                    ),
                    backgroundColor: Colors.black45,
                    padding: EdgeInsets.all(12),
                  ),
                  SizedBox(height: 24),
                  Divider(color: Colors.white24),
                  Text("Escanea para unirte al Enjambre Activo", style: TextStyle(color: Colors.orange)),
                ],
                SizedBox(height: 32),
                if (config == null)
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.orange,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      padding: EdgeInsets.symmetric(horizontal: 40, vertical: 20),
                    ),
                    onPressed: _generateSwarm,
                    child: Text("GENERAR CÓDIGO QR"),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ProfileScreen extends StatefulWidget {
  final Member profile;
  final Function(Member) onUpdate;
  ProfileScreen({required this.profile, required this.onUpdate});

  @override
  _ProfileScreenState createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late TextEditingController _nameController;
  final ProfileRepository _repo = ProfileRepository();

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.profile.name);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text("Mi Perfil"), elevation: 0),
      body: Padding(
        padding: const EdgeInsets.all(32.0),
        child: Column(
          children: [
            CircleAvatar(radius: 60, backgroundColor: Colors.orange, child: Icon(Icons.directions_bike, size: 60, color: Colors.white)),
            SizedBox(height: 40),
            TextField(
              controller: _nameController,
              decoration: InputDecoration(
                labelText: "Nombre del Piloto",
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                filled: true,
                fillColor: Colors.white10,
              ),
            ),
            SizedBox(height: 40),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.orange,
                  foregroundColor: Colors.white,
                  elevation: 4,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  padding: EdgeInsets.symmetric(vertical: 20),
                ),
                onPressed: () async {
                  await _repo.saveProfile(_nameController.text, "");
                  Member updated = Member(id: widget.profile.id, name: _nameController.text);
                  widget.onUpdate(updated);
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Perfil guardado con éxito")));
                },
                child: Text("GUARDAR DATOS"),
              ),
            )
          ],
        ),
      ),
    );
  }
}
