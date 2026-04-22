import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:network_info_plus/network_info_plus.dart';
import 'core/models/member.dart';
import 'core/models/session_config.dart';
import 'modules/profile/profile_repository.dart';
import 'core/network/network_service.dart';
import 'package:wifi_iot/wifi_iot.dart';
import 'core/services/shared_prefs_service.dart';
import 'package:permission_handler/permission_handler.dart';
import 'modules/session/active_swarm_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  ProfileRepository repo = ProfileRepository();
  Member prof = await repo.getLocalProfile();
  runApp(BikeSquadApp(profile: prof));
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
        colorScheme: ColorScheme.fromSwatch(
          primarySwatch: Colors.orange,
          brightness: Brightness.dark,
        ).copyWith(secondary: Colors.orangeAccent),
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
      body: _screens[_selectedIndex],
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _selectedIndex,
        onTap: (index) => setState(() => _selectedIndex = index),
        items: [
          BottomNavigationBarItem(icon: Icon(Icons.group), label: 'Enjambre'),
          BottomNavigationBarItem(icon: Icon(Icons.person), label: 'Perfil'),
        ],
      ),
    );
  }
}

class HomeScreen extends StatelessWidget {
  final Member profile;
  HomeScreen({required this.profile});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text("BikeSquad", style: TextStyle(fontSize: 40, fontWeight: FontWeight.bold, color: Colors.orange)),
          SizedBox(height: 8),
          Text("Piloto: ${profile.name}", style: TextStyle(color: Colors.white70)),
          SizedBox(height: 60),
          _buildMenuButton(
            context,
            "Crear Enjambre",
            "Inicia un hotspot y genera un QR",
            Icons.wifi_tethering,
            () => Navigator.push(context, MaterialPageRoute(builder: (c) => CreateSwarmScreen(currentProfile: profile))),
          ),
          SizedBox(height: 24),
          _buildMenuButton(
            context,
            "Unirme a Enjambre",
            "Escanea el código QR de un amigo",
            Icons.camera_alt,
            () => Navigator.push(context, MaterialPageRoute(builder: (c) => ScanQRPage(currentProfile: profile))),
          ),
        ],
      ),
    );
  }

  Widget _buildMenuButton(BuildContext context, String title, String subtitle, IconData icon, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: EdgeInsets.all(24),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [Colors.white12, Colors.transparent]),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white10),
        ),
        child: Row(
          children: [
            Icon(icon, size: 44, color: Colors.orange),
            SizedBox(width: 24),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                  SizedBox(height: 4),
                  Text(subtitle, style: TextStyle(color: Colors.white54, fontSize: 13)),
                ],
              ),
            ),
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text("Escaneando Enjambre")),
      body: Stack(
        children: [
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
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(color: Colors.orange),
                    SizedBox(height: 24),
                    Text("Estableciendo conexión...", style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                    SizedBox(height: 8),
                    Text("Buscando enjambre en la red", style: TextStyle(color: Colors.white70)),
                  ],
                ),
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

      // Solicitar permisos críticos para Android 13+
      Map<Permission, PermissionStatus> statuses = await [
        Permission.camera,
        Permission.location,
        Permission.nearbyWifiDevices,
      ].request();

      if (statuses[Permission.camera]!.isGranted && 
          statuses[Permission.location]!.isGranted && 
          statuses[Permission.nearbyWifiDevices]!.isGranted) {
        setState(() => _isConnecting = true);
        controller.stop();
        final NetworkService _networkService = NetworkService();
        try {
          SessionConfig config = SessionConfig.fromQrString(code);
          String ssid = config.ssid;
          String pass = config.password;

          if (statuses[Permission.location]!.isGranted &&
              statuses[Permission.nearbyWifiDevices]!.isGranted) {
            
            // No forzar abrir ajustes. Solo preparar el WiFi si el SO lo permite en background.
            await WiFiForIoTPlugin.setEnabled(true);
            await Future.delayed(const Duration(milliseconds: 500));

            // Comprobar si YA estamos conectados al Hotspot manualmente por el usuario.
            String? currentSSID = await WiFiForIoTPlugin.getSSID();
            currentSSID = currentSSID?.replaceAll('"', ''); // Android sometimes adds quotes

            bool connected = (currentSSID == ssid);

            // Si no estamos conectados, intentar forzar la conexion (falla en algunos Android 14+).
            if (!connected) {
              connected = await WiFiForIoTPlugin.connect(
                ssid,
                password: pass,
                security: NetworkSecurity.WPA,
                joinOnce: false,
                withInternet: false,
              );
            }

            if (connected) {
              await Future.delayed(const Duration(seconds: 2));
            } else {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Intentando acceso de rescate a la red...")));
            }

            // [EXTREMADAMENTE CRÍTICO] Forzar que Android use el Wi-Fi para Sockets incluso si no hay internet!
            // Si no se hace, Android rutea todo el UDP/TCP a Datos Móviles y nunca se encontrarán.
            await WiFiForIoTPlugin.forceWifiUsage(true);

            // Pase lo que pase, intentamos descubrir al Host. Si conecto (o ya lo estaba), esto funcionará.
            try {
               await _networkService.discoverAndJoin();
               Navigator.pushReplacement(
                 context,
                 MaterialPageRoute(builder: (context) => ActiveSwarmScreen(networkService: _networkService, currentProfile: widget.currentProfile, config: config))
               );
            } catch (e) {
               if (mounted) {
                 setState(() => _isConnecting = false);
                 await WiFiForIoTPlugin.forceWifiUsage(false); // Limpiar flag
                 _showError("No se detectó el enjambre en la red.");
                 controller.start();
               }
            }
          }
        } catch (e) {
          if (mounted) {
            setState(() => _isConnecting = false);
            await WiFiForIoTPlugin.forceWifiUsage(false);
            _showError("Error al procesar QR: $e");
            controller.start();
          }
        }
      } else {
        _showError("Se necesitan permisos de Cámara, Ubicación y Dispositivos Cercanos.");
      }
    }
  }

  void _showError(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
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
    // 1. Pedir permisos
    Map<Permission, PermissionStatus> statuses = await [
      Permission.location,
    ].request();

    if (statuses[Permission.location]!.isGranted) {
      // 2. Notificar al usuario sobre el Hotspot manual
      _showHotspotDialog();

      // 2. Guardar para la próxima vez
      await _prefs.saveHotspotCredentials(_ssidController.text, _passController.text);

      setState(() {
        config = SessionConfig(
          ssid: _ssidController.text,
          password: _passController.text,
          encryptionKey: "A" * 32,
          swarmId: "Swarm_${DateTime.now().millisecondsSinceEpoch}",
        );
      });

      // 3. Iniciar Servidor de BikeSquad
      await _networkService.startAsHost();
      
      // Pasar a ActiveSwarmScreen, que tomara control de _networkService y sus recursos.
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (context) => ActiveSwarmScreen(networkService: _networkService, currentProfile: widget.currentProfile, config: config!))
      );
    }
  }

  void _showHotspotDialog() {
    showDialog(
      context: context,
      builder: (c) => AlertDialog(
        title: Text("Paso Importante"),
        content: Text("Por favor, asegúrate de activar tu 'Hotspot' o 'Punto de Acceso' manualmente con estos datos:\n\nSSID: ${_ssidController.text}\nPassword: ${_passController.text}"),
        actions: [
          TextButton(
            child: Text("ABRIR AJUSTES"),
            onPressed: () {
              // Intent directo a la configuración de Hotspot en la mayoría de Android
              WiFiForIoTPlugin.setEnabled(true); 
              Navigator.pop(c);
            },
          ),
          TextButton(
            child: Text("YA LO ACTIVÉ"),
            onPressed: () => Navigator.pop(c),
          )
        ],
      )
    );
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
                    foregroundColor: Colors.white,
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
