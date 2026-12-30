import 'dart:convert';
import 'dart:typed_data';

/// Minimal Protobuf wire-format encoder/decoder (pure Dart, no protoc / code
/// generation needed).
///
/// Covers only the types Spotify's sign-in and Connect messages use: varint,
/// length-delimited (string / bytes / nested messages), int32 / int64 / enum /
/// bool encoded as varints, and double (writing only). proto3 semantics: fields with default
/// values are not encoded; a missing field decodes as the default.
///
/// Wire format reference: https://protobuf.dev/programming-guides/encoding/

/// Wire type constants
class _WireType {
  static const int varint = 0;
  static const int fixed64 = 1;
  static const int lengthDelimited = 2;
}

/// Protobuf writer: write fields in field-number order, then call toBytes().
class ProtoWriter {
  final BytesBuilder _b = BytesBuilder();

  /// Writes a tag (field number << 3 | wireType).
  void _tag(int field, int wireType) => _varint((field << 3) | wireType);

  /// Unsigned varint.
  void _varint(int value) {
    // Dart's native int is 64-bit; negative numbers are written as unsigned
    // 64-bit two's complement (which is what proto does for negative int32).
    var v = value;
    for (var i = 0; i < 10; i++) {
      final byte = v & 0x7f;
      // Logical (unsigned) right shift by 7 bits
      v = (v >> 7) & ~(-1 << (64 - 7));
      if (v == 0) {
        _b.addByte(byte);
        return;
      }
      _b.addByte(byte | 0x80);
    }
  }

  /// int32 / int64 / enum: written only when non-zero.
  void int32(int field, int value) {
    if (value == 0) return;
    _tag(field, _WireType.varint);
    _varint(value);
  }

  /// Writes a varint unconditionally: proto2 required fields, repeated enums,
  /// etc. must appear explicitly in the message even when the value is 0
  /// (e.g. PRODUCT_CLIENT = 0).
  void varintAlways(int field, int value) {
    _tag(field, _WireType.varint);
    _varint(value);
  }

  void int64(int field, int value) => int32(field, value);

  void enumValue(int field, int value) => int32(field, value);

  void boolValue(int field, bool value) {
    if (!value) return;
    _tag(field, _WireType.varint);
    _varint(1);
  }

  /// string: written only when non-empty.
  void string(int field, String value) {
    if (value.isEmpty) return;
    bytes(field, utf8.encode(value));
  }

  /// bytes: written only when non-empty.
  void bytes(int field, List<int> value) {
    if (value.isEmpty) return;
    _tag(field, _WireType.lengthDelimited);
    _varint(value.length);
    _b.add(value);
  }

  /// double: written only when non-zero.
  void doubleValue(int field, double value) {
    if (value == 0) return;
    _tag(field, _WireType.fixed64);
    final data = ByteData(8)..setFloat64(0, value, Endian.little);
    _b.add(data.buffer.asUint8List());
  }

  /// `map<string, string>`: one key / value message per entry.
  void stringMap(int field, Map<String, String> values) {
    for (final MapEntry(:key, :value) in values.entries) {
      message(
        field,
        ProtoWriter()
          ..string(1, key)
          ..string(2, value),
      );
    }
  }

  /// Nested message / repeated element: written even when "empty" (the
  /// caller decides whether to write it).
  void message(int field, ProtoWriter writer) {
    final data = writer.toBytes();
    _tag(field, _WireType.lengthDelimited);
    _varint(data.length);
    _b.add(data);
  }

  Uint8List toBytes() => _b.toBytes();
}

/// A single decoded field.
class ProtoField {
  final int number;
  final int wireType;

  /// Varint value (valid when wireType == 0).
  final int varintValue;

  /// Raw length-delimited bytes (valid when wireType == 2).
  final Uint8List bytesValue;

  ProtoField(this.number, this.wireType, this.varintValue, this.bytesValue);

  String get asString => utf8.decode(bytesValue, allowMalformed: true);

  /// Parses this field as a nested message.
  ProtoReader get asMessage => ProtoReader(bytesValue);
}

/// Protobuf reader: iterates over fields. Unknown fields are skipped
/// automatically.
class ProtoReader {
  final Uint8List _data;
  int _pos = 0;

  ProtoReader(this._data);

  bool get hasMore => _pos < _data.length;

  int _readVarint() {
    var result = 0;
    var shift = 0;
    while (_pos < _data.length) {
      final byte = _data[_pos++];
      result |= (byte & 0x7f) << shift;
      if ((byte & 0x80) == 0) break;
      shift += 7;
    }
    return result;
  }

  /// Reads the next field; returns null at the end.
  ProtoField? next() {
    if (!hasMore) return null;
    final tag = _readVarint();
    final field = tag >> 3;
    final wireType = tag & 0x7;

    switch (wireType) {
      case _WireType.varint:
        return ProtoField(field, wireType, _readVarint(), Uint8List(0));
      case _WireType.lengthDelimited:
        final len = _readVarint();
        if (len < 0 || len > _data.length - _pos) {
          _pos = _data.length;
          return null;
        }
        final value = Uint8List.sublistView(_data, _pos, _pos + len);
        _pos += len;
        return ProtoField(field, wireType, 0, value);
      case 5: // fixed32: skip 4 bytes
        if (_data.length - _pos < 4) {
          _pos = _data.length;
          return null;
        }
        _pos += 4;
        return ProtoField(field, wireType, 0, Uint8List(0));
      case 1: // fixed64: skip 8 bytes
        if (_data.length - _pos < 8) {
          _pos = _data.length;
          return null;
        }
        _pos += 8;
        return ProtoField(field, wireType, 0, Uint8List(0));
      default:
        // Unsupported wire type: cannot be skipped safely, so stop.
        _pos = _data.length;
        return null;
    }
  }

  /// Iterates over all fields and invokes the callback.
  void forEach(void Function(ProtoField field) fn) {
    ProtoField? f;
    while ((f = next()) != null) {
      fn(f!);
    }
  }
}
