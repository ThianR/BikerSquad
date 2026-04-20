import 'dart:async';
import 'package:multicast_dns/multicast_dns.dart';

// Servicio de descubrimiento de red (mDNS)
// Cumple con el requerimiento de detectar enjambres automáticos (Tarea 4)
class MDNSService {
  MDnsClient _client;
  final String serviceType = '_bikesquad._udp.local';

  MDNSService() {
    _client = MDnsClient();
  }

  // Busca hosts disponibles publicando el servicio en la red local
  Future<List<String>> discoverHosts(String swarmId) async {
    final List<String> hosts = [];
    
    await _client.start();
    
    // Buscar Ptr records para el servicio definido
    await for (final PtrResourceRecord ptr in _client.lookup<PtrResourceRecord>(
        ResourceRecordQuery.serverPointer(serviceType))) {
      
      // Buscar Srv records
      await for (final SrvResourceRecord srv in _client.lookup<SrvResourceRecord>(
          ResourceRecordQuery.service(ptr.domainName))) {
          
          // Buscar direcciones IP asociadas
          await for (final IPAddressResourceRecord ip in _client.lookup<IPAddressResourceRecord>(
              ResourceRecordQuery.addressIPv4(srv.target))) {
              
              final String address = ip.address.address;
              if (!hosts.contains(address)) {
                hosts.add(address);
              }
          }
      }
    }
    
    _client.stop();
    return hosts;
  }

  // Stop mDNS Client
  void stopClient() {
    if (_client != null) {
      _client.stop();
    }
  }
}
