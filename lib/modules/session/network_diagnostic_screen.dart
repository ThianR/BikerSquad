import 'package:flutter/material.dart';
import '../../core/network/network_diagnostic_service.dart';

class NetworkDiagnosticScreen extends StatefulWidget {
  @override
  _NetworkDiagnosticScreenState createState() => _NetworkDiagnosticScreenState();
}

class _NetworkDiagnosticScreenState extends State<NetworkDiagnosticScreen> {
  final NetworkDiagnosticService _diagnosticService = NetworkDiagnosticService();
  List<DiagnosticResult> _results = [];
  bool _isRunning = true;

  @override
  void initState() {
    super.initState();
    _runDiagnostics();
  }

  void _runDiagnostics() async {
    setState(() {
      _isRunning = true;
      _results.clear();
    });

    final results = await _diagnosticService.runFullDiagnostic();
    
    setState(() {
      _results = results;
      _isRunning = false;
    });
  }

  Widget _buildStatusIcon(DiagnosticStatus status) {
    switch (status) {
      case DiagnosticStatus.passed:
        return Icon(Icons.check_circle, color: Colors.green);
      case DiagnosticStatus.failed:
        return Icon(Icons.error, color: Colors.red);
      case DiagnosticStatus.warning:
        return Icon(Icons.warning, color: Colors.orange);
      case DiagnosticStatus.pending:
        return SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text("Diagnóstico de Red")),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            if (_isRunning)
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  children: [
                    CircularProgressIndicator(color: Colors.orange),
                    SizedBox(height: 16),
                    Text("Ejecutando pruebas de compatibilidad P2P...", style: TextStyle(color: Colors.white70)),
                  ],
                ),
              ),
            Expanded(
              child: ListView.builder(
                itemCount: _results.length,
                itemBuilder: (context, index) {
                  final result = _results[index];
                  return Card(
                    color: Colors.white10,
                    margin: EdgeInsets.only(bottom: 12),
                    child: ListTile(
                      leading: _buildStatusIcon(result.status),
                      title: Text(result.title, style: TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text(result.message, style: TextStyle(color: Colors.white60)),
                    ),
                  );
                },
              ),
            ),
            if (!_isRunning)
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.orange,
                  foregroundColor: Colors.white,
                  padding: EdgeInsets.symmetric(horizontal: 40, vertical: 16),
                ),
                onPressed: _runDiagnostics,
                child: Text("REPETIR PRUEBAS"),
              ),
          ],
        ),
      ),
    );
  }
}
