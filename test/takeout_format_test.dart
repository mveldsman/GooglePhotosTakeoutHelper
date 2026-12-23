import 'dart:convert';
import 'dart:io';

import 'package:gpth/date_extractor.dart';
import 'package:gpth/folder_classify.dart';
import 'package:gpth/grouping.dart';
import 'package:gpth/media.dart';
import 'package:gpth/moving.dart';
import 'package:gpth/utils.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('gpth-test'));
  tearDown(() => dir.deleteSync(recursive: true));

  File file(String name, [String content = 'x']) =>
      File(p.join(dir.path, name))..writeAsStringSync(content);

  group('finds json', () {
    // media name -> json name
    const normal = {
      'old.jpg': 'old.jpg.json',
      'new.jpg': 'new.jpg.supplemental-metadata.json',
      'new(3).jpg': 'new.jpg.supplemental-metadata(3).json',
      'new-edited.jpg': 'new.jpg.supplemental-metadata.json',
      // real names - some exports don't cut them...
      '04eeb04a-f6d4-4081-863c-c56b728db74e.jpg':
          '04eeb04a-f6d4-4081-863c-c56b728db74e.jpg.supplemental-metadata.json',
      '04eeb04a-f6d4-4081-863c-c56b728db74e(1).jpg':
          '04eeb04a-f6d4-4081-863c-c56b728db74e.jpg.supplemental-metadata(1).json',
      '04eeb04a-f6d4-4081-863c-c56b728db74e-edited.jpg':
          '04eeb04a-f6d4-4081-863c-c56b728db74e.jpg.supplemental-metadata.json',
      // ...and some do (upstream #449)
      'Screenshot_20230417-090608_Call settings.jpg':
          'Screenshot_20230417-090608_Call settings.jpg.s.json',
      'Screenshot_20230814-203649_Telegram.jpg':
          'Screenshot_20230814-203649_Telegram.jpg.supple.json',
      'Screenshot_20230506-010055_Chrome.jpg':
          'Screenshot_20230506-010055_Chrome.jpg.suppleme.json',
    };
    const onlyTryhard = {
      'IMG_1.MP4': 'IMG_1.HEIC.supplemental-metadata.json',
      '04eeb04a-f6d4-4081-863c-c56b728db74e.MP4':
          '04eeb04a-f6d4-4081-863c-c56b728db74e.HEIC.supplemental-metadata.json',
      'IMG_1(2).MOV': 'IMG_1.HEIC.supplemental-metadata(2).json',
      'PXL_1.MP': 'PXL_1.MP.jpg.supplemental-metadata.json',
    };
    for (final e in {...normal, ...onlyTryhard}.entries) {
      test('${e.key} -> ${e.value}', () async {
        final media = file(e.key);
        file(e.value, '{"photoTakenTime": {"timestamp": "1600000000"}}');
        final date = DateTime.fromMillisecondsSinceEpoch(1600000000 * 1000);
        expect(await jsonExtractor(media),
            normal.containsKey(e.key) ? date : null);
        expect(await jsonExtractor(media, tryhard: true), date);
      });
    }

    test('of the right photo when the name is long', () async {
      final name = 'a' * 46;
      final media = file('$name(1).jpg');
      file('$name.json', '{"photoTakenTime": {"timestamp": "1"}}');
      file('$name(1).json', '{"photoTakenTime": {"timestamp": "2"}}');
      expect((await jsonExtractor(media))?.millisecondsSinceEpoch, 2000);
    });
  });

  test('setModifiedTime() tells if it worked', () async {
    final photo = file('a.jpg');
    final time = DateTime(2022, 11, 10, 12, 30);
    expect(await setModifiedTime(photo, time), true);
    expect(photo.lastModifiedSync(), time);
    expect(
        await setModifiedTime(File(p.join(dir.path, 'no.jpg')), time), false);
  });

  test('year folders', () {
    for (final name in [
      'Photos from 2024',
      'Photos from\u00A02024',
      'Fotos von 2024',
      'Fotos del 2024',
      'Fotos de 2024',
      'Foto da 2024',
      'Foto_s van 2024',
      'תמונות משנת 2024',
    ]) {
      expect(isYearFolder(Directory(name)), true, reason: name);
    }
    for (final name in ['Trip from 2024', 'Fotos von Oma', '2024']) {
      expect(isYearFolder(Directory(name)), false, reason: name);
    }
  });

  test('wherePhotoVideo() takes RAWs and skips macOS metadata', () {
    final files = ['a.DNG', 'a.CR2', 'a.MP', '._a.jpg', 'a.json'].map(File.new);
    expect(
        files.wherePhotoVideo().map((e) => e.path), ['a.DNG', 'a.CR2', 'a.MP']);
  });

  test('isSameOrWithin()', () {
    expect(isSameOrWithin('out/in', 'out/in/'), true);
    expect(isSameOrWithin('out/in', './out/in/Takeout'), true);
    expect(isSameOrWithin('out/other', 'out/in'), false);
  });

  test('big files of same size are not duplicates', () {
    Media big(String name, int lastByte) {
      final f = File(p.join(dir.path, name)).openSync(mode: FileMode.write);
      f.setPositionSync(maxFileSize);
      f.writeByteSync(lastByte);
      f.closeSync();
      return Media({null: File(p.join(dir.path, name))});
    }

    final media = [big('a.mp4', 1), big('b.mp4', 2), big('b-copy.mp4', 2)];
    expect(removeDuplicates(media), 1);
    expect(media.map((e) => p.basename(e.firstFile.path)), ['a.mp4', 'b.mp4']);
  });

  test('exif prefers date of taking over date of editing', () async {
    // minimal little-endian TIFF: DateTime in IFD0, DateTimeOriginal in ExifIFD
    List<int> u16(int v) => [v & 255, v >> 8];
    List<int> u32(int v) => [...u16(v & 0xffff), ...u16(v >> 16)];
    final tiff = [
      ...ascii.encode('II'), ...u16(42), ...u32(8), //
      ...u16(2),
      ...u16(0x0132), ...u16(2), ...u32(20), ...u32(56),
      ...u16(0x8769), ...u16(4), ...u32(1), ...u32(38),
      ...u32(0),
      ...u16(1), // offset 38
      ...u16(0x9003), ...u16(2), ...u32(20), ...u32(76),
      ...u32(0),
      ...ascii.encode('2024:05:05 05:05:05\x00'), // offset 56
      ...ascii.encode('2010:01:02 03:04:05\x00'), // offset 76
    ];
    final image = File(p.join(dir.path, 'a.tiff'))..writeAsBytesSync(tiff);
    expect(await exifExtractor(image), DateTime(2010, 1, 2, 3, 4, 5));
  });

  test('moves files between drives', () async {
    final otherDrive = Directory('/dev/shm').createTempSync('gpth-test');
    addTearDown(() => otherDrive.deleteSync(recursive: true));
    final photo = file('a.jpg', 'content');
    await moveFiles(
      [
        Media({null: photo}, dateTaken: DateTime(2020), dateTakenAccuracy: 0),
      ],
      otherDrive,
      copy: false,
      divideToDates: false,
      albumBehavior: 'nothing',
    ).toList();
    final moved = File(p.join(otherDrive.path, 'ALL_PHOTOS', 'a.jpg'));
    expect(moved.readAsStringSync(), 'content');
    expect(photo.existsSync(), false);
  }, testOn: 'linux');

  test('windows shortcut points to the photo', () async {
    final photo = file("it's a photo.jpg");
    final album = Directory(p.join(dir.path, "Mom's trip"))..createSync();
    final link = await createShortcut(album, photo);
    final res = await Process.run(
      'powershell.exe',
      [
        '-NoProfile',
        '-Command',
        r'(New-Object -ComObject WScript.Shell)'
            r'.CreateShortcut($env:GPTH_LINK).TargetPath',
      ],
      environment: {'GPTH_LINK': link.path},
    );
    final target = File(res.stdout.toString().trim());
    expect(target.existsSync(), true, reason: target.path);
    expect(p.basename(target.path), "it's a photo.jpg");
  }, testOn: 'windows');
}
