import 'package:record/record.dart';
void main() {
  print(RecordConfig(encoder: AudioEncoder.pcm16bits).autoGain);
}
