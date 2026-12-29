import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

final class _DataBlob extends Struct {
  @Uint32()
  external int length;

  external Pointer<Uint8> data;
}

typedef _CryptNative = Int32 Function(
    Pointer<_DataBlob>,
    Pointer<Utf16>,
    Pointer<_DataBlob>,
    Pointer<Void>,
    Pointer<Void>,
    Uint32,
    Pointer<_DataBlob>);
typedef _CryptDart = int Function(Pointer<_DataBlob>, Pointer<Utf16>,
    Pointer<_DataBlob>, Pointer<Void>, Pointer<Void>, int, Pointer<_DataBlob>);

/// Stores the loopback credential using Windows DPAPI in the current user scope.
class WindowsCredential {
  const WindowsCredential(this.file);

  final File file;

  Future<String?> read() async {
    if (!await file.exists()) return null;
    return utf8.decode(_crypt(await file.readAsBytes(), protect: false));
  }

  Future<void> write(String password) async {
    final protected = _crypt(utf8.encode(password), protect: true);
    final temp = File('${file.path}.tmp');
    await temp.writeAsBytes(protected, flush: true);
    await temp.rename(file.path);
  }

  Uint8List _crypt(List<int> bytes, {required bool protect}) {
    final crypt32 = DynamicLibrary.open('crypt32.dll');
    final kernel32 = DynamicLibrary.open('kernel32.dll');
    final operation = crypt32.lookupFunction<_CryptNative, _CryptDart>(
        protect ? 'CryptProtectData' : 'CryptUnprotectData');
    final localFree = kernel32.lookupFunction<
        Pointer<Void> Function(Pointer<Void>),
        Pointer<Void> Function(Pointer<Void>)>('LocalFree');
    return using((arena) {
      final input = arena<_DataBlob>();
      final output = arena<_DataBlob>();
      final buffer = arena<Uint8>(bytes.length);
      buffer.asTypedList(bytes.length).setAll(0, bytes);
      input.ref
        ..length = bytes.length
        ..data = buffer;
      try {
        const uiForbidden = 1;
        if (operation(input, nullptr, nullptr, nullptr, nullptr, uiForbidden,
                output) ==
            0) {
          throw StateError(
              'Windows could not access this host’s local engine credential.');
        }
        return Uint8List.fromList(
            output.ref.data.asTypedList(output.ref.length));
      } finally {
        buffer.asTypedList(bytes.length).fillRange(0, bytes.length, 0);
        if (output.ref.data != nullptr) {
          output.ref.data
              .asTypedList(output.ref.length)
              .fillRange(0, output.ref.length, 0);
          localFree(output.ref.data.cast<Void>());
        }
      }
    });
  }
}
