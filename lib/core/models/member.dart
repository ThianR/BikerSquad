import 'package:flutter/foundation.dart';

// Modelo de datos para un miembro del enjambre
class Member {
  final String id;
  final String name;
  final String avatarUrl;
  final String ipAddress;
  final bool isHost;
  final int stabilityScore;

  Member({
    @required this.id,
    @required this.name,
    this.avatarUrl,
    this.ipAddress,
    this.isHost = false,
    this.stabilityScore = 100,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'avatarUrl': avatarUrl,
      'ipAddress': ipAddress,
      'isHost': isHost,
      'stabilityScore': stabilityScore,
    };
  }

  factory Member.fromMap(Map<String, dynamic> map) {
    return Member(
      id: map['id'],
      name: map['name'],
      avatarUrl: map['avatarUrl'],
      ipAddress: map['ipAddress'],
      isHost: map['isHost'] ?? false,
      stabilityScore: map['stabilityScore'] ?? 100,
    );
  }
}
