/// This file contains utils for determining type of a folder
/// Whether it's a legendary "year folder", album, trash, etc
import 'dart:io';

import 'package:gpth/utils.dart';
import 'package:path/path.dart' as p;

// Google translates this name to the language of the account.
// Only names confirmed by users are here - guessed ones could match real albums
// \s because some exports have a non-breaking space before the year
final _yearFolder = RegExp(
    r'^(Photos from|Fotos von|Fotos del|Fotos de|Foto da|Foto_s van|תמונות משנת)'
    r'\s(20|19|18)\d{2}$');

bool isYearFolder(Directory dir) => _yearFolder.hasMatch(p.basename(dir.path));

Future<bool> isAlbumFolder(Directory dir) =>
    dir.parent.list().whereType<Directory>().any((e) => isYearFolder(e));
