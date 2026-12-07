/// Tiện ích chuỗi / định dạng dùng chung.
library;

const _viFrom =
    'àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđ';
const _viTo =
    'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd';

final Map<int, int> _viMap = {
  for (var i = 0; i < _viFrom.length; i++)
    _viFrom.codeUnitAt(i): _viTo.codeUnitAt(i),
};

/// Bỏ dấu tiếng Việt + lowercase để tìm kiếm không phân biệt dấu.
String normalizeSearch(String s) {
  final lower = s.toLowerCase();
  final buf = StringBuffer();
  for (final c in lower.codeUnits) {
    final m = _viMap[c];
    if (m != null) {
      buf.writeCharCode(m);
    } else if (c >= 0x0300 && c <= 0x036f) {
      // dấu tổ hợp (NFD) -> bỏ
    } else {
      buf.writeCharCode(c);
    }
  }
  return buf.toString();
}

String formatDuration(Duration d, {bool long = false}) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  final s = d.inSeconds.remainder(60);
  if (long) {
    if (h > 0) return '$h giờ $m phút';
    return '${d.inMinutes} phút';
  }
  final ss = s.toString().padLeft(2, '0');
  if (h > 0) return '$h:${m.toString().padLeft(2, '0')}:$ss';
  return '$m:$ss';
}

String formatBytes(int bytes) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var v = bytes.toDouble();
  var i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  return '${v.toStringAsFixed(i == 0 ? 0 : 1)} ${units[i]}';
}

const audioExtensions = {
  'mp3', 'flac', 'm4a', 'mp4', 'aac', 'alac', 'ogg', 'oga', 'opus', 'wav',
  'aif', 'aiff', 'wma', 'ape', 'wv', 'dsf', 'dff', 'mka', 'webm',
};

bool isAudioFile(String name) {
  final i = name.lastIndexOf('.');
  if (i < 0) return false;
  return audioExtensions.contains(name.substring(i + 1).toLowerCase());
}

String mimeForExtension(String ext) {
  switch (ext.toLowerCase()) {
    case 'mp3':
      return 'audio/mpeg';
    case 'flac':
      return 'audio/flac';
    case 'm4a':
    case 'mp4':
    case 'alac':
      return 'audio/mp4';
    case 'aac':
      return 'audio/aac';
    case 'ogg':
    case 'oga':
      return 'audio/ogg';
    case 'opus':
      return 'audio/opus';
    case 'wav':
      return 'audio/wav';
    case 'aif':
    case 'aiff':
      return 'audio/aiff';
    case 'wma':
      return 'audio/x-ms-wma';
    case 'webm':
      return 'audio/webm';
    case 'mka':
      return 'audio/x-matroska';
    default:
      return 'application/octet-stream';
  }
}
