import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:music_anti_blur/admin/folder_parser.dart';

PickedFile f(String path) => PickedFile(path: path, size: 1, read: () async => Uint8List(0));

void main() {
  test('nested: two artists become two groups', () {
    final albums = parseAlbums([f('A/One/01 - x.mp3'), f('B/Two/01 - y.mp3')]);
    expect(albums.map((a) => (a.artist, a.title)), [('A', 'One'), ('B', 'Two')]);
  });

  test('flat folder with pattern for all tracks gets the artist', () {
    final album = parseAlbums([f('Hits/Band - One.mp3'), f('Hits/band - Two.mp3')]).single;
    expect(album.artist, 'Band');
    expect(album.title, 'Hits');
    expect(album.tracks.map((t) => t.title), ['One', 'Two']);
  });

  test('flat folder with different artists stays undefined and keeps titles', () {
    final album = parseAlbums([f('Mix/Band - One.mp3'), f('Mix/Other - Two.mp3')]).single;
    expect(album.hasArtist, isFalse);
    expect(album.tracks.map((t) => t.title), ['Band - One', 'Other - Two']);
  });

  test('loose files are grouped by artist and the rest is undefined', () {
    final albums = parseAlbums([f('Band - One.mp3'), f('Band - Two.mp3'), f('Solo - Three.mp3'), f('plain.mp3')]);
    expect(albums.length, 3);
    expect(albums.where((a) => a.artist == 'Band').single.tracks.map((t) => t.title), ['One', 'Two']);
    expect(albums.where((a) => a.artist == 'Solo').single.tracks.single.title, 'Three');
    final undefinedAlbum = albums.where((a) => !a.hasArtist).single;
    expect(undefinedAlbum.tracks.single.title, 'plain');
  });

  test('mixed structure: nested artist, loose pattern files and undefined', () {
    final albums = parseAlbums([f('A/One/01 - x.mp3'), f('B - Song.mp3'), f('noname.mp3')]);
    expect(albums.where((a) => a.hasArtist).map((a) => a.artist).toSet(), {'A', 'B'});
    expect(albums.where((a) => !a.hasArtist).length, 1);
  });

  test('splitArtistTitle', () {
    expect(splitArtistTitle('Band - Title - Live'), (artist: 'Band', title: 'Title - Live'));
    expect(splitArtistTitle('NoSeparator'), isNull);
    expect(splitArtistTitle('Well-known'), isNull);
  });
}
