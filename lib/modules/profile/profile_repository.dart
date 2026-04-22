import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../../core/models/member.dart';

// Repositorio para almacenar y recuperar la identidad local del usuario
// Cumple con el requerimiento de Data Persistence (Tarea 2)
class ProfileRepository {
  static const String KEY_ID = "profile_id";
  static const String KEY_NAME = "profile_name";
  static const String KEY_AVATAR = "profile_avatar";

  // Recupera el perfil actual o crea uno nuevo si no existe
  Future<Member> getLocalProfile() async {
    SharedPreferences prefs = await SharedPreferences.getInstance();
    
    String? id = prefs.getString(KEY_ID);
    if (id == null || id.isEmpty) {
      id = const Uuid().v4();
      await prefs.setString(KEY_ID, id);
    }

    String name = prefs.getString(KEY_NAME) ?? "Pilot_${id.substring(0, 4)}";
    String avatarUrl = prefs.getString(KEY_AVATAR) ?? "";

    return Member(
      id: id,
      name: name,
      avatarUrl: avatarUrl,
    );
  }

  // Actualiza los datos del perfil
  Future<void> saveProfile(String name, String avatarUrl) async {
    SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(KEY_NAME, name);
    await prefs.setString(KEY_AVATAR, avatarUrl);
  }
}
