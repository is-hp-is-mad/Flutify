import 'dart:typed_data';

import 'package:flutify_app/services/auth/proto_codec.dart';

/// A read-only protobuf message tree: splits out all fields once and looks
/// values up by field number.
///
/// Server-driven Watch Feed components are numerous and their fields drift, so
/// everything is lenient: missing fields return empty values, corrupt bytes are
/// truncated where the error occurs (fields parsed so far are kept), and
/// nothing ever throws.
class ProtoMsg {
  final Map<int, List<ProtoField>> _fields;

  const ProtoMsg._(this._fields);

  /// Empty message: every lookup returns empty.
  static const ProtoMsg empty = ProtoMsg._({});

  factory ProtoMsg.parse(List<int> bytes) {
    if (bytes.isEmpty) return empty;
    final data = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
    final fields = <int, List<ProtoField>>{};
    final reader = ProtoReader(data);
    try {
      ProtoField? field;
      while ((field = reader.next()) != null) {
        (fields[field!.number] ??= []).add(field);
      }
    } catch (_) {
      // Corruption such as an out-of-range length: keep the fields read so far.
    }
    return ProtoMsg._(fields);
  }

  bool has(int number) => _fields.containsKey(number);

  ProtoField? _last(int number, int wireType) {
    final list = _fields[number];
    if (list == null) return null;
    for (var i = list.length - 1; i >= 0; i--) {
      if (list[i].wireType == wireType) return list[i];
    }
    return null;
  }

  Iterable<ProtoField> _all(int number, int wireType) =>
      (_fields[number] ?? const <ProtoField>[]).where(
        (f) => f.wireType == wireType,
      );

  /// String field; empty string when missing.
  String str(int number) => _last(number, 2)?.asString ?? '';

  /// Repeated string field.
  List<String> strs(int number) => [
    for (final f in _all(number, 2)) f.asString,
  ];

  /// Varint field (int / enum); 0 when missing.
  int integer(int number) => _last(number, 0)?.varintValue ?? 0;

  /// Bool field; false when missing.
  bool flag(int number) => integer(number) != 0;

  /// Raw bytes field; null when missing.
  Uint8List? bytes(int number) => _last(number, 2)?.bytesValue;

  /// Nested message; [empty] when missing.
  ProtoMsg msg(int number) {
    final f = _last(number, 2);
    return f == null ? empty : ProtoMsg.parse(f.bytesValue);
  }

  /// Repeated nested message.
  List<ProtoMsg> msgs(int number) => [
    for (final f in _all(number, 2)) ProtoMsg.parse(f.bytesValue),
  ];

  /// google.protobuf.Any field (type_url = 1, value = 2); null when missing.
  ProtoAny? any(int number) {
    if (!has(number)) return null;
    final any = ProtoAny.fromMsg(msg(number));
    return any.typeUrl.isEmpty ? null : any;
  }

  /// Repeated Any field; entries without a type_url are skipped.
  List<ProtoAny> anys(int number) => [
    for (final m in msgs(number))
      if (m.str(1).isNotEmpty) ProtoAny.fromMsg(m),
  ];
}

/// google.protobuf.Any: type URL + inner message.
class ProtoAny {
  final String typeUrl;
  final ProtoMsg value;

  const ProtoAny(this.typeUrl, this.value);

  factory ProtoAny.fromMsg(ProtoMsg msg) => ProtoAny(msg.str(1), msg.msg(2));

  /// Short type name, e.g.
  /// `type.googleapis.com/spotify.watchfeed.component.item.v1.Hashtag` →
  /// `Hashtag`.
  String get typeName {
    final dot = typeUrl.lastIndexOf('.');
    return dot < 0 ? typeUrl : typeUrl.substring(dot + 1);
  }
}
