abstract class DownloadHelper {
  Future<void> downloadFile(String url, String filename);
  Future<void> downloadBytes(List<int> bytes, String filename);
  Future<void> openBytesInNewTab(List<int> bytes, String filename, {String mimeType = 'application/pdf'});
}

DownloadHelper getDownloadHelper() => throw UnsupportedError('Cannot create download helper without platform');

