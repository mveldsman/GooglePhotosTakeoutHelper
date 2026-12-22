import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// Runs the whole program on a small fake Takeout
void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('gpth-run'));
  tearDown(() => dir.deleteSync(recursive: true));

  void write(String path, List<int> bytes) => File(p.join(dir.path, path))
    ..createSync(recursive: true)
    ..writeAsBytesSync(bytes);

  void writeJson(String path, int time) =>
      write(path, utf8.encode('{"photoTakenTime": {"timestamp": "$time"}}'));

  Future<String> gpth(List<String> args, {String input = ''}) async {
    final process = await Process.start(
        Platform.resolvedExecutable, ['run', 'bin/gpth.dart', ...args]);
    process.stdin.write(input);
    await process.stdin.close();
    final out = process.stdout.transform(utf8.decoder).join();
    final err = process.stderr.transform(utf8.decoder).join();
    expect(await process.exitCode, 0, reason: '${await out}\n${await err}');
    return out;
  }

  int modified(String path) =>
      File(p.join(dir.path, path)).lastModifiedSync().millisecondsSinceEpoch ~/
      1000;

  test('sorts photos, albums and survives a corrupted photo', () async {
    const takeout = 'in/Takeout/Google Photos';
    write('$takeout/Photos from 2020/a.jpg', [1, 2, 3]);
    writeJson('$takeout/Photos from 2020/a.jpg.supplemental-metadata.json',
        1600000000);
    write('$takeout/Trip/a.jpg', [1, 2, 3]);
    write('$takeout/Photos from 2020/IMG_1.HEIC', [4]);
    writeJson('$takeout/Photos from 2020/IMG_1.HEIC.supplemental-metadata.json',
        1500000000);
    write('$takeout/Photos from 2020/IMG_1.MP4', [5]);
    // exif header that is cut in half
    write('$takeout/Photos from 2020/broken.jpg', [
      ...[0xFF, 0xD8, 0xFF, 0xE1, 0x00, 0x20],
      ...ascii.encode('Exif\x00\x00II'),
      0x2A,
      0x00,
      0x08,
    ]);

    await gpth([
      ...['--input', p.join(dir.path, 'in')],
      ...['--output', p.join(dir.path, 'out')],
      ...['--albums', 'duplicate-copy', '--copy'],
    ]);

    expect(modified('out/ALL_PHOTOS/a.jpg'), 1600000000);
    expect(modified('out/Trip/a.jpg'), 1600000000);
    expect(modified('out/ALL_PHOTOS/IMG_1.HEIC'), 1500000000);
    expect(modified('out/ALL_PHOTOS/IMG_1.MP4'), 1500000000);
    expect(
        File(p.join(dir.path, 'out/ALL_PHOTOS/date-unknown/broken.jpg'))
            .existsSync(),
        true);
    // --copy leaves input alone
    expect(File(p.join(dir.path, takeout, 'Trip/a.jpg')).existsSync(), true);
  });

  test('cleaning output leaves input that is deep inside of it', () async {
    write('out/old.txt', [0]);
    write('out/downloads/Takeout/Photos from 2020/a.jpg', [1]);

    await gpth(
      [
        ...['--input', '${p.join(dir.path, 'out/downloads/Takeout')}/'],
        ...['--output', p.join(dir.path, 'out')],
        ...['--albums', 'nothing'],
      ],
      input: '1\n',
    );

    expect(File(p.join(dir.path, 'out/old.txt')).existsSync(), false);
    expect(
        File(p.join(dir.path, 'out/ALL_PHOTOS/date-unknown/a.jpg'))
            .existsSync(),
        true);
  });
}
