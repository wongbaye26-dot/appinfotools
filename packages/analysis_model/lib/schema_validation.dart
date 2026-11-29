/// 极小的 JSON Schema 子集校验器，**只供测试**。
///
/// 为什么不引 `json_schema` 包：它带一整串依赖，而这个项目只需要校验自家
/// 契约里用到的关键字（type / const / enum / required / properties /
/// additionalProperties / items / $ref）。自己写 100 行比引一个包更容易审。
///
/// 不支持 `patternProperties`、`allOf`、数值范围等 —— 契约里没用到；
/// 遇到不认识的 `$ref` 会直接报错，而不是悄悄放行。
library;

class SchemaViolation {
  SchemaViolation(this.path, this.message);

  /// JSON 指针风格的位置（`$.application.appName`）。
  final String path;
  final String message;

  @override
  String toString() => '$path: $message';
}

/// 校验 [instance] 是否满足 [schema]；返回全部违规项（空 = 通过）。
List<SchemaViolation> validateJsonSchema(
  Object? instance,
  Map<String, dynamic> schema,
) {
  final out = <SchemaViolation>[];
  _validate(instance, schema, r'$', schema, out);
  return out;
}

void _validate(
  Object? value,
  Map<String, dynamic> schema,
  String path,
  Map<String, dynamic> root,
  List<SchemaViolation> out,
) {
  // $ref 只支持本文件内的 $defs。
  final ref = schema[r'$ref'];
  if (ref is String) {
    if (!ref.startsWith('#/\$defs/')) {
      out.add(SchemaViolation(path, '不支持的 \$ref：$ref'));
      return;
    }
    final name = ref.substring('#/\$defs/'.length);
    final target = (root[r'$defs'] as Map?)?[name];
    if (target is! Map<String, dynamic>) {
      out.add(SchemaViolation(path, '\$ref 指向不存在的定义：$name'));
      return;
    }
    _validate(value, target, path, root, out);
    return;
  }

  final type = schema['type'];
  if (type != null && !_matchesType(value, type)) {
    out.add(SchemaViolation(path, '类型应为 $type，实际是 ${_typeName(value)}'));
    return;
  }

  if (schema.containsKey('const') && value != schema['const']) {
    out.add(SchemaViolation(path, '应为常量 ${schema['const']}，实际 $value'));
  }
  final allowed = schema['enum'];
  if (allowed is List && !allowed.contains(value)) {
    out.add(SchemaViolation(path, '不在枚举 ${allowed.join('|')} 内：$value'));
  }

  if (value is Map) {
    final props = schema['properties'];
    final requiredKeys = schema['required'];
    if (requiredKeys is List) {
      for (final key in requiredKeys) {
        if (!value.containsKey(key)) {
          out.add(SchemaViolation(path, '缺少 required 键 $key'));
        }
      }
    }
    final extraAllowed = schema['additionalProperties'];
    if (props is Map) {
      for (final entry in value.entries) {
        final key = entry.key as String;
        final sub = props[key];
        if (sub is Map<String, dynamic>) {
          _validate(entry.value, sub, '$path.$key', root, out);
        } else if (extraAllowed == false) {
          out.add(SchemaViolation('$path.$key', '不在 properties 里'));
        }
      }
    } else if (extraAllowed == false && value.isNotEmpty) {
      out.add(SchemaViolation(path, 'additionalProperties=false 但含有键'));
    }
  } else if (value is List) {
    final items = schema['items'];
    if (items is Map<String, dynamic>) {
      for (var i = 0; i < value.length; i++) {
        _validate(value[i], items, '$path[$i]', root, out);
      }
    }
  }
}

bool _matchesType(Object? value, Object type) {
  final names = type is List ? type.cast<Object?>() : [type];
  for (final name in names) {
    switch (name) {
      case 'object':
        if (value is Map) return true;
      case 'array':
        if (value is List) return true;
      case 'string':
        if (value is String) return true;
      case 'integer':
        if (value is int) return true;
      case 'number':
        if (value is num) return true;
      case 'boolean':
        if (value is bool) return true;
      case 'null':
        if (value == null) return true;
    }
  }
  return false;
}

String _typeName(Object? value) => switch (value) {
      null => 'null',
      Map() => 'object',
      List() => 'array',
      String() => 'string',
      int() => 'integer',
      num() => 'number',
      bool() => 'boolean',
      _ => value.runtimeType.toString(),
    };
