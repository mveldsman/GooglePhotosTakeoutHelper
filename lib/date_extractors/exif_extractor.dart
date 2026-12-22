import 'dart:io';
import 'dart:math';

import 'package:exif/exif.dart';
import 'package:gpth/utils.dart';
import 'package:mime/mime.dart';

/// DateTime from exif data *potentially* hidden within a [file]
///
/// You can try this with *any* file, it either works or not 🤷
Future<DateTime?> exifExtractor(File file) async {
  // if file is not image or >32MiB - DO NOT crash :D
  if (!(lookupMimeType(file.path)?.startsWith('image/') ?? false) ||
      await file.length() > maxFileSize) {
    return null;
  }
  // NOTE: reading whole file may seem slower than using readExifFromFile
  // but while testing it was actually 2x faster on my pc 0_o
  // i have nvme + btrfs, but still, will leave as is
  final bytes = await file.readAsBytes();
  // this returns empty {} if file doesn't have exif so don't worry
  final Map<String, IfdTag> tags;
  try {
    tags = await readExifFromBytes(bytes);
  } catch (_) {
    // corrupted exif throws all kinds of errors - don't let one photo stop all
    return null;
  }
  String? datetime;
  // try if any of these exists
  // 'Image DateTime' is last because photo editors overwrite it
  datetime ??= _exifDate(tags['EXIF DateTimeOriginal']);
  datetime ??= _exifDate(tags['EXIF DateTimeDigitized']);
  datetime ??= _exifDate(tags['Image DateTime']);
  if (datetime == null) return null;
  // replace all shitty separators that are sometimes met
  datetime = datetime
      .replaceAll('-', ':')
      .replaceAll('/', ':')
      .replaceAll('.', ':')
      .replaceAll('\\', ':')
      .replaceAll(': ', ':0')
      .substring(0, min(datetime.length, 19))
      .replaceFirst(':', '-') // replace two : year/month to comply with iso
      .replaceFirst(':', '-');
  // now date is like: "1999-06-23 23:55"
  return DateTime.tryParse(datetime);
}

/// Cameras without a clock set write empty or "0000:00:00 00:00:00" dates
String? _exifDate(IfdTag? tag) {
  final date = tag?.printable.trim();
  return date == null || date.isEmpty || date.startsWith('0000') ? null : date;
}
