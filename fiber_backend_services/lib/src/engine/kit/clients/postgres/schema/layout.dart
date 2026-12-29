// Copyright (C) 2026 Fiber
//
// All rights reserved. This script, including its code and logic, is the
// exclusive property of Fiber. Redistribution, reproduction,
// or modification of any part of this script is strictly prohibited
// without prior written permission from Fiber.
//
// Conditions of use:
// - The code may not be copied, duplicated, or used, in whole or in part,
//   for any purpose without explicit authorization.
// - Redistribution of this code, with or without modification, is not
//   permitted unless expressly agreed upon by Fiber.
// - The name "Fiber" and any associated branding, logos, or
//   trademarks may not be used to endorse or promote derived products
//   or services without prior written approval.
//
// Disclaimer:
// THIS SCRIPT AND ITS CODE ARE PROVIDED "AS IS" WITHOUT WARRANTY OF ANY KIND,
// EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE, OR NON-INFRINGEMENT. IN NO EVENT SHALL
// Fiber BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL,
// EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING BUT NOT LIMITED TO LOSS OF USE,
// DATA, PROFITS, OR BUSINESS INTERRUPTION) ARISING OUT OF OR RELATED TO THE USE
// OR INABILITY TO USE THIS SCRIPT, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
//
// Unauthorized copying or reproduction of this script, in whole or in part,
// is a violation of applicable intellectual property laws and will result
// in legal action.

import 'package:fiber_backend_services/src/engine/kit/call/call.dart';
import 'package:fiber_backend_services/src/engine/kit/call/codec.dart';
import 'package:fiber_backend_services/src/engine/kit/clients/postgres/schema/column_schema.dart';
import 'package:fiber_backend_services/src/engine/kit/clients/postgres/schema/foreign_key.dart';
import 'package:fiber_backend_services/src/engine/kit/clients/postgres/schema/index_schema.dart';
import 'package:fiber_backend_services/src/engine/kit/clients/postgres/schema/membership_schema.dart';
import 'package:fiber_backend_services/src/engine/kit/clients/postgres/schema/on_change.dart';
import 'package:fiber_backend_services/src/engine/kit/clients/postgres/schema/policy_schema.dart';
import 'package:fiber_backend_services/src/engine/kit/clients/postgres/schema/soft_cascade.dart';
import 'package:fiber_backend_services/src/engine/kit/clients/postgres/schema/table_schema.dart';
import 'package:fiber_backend_services/src/engine/kit/clients/postgres/schema/type_schema.dart';

/// The operations of `engine_kit::op` the schema calls, `0x12xx`.
abstract final class SchemaOp {
  /// `SCHEMA_TABLE`.
  static const int table = 0x1201;

  /// `SCHEMA_ROW_SECURITY`.
  static const int rowSecurity = 0x1202;

  /// `SCHEMA_OWNER_INDEX`.
  static const int ownerIndex = 0x1203;

  /// `SCHEMA_COLUMN`.
  static const int column = 0x1204;

  /// `SCHEMA_INDEX`.
  static const int index = 0x1205;

  /// `SCHEMA_POLICY`.
  static const int policy = 0x1206;

  /// `SCHEMA_MEMBERSHIP`.
  static const int membership = 0x1207;

  /// `SCHEMA_SOFT_CASCADE`.
  static const int softCascade = 0x1208;

  /// `SCHEMA_ENUM`.
  static const int enumType = 0x1209;

  /// `SCHEMA_COMPOSITE`.
  static const int composite = 0x120A;

  /// `SCHEMA_COMPOSITE_KEY`.
  static const int compositeKey = 0x120B;

  /// `SCHEMA_BOUNDED`.
  static const int bounded = 0x120C;

  /// `SCHEMA_UPKEEP`.
  static const int upkeep = 0x120D;

  /// `SCHEMA_QUOTE`.
  static const int quote = 0x120E;

  /// `SCHEMA_EXPIRY_PURGE`.
  static const int expiryPurge = 0x120F;

  /// `SCHEMA_REFRESH`.
  static const int refresh = 0x1210;
}

/// The answer of the operation [op] of the schema on the arguments [write]
/// writes.
///
/// A name of the description that is not a lower-case identifier is a
/// mistake of the code that declared it, as it was when the statements were
/// written in Dart: the refusal of the kit is thrown as an [ArgumentError]
/// that names it, and any other failure as the [KitFailure] it is.
///
/// ```dart
/// final sql = schemaCall(op: SchemaOp.enumType, write: (arguments) => writeEnum(arguments, mood)).text();
/// ```
KitReader schemaCall({required int op, required void Function(KitWriter arguments) write}) {
  try {
    return kitCall(op: op, write: write);
  } on KitFailure catch (failure) {
    if (failure.kind == KitFailureKind.invalid) {
      throw ArgumentError(failure.message);
    }
    rethrow;
  }
}

/// [name] when it fits the 63 bytes Postgres keeps of a name, or its first
/// 54 characters, `_` and eight hexadecimal digits of a hash of the whole.
///
/// A name built from others, `<table>_<column>` for an index, can pass 63
/// bytes, and Postgres would cut it so that two of them, alike up to the
/// cut, would collide; the hash keeps them apart, the same in every
/// language.
///
/// ```dart
/// boundedName('x' * 64); // 'xxxx...xxxx_36fde000', 63 characters
/// ```
String boundedName(String name) => kitCall(op: SchemaOp.bounded, write: (arguments) => arguments.text(name)).text();

/// Writes [table] as the kit reads a table.
///
/// The layout, and that of each value it holds, is the one the module
/// `engine_kit::clients::postgres::schema::read` describes.
void writeTable({required KitWriter arguments, required TableSchema table}) {
  arguments.text(table.name);
  _list(arguments: arguments, values: table.columns, write: writeColumn);
  _list(arguments: arguments, values: table.enums, write: writeEnum);
  _list(arguments: arguments, values: table.composites, write: writeComposite);
  arguments.optionalText(table.owner);
  _optional(arguments: arguments, value: table.members, write: writeMembership);
  _list(arguments: arguments, values: table.indexes, write: writeIndex);
  _list(arguments: arguments, values: table.policies, write: writePolicy);
  _list(arguments: arguments, values: table.foreignKeys, write: writeCompositeKey);
  arguments.texts(table.checks);
  _list(
    arguments: arguments,
    values: table.exclusions,
    write: (arguments, exclusion) => arguments
      ..texts(exclusion.columns)
      ..text(exclusion.range),
  );
  _optional(
    arguments: arguments,
    value: table.view,
    write: (arguments, view) => arguments
      ..text(view.sql)
      ..u8(view.isMaterialized ? 1 : 0),
  );
  arguments
    ..u8(table.isAudited ? 1 : 0)
    ..optionalText(table.expiry?.column)
    ..optionalText(table.version)
    ..optionalText(table.changedAt)
    ..optionalText(table.deletedAt);
}

/// Writes [column] as the kit reads a column.
///
/// Throws a [TypeError] for a generated column of a typed form without its
/// expression, which the generator of `scribe_cli` always writes as SQL.
void writeColumn(KitWriter arguments, ColumnSchema column) {
  arguments
    ..text(column.name)
    ..text(column.sqlType)
    ..text(column.catalogType);
  for (final isFlag in [
    column.isRequired,
    column.isPrimary,
    column.isUnique,
    column.isIndexed,
    column.isEncrypted,
    column.isSecret,
  ]) {
    arguments.u8(isFlag ? 1 : 0);
  }
  arguments.optionalText(column.defaultSql);
  _optional(
    arguments: arguments,
    value: column.references,
    write: (arguments, reference) {
      arguments
        ..text(reference.table)
        ..text(reference.column);
      _change(arguments: arguments, change: reference.onDelete);
      _change(arguments: arguments, change: reference.onUpdate);
      arguments.optionalText(reference.parentDeletedAt);
    },
  );
  arguments.optionalText(column.check);
  _optional(
    arguments: arguments,
    value: column.generated,
    write: (arguments, generated) => arguments
      ..text(generated.expression!)
      ..u8(generated.isStored ? 1 : 0),
  );
  _optional(
    arguments: arguments,
    value: column.identity,
    write: (arguments, identity) => arguments.u8(identity.isAlways ? 1 : 0),
  );
  arguments.optionalText(column.collation);
  _optional(arguments: arguments, value: column.readers, write: writePolicy);
  arguments.optionalText(column.searchIndex);
}

/// Writes [policy] as the kit reads a policy.
void writePolicy(KitWriter arguments, PolicySchema policy) {
  arguments
    ..u8(policy.isWriting ? 1 : 0)
    ..u8(policy.grantee.index)
    ..optionalText(policy.role)
    ..optionalText(policy.column);
  _optional(
    arguments: arguments,
    value: policy.test,
    write: (arguments, test) => arguments.u8(test.index),
  );
}

/// Writes [membership] as the kit reads a membership.
void writeMembership(KitWriter arguments, MembershipSchema membership) => arguments
  ..text(membership.column)
  ..text(membership.table)
  ..text(membership.group)
  ..text(membership.member)
  ..text(membership.memberType)
  ..optionalText(membership.deletedAt)
  ..optionalText(membership.role)
  ..texts(membership.writers);

/// Writes [index] as the kit reads an index.
void writeIndex(KitWriter arguments, IndexSchema index) {
  _list(
    arguments: arguments,
    values: index.columns,
    write: (arguments, column) => arguments
      ..text(column.name)
      ..u8(column.isDescending ? 1 : 0),
  );
  arguments
    ..u8(index.isUnique ? 1 : 0)
    ..optionalText(index.where);
}

/// Writes [key] as the kit reads a composite key.
void writeCompositeKey(KitWriter arguments, CompositeForeignKey key) {
  arguments
    ..texts(key.columns)
    ..text(key.table)
    ..texts(key.targets);
  _change(arguments: arguments, change: key.onDelete);
  _change(arguments: arguments, change: key.onUpdate);
}

/// Writes [type] as the kit reads an enum.
void writeEnum(KitWriter arguments, EnumSchema type) => arguments
  ..text(type.name)
  ..texts(type.values);

/// Writes [type] as the kit reads a composite.
void writeComposite(KitWriter arguments, CompositeSchema type) {
  arguments.text(type.name);
  _list(
    arguments: arguments,
    values: type.fields,
    write: (arguments, field) => arguments
      ..text(field.name)
      ..text(field.type),
  );
}

/// Writes [cascade] as the kit reads a soft cascade.
void writeSoftCascade(KitWriter arguments, SoftCascade cascade) => arguments
  ..text(cascade.child)
  ..text(cascade.reference)
  ..text(cascade.childDeletedAt)
  ..optionalText(cascade.childChangedAt)
  ..optionalText(cascade.childVersion)
  ..text(cascade.parent)
  ..text(cascade.parentKey)
  ..text(cascade.parentDeletedAt);

/// The soft cascade at the head of [answer], in the layout of
/// [writeSoftCascade].
SoftCascade readSoftCascade(KitReader answer) => SoftCascade(
  child: answer.text(),
  reference: answer.text(),
  childDeletedAt: answer.text(),
  childChangedAt: answer.optionalText(),
  childVersion: answer.optionalText(),
  parent: answer.text(),
  parentKey: answer.text(),
  parentDeletedAt: answer.text(),
);

/// Writes [change] as the kit reads a change of a reference, the index of
/// its case.
void _change({required KitWriter arguments, required OnChange change}) => arguments.u8(change.index);

/// Writes [values] as a list: their count, then each by [write].
void _list<T>({
  required KitWriter arguments,
  required List<T> values,
  required void Function(KitWriter arguments, T value) write,
}) {
  arguments.u32(values.length);
  for (final value in values) {
    write(arguments, value);
  }
}

/// Writes [value] behind its presence marker, by [write] when present.
void _optional<T extends Object>({
  required KitWriter arguments,
  required T? value,
  required void Function(KitWriter arguments, T value) write,
}) {
  arguments.u8(value == null ? 0 : 1);
  if (value != null) write(arguments, value);
}
