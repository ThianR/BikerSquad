import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

import 'encrypted_packet.dart';

// Servicio de criptografia AES-256-GCM para el cifrado de paquetes de voz.
//
// Cada llamada a [encryptPacket] genera un IV de 12 bytes unico con
// [Random.secure], garantizando que nunca se reutilice el mismo par (clave, IV).
//
// El tag GCM de 128 bits (16 bytes) garantiza integridad y autenticidad.
// Cualquier manipulacion del ciphertext, del IV o del tag lanza [AuthenticationException].
class CryptoService {
  static const int _keyLength = 32; // AES-256: 32 bytes
  static const int _tagLength = 16; // GCM tag: 128 bits

  final Uint8List _keyBytes;
  final Random _secureRandom;

  // Crea una instancia con la clave AES-256 proporcionada.
  // Lanza [ArgumentError] si la clave no tiene exactamente 32 bytes.
  CryptoService(List<int> keyBytes)
      : _keyBytes = Uint8List.fromList(keyBytes),
        _secureRandom = Random.secure() {
    if (keyBytes.length != _keyLength) {
      throw ArgumentError(
        'La clave AES-256 debe tener exactamente $_keyLength bytes. '
        'Se recibieron ${keyBytes.length}.',
      );
    }
  }

  // Genera una clave de 32 bytes aleatoria. Util para pruebas o para la sesion inicial.
  static Uint8List generateKey() {
    final random = Random.secure();
    return Uint8List.fromList(List<int>.generate(32, (_) => random.nextInt(256)));
  }

  // Cifra [plaintext] con AES-256-GCM y empaqueta metadatos.
  // Genera un IV fresco de 12 bytes en cada llamada.
  // Retorna un [EncryptedPacket] con senderId, sequenceNumber, iv, ciphertext y tag separados.
  EncryptedPacket encryptPacket(List<int> plaintext, {required int senderId, required int sequenceNumber}) {
    final iv = _generateIv();
    final params = AEADParameters(
      KeyParameter(_keyBytes),
      _tagLength * 8, // longitud del tag en bits
      iv,
      Uint8List(0), // sin AAD (Additional Authenticated Data) por ahora
    );

    final cipher = GCMBlockCipher(AESEngine())..init(true, params);

    final input = Uint8List.fromList(plaintext);
    final output = Uint8List(cipher.getOutputSize(input.length));
    int offset = cipher.processBytes(input, 0, input.length, output, 0);
    cipher.doFinal(output, offset);

    // PointyCastle concatena el tag al final del output:
    // output = [ciphertext (plaintext.length bytes)] [tag (_tagLength bytes)]
    final ciphertext = output.sublist(0, plaintext.length);
    final tag = output.sublist(plaintext.length);

    return EncryptedPacket(
      senderId: senderId,
      sequenceNumber: sequenceNumber,
      iv: iv,
      ciphertext: ciphertext,
      tag: tag,
    );
  }

  // Descifra y autentica el [packet].
  // Lanza [AuthenticationException] si el tag no es valido (datos manipulados).
  List<int> decryptPacket(EncryptedPacket packet) {
    final params = AEADParameters(
      KeyParameter(_keyBytes),
      _tagLength * 8,
      packet.iv,
      Uint8List(0),
    );

    final cipher = GCMBlockCipher(AESEngine())..init(false, params);

    // Reconstruir el buffer que PointyCastle espera: [ciphertext][tag]
    final input = Uint8List(packet.ciphertext.length + packet.tag.length);
    input.setRange(0, packet.ciphertext.length, packet.ciphertext);
    input.setRange(packet.ciphertext.length, input.length, packet.tag);

    try {
      final output = Uint8List(cipher.getOutputSize(input.length));
      int offset = cipher.processBytes(input, 0, input.length, output, 0);
      cipher.doFinal(output, offset);
      return output.sublist(0, packet.ciphertext.length);
    } on InvalidCipherTextException catch (e) {
      throw AuthenticationException(
        'Fallo de autenticacion GCM. El paquete fue manipulado o la clave es incorrecta. '
        'Detalle: ${e.message}',
      );
    }
  }

  // Genera un IV de 12 bytes con el generador seguro del sistema operativo.
  Uint8List _generateIv() {
    return Uint8List.fromList(
      List<int>.generate(kGcmIvLength, (_) => _secureRandom.nextInt(256)),
    );
  }
}
