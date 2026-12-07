import 'dart:typed_data';

/// How a binary inside a framework links.
enum Linkage {
  /// A static archive (`ar`), linked into the app binary.
  static,

  /// A dynamic library, embedded in the app bundle.
  dynamic,

  /// Not recognised.
  unknown,
}

/// Returns up to [length] bytes of a binary starting at [offset]; fewer at
/// the end of the input.
typedef ReadAt = Uint8List Function(int offset, int length);

/// Reads just enough of a binary of [size] bytes to tell a static archive
/// from a dynamic library, looking through a universal (fat) wrapper at the
/// first slice.
Linkage linkageOf(ReadAt read, int size) =>
    _detect(read, size, 0, allowFat: true);

Linkage _detect(ReadAt read, int size, int offset, {required bool allowFat}) {
  if (offset < 0 || offset + 32 > size) return Linkage.unknown;
  final head = read(offset, 32);
  if (head.length < 16) return Linkage.unknown;
  if (String.fromCharCodes(head.sublist(0, 8)) == '!<arch>\n') {
    return Linkage.static;
  }
  final view = ByteData.sublistView(head);
  final be = view.getUint32(0);
  if (allowFat && (be == 0xcafebabe || be == 0xcafebabf)) {
    final count = view.getUint32(4);
    if (count == 0 || count > 32) return Linkage.unknown;
    final int sliceOffset;
    if (be == 0xcafebabe) {
      sliceOffset = view.getUint32(8 + 8);
    } else {
      sliceOffset =
          view.getUint32(8 + 8) * 0x100000000 + view.getUint32(8 + 12);
    }
    return _detect(read, size, sliceOffset, allowFat: false);
  }
  final le = view.getUint32(0, Endian.little);
  if (le == 0xfeedfacf || le == 0xfeedface) {
    const mhDylib = 6;
    return view.getUint32(12, Endian.little) == mhDylib
        ? Linkage.dynamic
        : Linkage.unknown;
  }
  return Linkage.unknown;
}
