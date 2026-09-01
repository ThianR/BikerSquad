import 'dart:typed_data';

// Tamanio fijo del IV para AES-GCM (96 bits, recomendacion NIST SP 800-38D).
const int kGcmIvLength = 12;

// Tamanio fijo del tag de autenticacion GCM (128 bits).
const int kGcmTagLength = 16;

// Minimo de bytes utiles en un paquete serializado: Header(3) + IV(12) + al menos 1 byte de ciphertext + tag(16).
const int kHeaderLength = 3; // 1 byte SenderID + 2 bytes SequenceNumber
const int kMinPacketLength = kHeaderLength + kGcmIvLength + 1 + kGcmTagLength;

// Excepcion lanzada cuando un paquete no puede autenticarse o esta malformado.
class AuthenticationException implements Exception {
  final String message;
  const AuthenticationException(this.message);

  @override
  String toString() => 'AuthenticationException: $message';
}

// Value object inmutable que representa un paquete cifrado con AES-256-GCM.
//
// Wire format (bytes consecutivos, sin separadores):
//   [1 byte: SenderID] [2 bytes: SequenceNumber] [12 bytes: IV] [N bytes: ciphertext] [16 bytes: tag GCM]
class EncryptedPacket {
  final int senderId;
  final int sequenceNumber;

  // Vector de inicializacion unico por paquete.
  final Uint8List iv;

  // Datos cifrados (misma longitud que el plaintext original).
  final Uint8List ciphertext;

  // Tag de autenticacion GCM (16 bytes). Garantiza integridad.
  final Uint8List tag;

  const EncryptedPacket({
    required this.senderId,
    required this.sequenceNumber,
    required this.iv,
    required this.ciphertext,
    required this.tag,
  });

  // Parsea un paquete desde su representacion en wire format.
  // Lanza [AuthenticationException] si el buffer es demasiado corto.
  factory EncryptedPacket.fromBytes(List<int> raw) {
    if (raw.length < kMinPacketLength) {
      throw const AuthenticationException(
        'Paquete demasiado corto para contener IV + ciphertext + tag GCM.',
      );
    }

    final bytes = Uint8List.fromList(raw);
    final data = ByteData.sublistView(bytes);
    
    final senderId = data.getUint8(0);
    final sequenceNumber = data.getUint16(1, Endian.big);
    
    final iv = bytes.sublist(kHeaderLength, kHeaderLength + kGcmIvLength);
    final tag = bytes.sublist(bytes.length - kGcmTagLength);
    final ciphertext = bytes.sublist(kHeaderLength + kGcmIvLength, bytes.length - kGcmTagLength);

    return EncryptedPacket(
      senderId: senderId,
      sequenceNumber: sequenceNumber,
      iv: iv,
      ciphertext: ciphertext,
      tag: tag,
    );
  }

  // Serializa el paquete a wire format: [SenderID][SeqNum][IV][ciphertext][tag].
  Uint8List toBytes() {
    final result = Uint8List(kHeaderLength + kGcmIvLength + ciphertext.length + kGcmTagLength);
    final data = ByteData.sublistView(result);
    
    data.setUint8(0, senderId);
    data.setUint16(1, sequenceNumber, Endian.big);
    
    result.setRange(kHeaderLength, kHeaderLength + kGcmIvLength, iv);
    result.setRange(kHeaderLength + kGcmIvLength, kHeaderLength + kGcmIvLength + ciphertext.length, ciphertext);
    result.setRange(kHeaderLength + kGcmIvLength + ciphertext.length, result.length, tag);
    return result;
  }
}
