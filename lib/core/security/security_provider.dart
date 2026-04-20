import 'package:encrypt/encrypt.dart';
import 'dart:typed_data';

// Proveedor de seguridad utilizando la librería 'encrypt' compatible con Flutter 1.17
// Implementa AES-256 para asegurar los paquetes de voz (Tarea 3).
class SecurityProvider {
  Encrypter _encrypter;
  IV _iv;

  // Inicializa la clave de 32 bytes
  Future<void> initializeKey(List<int> keyBytes) async {
    if (keyBytes.length != 32) {
      throw ArgumentError('La clave AES debe ser exactamente de 32 bytes');
    }
    
    final key = Key(Uint8List.fromList(keyBytes));
    // Usamos AES Mode SIC (CTR) o CBC para compatibilidad legada si GCM no está estable
    _encrypter = Encrypter(AES(key));
    _iv = IV.fromLength(16);
  }

  // Cifra el payload
  Future<List<int>> encryptData(List<int> payload) async {
    if (_encrypter == null) {
      throw StateError('La clave de seguridad no ha sido inicializada.');
    }

    final encrypted = _encrypter.encryptBytes(payload, iv: _iv);
    return encrypted.bytes;
  }

  // Descifra el paquete
  Future<List<int>> decryptData(List<int> encryptedPacket) async {
    if (_encrypter == null) {
      throw StateError('La clave de seguridad no ha sido inicializada.');
    }

    final decrypted = _encrypter.decryptBytes(Encrypted(Uint8List.fromList(encryptedPacket)), iv: _iv);
    return decrypted;
  }
}
