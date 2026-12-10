// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:async';
import 'dart:html' as html;
import 'dart:typed_data';

class PickedUploadFile {
  final String name;
  final Uint8List bytes;
  const PickedUploadFile(this.name, this.bytes);
}

Future<PickedUploadFile?> pickUploadFile({String accept = '*/*'}) async {
  final completer = Completer<PickedUploadFile?>();
  final input = html.FileUploadInputElement()..accept = accept;
  input.onChange.listen((_) {
    final files = input.files;
    if (files == null || files.isEmpty) {
      if (!completer.isCompleted) completer.complete(null);
      return;
    }
    final file = files.first;
    final reader = html.FileReader();
    reader.onLoadEnd.listen((_) {
      final result = reader.result;
      if (result is Uint8List) {
        if (!completer.isCompleted) completer.complete(PickedUploadFile(file.name, result));
      } else if (result is ByteBuffer) {
        if (!completer.isCompleted) completer.complete(PickedUploadFile(file.name, result.asUint8List()));
      } else {
        if (!completer.isCompleted) completer.complete(null);
      }
    });
    reader.readAsArrayBuffer(file);
  });
  input.click();
  return completer.future;
}
