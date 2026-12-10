import 'dart:typed_data';

class PickedUploadFile {
  final String name;
  final Uint8List bytes;
  const PickedUploadFile(this.name, this.bytes);
}

Future<PickedUploadFile?> pickUploadFile({String accept = '*/*'}) async {
  return null;
}
