import 'package:shared_preferences/shared_preferences.dart';

class SharedPrefsService {
  static const String keySsid = "swarm_ssid";
  static const String keyPass = "swarm_pass";

  Future<void> saveHotspotCredentials(String ssid, String pass) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(keySsid, ssid);
    await prefs.setString(keyPass, pass);
  }

  Future<Map<String, String?>> getHotspotCredentials() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    return {
      'ssid': prefs.getString(keySsid),
      'pass': prefs.getString(keyPass),
    };
  }
}
