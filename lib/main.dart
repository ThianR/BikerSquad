import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:qr_code_scanner/qr_code_scanner.dart';
import 'core/models/member.dart';
import 'core/models/session_config.dart';
import 'modules/profile/profile_repository.dart';
import 'core/network/network_service.dart';
import 'core/audio/audio_engine.dart';
import 'core/security/security_provider.dart';
import 'package:wifi_iot/wifi_iot.dart';
import 'package:permission_handler/permission_handler.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  ProfileRepository repo = ProfileRepository();
  Member prof = await repo.getLocalProfile();
  runApp(BikeSquadApp(profile: prof));
}

class BikeSquadApp extends StatelessWidget {
  final Member profile;
  BikeSquadApp({this.profile});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'BikeSquad',
      theme: ThemeData(
        brightness: Brightness.dark,
        primarySwatch: Colors.orange,
        scaffoldBackgroundColor: Color(0xFF121212),
        accentColor: Colors.orangeAccent,
      ),
      home: MainNavigation(profile: profile),
    );
  }
}

class MainNavigation extends StatefulWidget {
  final Member profile;
  MainNavigation({this.profile});

  @override
  _MainNavigationState createState() => _MainNavigationState();
}

class _MainNavigationState extends State<MainNavigation> {
  int _selectedIndex = 0;
  Member _currentProfile;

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
          BottomNavigationBarItem(icon: Icon(Icons.group), title: Text('Enjambre')),
          BottomNavigationBarItem(icon: Icon(Icons.person), title: Text('Perfil')),
        ],
      ),
    );
  }
}

class HomeScreen extends StatelessWidget {
  final Member profile;
  HomeScreen({this.profile});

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
            () => Navigator.push(context, MaterialPageRoute(builder: (c) => CreateSwarmScreen())),
          ),
          SizedBox(height: 24),
          _buildMenuButton(
            context,
            "Unirme a Enjambre",
            "Escanea el código QR de un amigo",
            Icons.camera_alt,
            () => Navigator.push(context, MaterialPageRoute(builder: (c) => ScanQRPage())),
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
  @override
  _ScanQRPageState createState() => _ScanQRPageState();
}

class _ScanQRPageState extends State<ScanQRPage> {
  final GlobalKey qrKey = GlobalKey(debugLabel: 'QR');
  QRViewController controller;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text("Escaneando Enjambre")),
      body: QRView(
        key: qrKey,
        onQRViewCreated: _onQRViewCreated,
        overlay: QrScannerOverlayShape(
          borderColor: Colors.orange,
          borderRadius: 10,
          borderLength: 30,
          borderWidth: 10,
          cutOutSize: 300,
        ),
      ),
    );
  }

  void _onQRViewCreated(QRViewController controller) {
    this.controller = controller;
    final NetworkService _networkService = NetworkService();

    controller.scannedDataStream.listen((scanData) async {
      if (scanData != null && scanData.code != null) {
        controller.pauseCamera();
        try {
          SessionConfig config = SessionConfig.fromQrString(scanData.code);
          
          // 1. Solicitar permisos de ubicación para conectar al Wi-Fi
          if (await Permission.location.request().isGranted) {
            // 2. Intentar conectarse al Wi-Fi del Host
            bool connected = await WiFiForIoTPlugin.connect(
              config.ssid,
              password: config.password,
              security: NetworkSecurity.WPA,
            );

            if (connected) {
              // esperar un momento a que se asigne IP
              await Future.delayed(Duration(seconds: 3));
              
              // 3. En Android Hotspot, la IP del Host suele ser 192.168.43.1
              // Intentaremos conectarnos a esa por defecto.
              String hostIp = "192.168.43.1";
              
              // 4. Unirse como cliente de BikeSquad
              await _networkService.joinAsClient(hostIp);
              
              Navigator.pop(context, true); // Retornar éxito
            } else {
              _showError("No se pudo conectar al Wi-Fi del Enjambre");
              controller.resumeCamera();
            }
          }
        } catch (e) {
          _showError("Error al procesar QR: $e");
          controller.resumeCamera();
        }
      }
    });
  }

  void _showError(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  void dispose() {
    controller?.dispose();
    super.dispose();
  }
}

class CreateSwarmScreen extends StatefulWidget {
  @override
  _CreateSwarmScreenState createState() => _CreateSwarmScreenState();
}

class _CreateSwarmScreenState extends State<CreateSwarmScreen> {
  SessionConfig config;
  final NetworkService _networkService = NetworkService();
  List<String> _connectedDevices = [];

  void _generateSwarm() async {
    // 1. Pedir permisos
    Map<Permission, PermissionStatus> statuses = await [
      Permission.location,
    ].request();

    if (statuses[Permission.location].isGranted) {
      // 2. Notificar al usuario sobre el Hotspot manual
      _showHotspotDialog();

      setState(() {
        config = SessionConfig(
          ssid: "BikeSquad_Hotspot",
          password: "secure_ride!",
          encryptionKey: "A" * 32,
          swarmId: "Swarm_${DateTime.now().millisecondsSinceEpoch}",
        );
      });

      // 3. Iniciar Servidor de BikeSquad
      await _networkService.startAsHost();
      
      // 4. Escuchar conexiones entrantes
      _networkService.controlStream.listen((msg) {
        if (msg.contains("HOST_RECV: JOIN_SWARM")) {
          setState(() {
            _connectedDevices.add("Dispositivo Detectado (${DateTime.now().hour}:${DateTime.now().minute})");
          });
        }
      });
    }
  }

  void _showHotspotDialog() {
    showDialog(
      context: context,
      builder: (c) => AlertDialog(
        title: Text("Paso Importante"),
        content: Text("Por favor, asegúrate de activar tu 'Hotspot' o 'Punto de Acceso' manualmente en los ajustes de tu teléfono con el SSID 'BikeSquad_Hotspot'."),
        actions: [
          FlatButton(
            child: Text("ABRIR AJUSTES"),
            onPressed: () {
              WiFiForIoTPlugin.setEnabled(true); // Intento de habilitar wifi si estuviera apagado
              // Nota: No hay API directa estable para abrir Hotspot settings en todos los Android, 
              // el usuario debe hacerlo.
              Navigator.pop(c);
            },
          ),
          FlatButton(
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
                  ? "Activa tu Hotspot para que tus compañeros se conecten a tu red local."
                  : "Tus compañeros deben escanear este código:", 
                  textAlign: TextAlign.center, style: TextStyle(color: Colors.white70)),
                SizedBox(height: 32),
                if (config != null) ...[
                  QrImage(
                    data: config.toQrString(),
                    version: QrVersions.auto,
                    size: 200.0,
                    foregroundColor: Colors.white,
                    backgroundColor: Colors.black45,
                    padding: EdgeInsets.all(12),
                  ),
                  SizedBox(height: 24),
                  Divider(color: Colors.white24),
                  Text("Dispositivos en la red:", style: TextStyle(color: Colors.orange)),
                  if (_connectedDevices.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Text("Esperando compañeros...", style: TextStyle(fontStyle: FontStyle.italic, color: Colors.white38)),
                    ),
                  ..._connectedDevices.map((d) => ListTile(
                    leading: Icon(Icons.check_circle, color: Colors.green),
                    title: Text(d),
                  )).toList(),
                ],
                SizedBox(height: 32),
                if (config == null)
                  RaisedButton(
                    color: Colors.orange,
                    onPressed: _generateSwarm,
                    child: Text("GENERAR CÓDIGO QR"),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: EdgeInsets.symmetric(horizontal: 40, vertical: 20),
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
  ProfileScreen({this.profile, this.onUpdate});

  @override
  _ProfileScreenState createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  TextEditingController _nameController;
  ProfileRepository _repo = ProfileRepository();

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
              child: RaisedButton(
                color: Colors.orange,
                elevation: 4,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                onPressed: () async {
                  await _repo.saveProfile(_nameController.text, "");
                  Member updated = Member(id: widget.profile.id, name: _nameController.text);
                  widget.onUpdate(updated);
                  Scaffold.of(context).showSnackBar(SnackBar(content: Text("Perfil guardado con éxito")));
                },
                child: Text("GUARDAR DATOS"),
                padding: EdgeInsets.symmetric(vertical: 20),
              ),
            )
          ],
        ),
      ),
    );
  }
}
