import 'package:flutter/material.dart';

enum ConnectionStep { wifi, discovery, handshake, done }

class ConnectionProgressWidget extends StatelessWidget {
  final ValueNotifier<ConnectionStep> currentStep;
  final String? errorMessage;

  const ConnectionProgressWidget({
    Key? key,
    required this.currentStep,
    this.errorMessage,
  }) : super(key: key);

  Widget _buildStep(ConnectionStep step, IconData icon, String title, String description) {
    return ValueListenableBuilder<ConnectionStep>(
      valueListenable: currentStep,
      builder: (context, activeStep, child) {
        bool isActive = activeStep == step;
        bool isPast = activeStep.index > step.index;
        
        Color iconColor = isPast ? Colors.green : (isActive ? Colors.orange : Colors.grey[800]!);
        
        return AnimatedOpacity(
          duration: Duration(milliseconds: 300),
          opacity: (isActive || isPast) ? 1.0 : 0.3,
          child: Row(
            children: [
              Container(
                padding: EdgeInsets.all(12),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: iconColor.withValues(alpha: 0.2),
                ),
                child: isActive 
                    ? SizedBox(width: 24, height: 24, child: CircularProgressIndicator(color: Colors.orange, strokeWidth: 2))
                    : Icon(isPast ? Icons.check : icon, color: iconColor),
              ),
              SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: TextStyle(fontWeight: FontWeight.bold, color: isActive ? Colors.white : Colors.white70)),
                    if (isActive) 
                      Text(description, style: TextStyle(color: Colors.white54, fontSize: 12)),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline, color: Colors.red, size: 64),
              SizedBox(height: 16),
              Text("Error de Conexión", style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              SizedBox(height: 8),
              Text(errorMessage!, textAlign: TextAlign.center, style: TextStyle(color: Colors.white70)),
              SizedBox(height: 24),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
                onPressed: () => Navigator.pop(context),
                child: Text("VOLVER"),
              )
            ],
          ),
        ),
      );
    }

    return Center(
      child: Container(
        margin: EdgeInsets.all(24),
        padding: EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: Colors.black87,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.orange.withValues(alpha: 0.5)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text("Conectando al Enjambre", style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.orange)),
            SizedBox(height: 24),
            _buildStep(ConnectionStep.wifi, Icons.wifi, "Conexión Hotspot", "Estableciendo enlace de radio WiFi..."),
            SizedBox(height: 16),
            _buildStep(ConnectionStep.discovery, Icons.radar, "Buscando Enjambre", "Escaneando broadcast UDP en la red..."),
            SizedBox(height: 16),
            _buildStep(ConnectionStep.handshake, Icons.lock, "Handshake TCP", "Negociando conexión segura..."),
            SizedBox(height: 16),
            _buildStep(ConnectionStep.done, Icons.check_circle, "¡Conectado!", "Redirigiendo..."),
          ],
        ),
      ),
    );
  }
}
