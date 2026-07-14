import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

class PermissionFlowScreen extends StatefulWidget {
  final List<Permission> requiredPermissions;
  final String title;

  const PermissionFlowScreen({
    Key? key, 
    required this.requiredPermissions,
    this.title = "Permisos Requeridos",
  }) : super(key: key);

  @override
  _PermissionFlowScreenState createState() => _PermissionFlowScreenState();
}

class _PermissionFlowScreenState extends State<PermissionFlowScreen> {
  String _getPermissionName(Permission p) {
    if (p == Permission.camera) return "Cámara";
    if (p == Permission.location) return "Ubicación";
    if (p == Permission.nearbyWifiDevices) return "Dispositivos Cercanos";
    if (p == Permission.microphone) return "Micrófono";
    return p.toString().split('.').last;
  }

  String _getPermissionDescription(Permission p) {
    if (p == Permission.camera) return "Necesaria para escanear el código QR del enjambre.";
    if (p == Permission.location) return "Obligatoria en Android para conectarse al Hotspot WiFi y descubrir dispositivos.";
    if (p == Permission.nearbyWifiDevices) return "Requerida por Android 13+ para buscar la red local del enjambre.";
    if (p == Permission.microphone) return "Requerida para capturar tu voz y transmitirla al equipo.";
    return "Requerido para el funcionamiento del sistema.";
  }

  IconData _getPermissionIcon(Permission p) {
    if (p == Permission.camera) return Icons.camera_alt;
    if (p == Permission.location) return Icons.location_on;
    if (p == Permission.nearbyWifiDevices) return Icons.wifi_tethering;
    if (p == Permission.microphone) return Icons.mic;
    return Icons.security;
  }

  void _requestPermissions() async {
    Map<Permission, PermissionStatus> statuses = await widget.requiredPermissions.request();
    
    bool allGranted = true;
    bool permanentlyDenied = false;

    for (var p in widget.requiredPermissions) {
      if (!statuses[p]!.isGranted) {
        allGranted = false;
      }
      if (statuses[p]!.isPermanentlyDenied) {
        permanentlyDenied = true;
      }
    }

    if (allGranted) {
      Navigator.pop(context, true);
    } else if (permanentlyDenied) {
      _showSettingsDialog();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Debes conceder todos los permisos para continuar.")),
      );
    }
  }

  void _showSettingsDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        title: Text("Permisos Denegados Permanentemente"),
        content: Text("BikeSquad no puede funcionar sin estos permisos. Por favor, abre los ajustes de la aplicación, ve a 'Permisos' y habilítalos manualmente."),
        actions: [
          TextButton(
            child: Text("CANCELAR"),
            onPressed: () {
              Navigator.pop(c); // Cierra diálogo
              Navigator.pop(context, false); // Vuelve a pantalla anterior
            },
          ),
          TextButton(
            child: Text("IR A AJUSTES"),
            onPressed: () async {
              Navigator.pop(c);
              await openAppSettings();
              // No cerramos la pantalla para que el usuario pueda volver a intentar.
            },
          )
        ],
      )
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text("Antes de continuar...", style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: Colors.orange)),
            SizedBox(height: 16),
            Text("BikeSquad funciona conectando teléfonos de manera directa sin usar internet. Para lograrlo de forma segura, necesitamos que autorices los siguientes accesos:", style: TextStyle(color: Colors.white70, fontSize: 16)),
            SizedBox(height: 32),
            Expanded(
              child: ListView.builder(
                itemCount: widget.requiredPermissions.length,
                itemBuilder: (context, index) {
                  Permission p = widget.requiredPermissions[index];
                  return ListTile(
                    contentPadding: EdgeInsets.symmetric(vertical: 8),
                    leading: CircleAvatar(
                      backgroundColor: Colors.white10,
                      child: Icon(_getPermissionIcon(p), color: Colors.orange),
                    ),
                    title: Text(_getPermissionName(p), style: TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text(_getPermissionDescription(p), style: TextStyle(color: Colors.white60)),
                  );
                },
              ),
            ),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.orange,
                  foregroundColor: Colors.white,
                  padding: EdgeInsets.symmetric(vertical: 20),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))
                ),
                onPressed: _requestPermissions,
                child: Text("ENTENDIDO, SOLICITAR PERMISOS"),
              ),
            )
          ],
        ),
      ),
    );
  }
}
