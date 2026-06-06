import 'dart:async';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class FakeSupabase extends Fake implements SupabaseClient {
  final List<Map<String, dynamic>> rooms = [];
  final List<Map<String, dynamic>> participants = [];

  @override
  SupabaseQueryBuilder from(String table) {
    return FakeQueryBuilder(table, this);
  }
}

class FakeQueryBuilder extends Fake implements SupabaseQueryBuilder {
  final String table;
  final FakeSupabase db;
  FakeQueryBuilder(this.table, this.db);

  @override
  PostgrestFilterBuilder<List<Map<String, dynamic>>> select([String columns = '*']) {
    final list = table == 'rooms' ? db.rooms : db.participants;
    return FakeFilterBuilder<List<Map<String, dynamic>>>(list.map((e) => Map<String,dynamic>.from(e)).toList());
  }

  @override
  PostgrestFilterBuilder<List<Map<String, dynamic>>> insert(Object values, {bool defaultToNull = true}) {
    final data = Map<String, dynamic>.from(values as Map);
    if (table == 'rooms') {
      if (db.rooms.any((r) => r['room_code'] == data['room_code'])) {
        throw const PostgrestException(message: 'Unique violation', code: '23505');
      }
      data['created_at'] ??= DateTime.now().toUtc().toIso8601String();
      db.rooms.add(data);
    } else {
      data['is_kicked'] ??= false;
      db.participants.add(data);
    }
    return FakeFilterBuilder<List<Map<String, dynamic>>>([data]);
  }

  @override
  PostgrestFilterBuilder<List<Map<String, dynamic>>> update(Map values) {
    final list = table == 'rooms' ? db.rooms : db.participants;
    return FakeUpdateBuilder(list, Map<String, dynamic>.from(values));
  }

  @override
  PostgrestFilterBuilder<List<Map<String, dynamic>>> delete() {
    final list = table == 'rooms' ? db.rooms : db.participants;
    return FakeDeleteBuilder(list);
  }

  @override
  PostgrestFilterBuilder<List<Map<String, dynamic>>> upsert(Object values, {bool defaultToNull = true, String? onConflict, bool ignoreDuplicates = false}) {
    final data = Map<String, dynamic>.from(values as Map);
    if (table == 'participants') {
      data['is_kicked'] ??= false;
    }
    final list = table == 'rooms' ? db.rooms : db.participants;
    
    final idx = list.indexWhere((e) => e['room_code'] == data['room_code'] && e['participant_id'] == data['participant_id']);
    if (idx >= 0) {
      list[idx] = {...list[idx], ...data};
    } else {
      list.add(data);
    }
    return FakeFilterBuilder<List<Map<String, dynamic>>>([list.last]);
  }
}

class FakeFilterBuilder<T> extends Fake implements PostgrestFilterBuilder<T> {
  List<Map<String, dynamic>> results;
  FakeFilterBuilder(this.results);

  @override
  PostgrestTransformBuilder<List<Map<String, dynamic>>> select([String columns = '*']) {
    return this as PostgrestTransformBuilder<List<Map<String, dynamic>>>;
  }

  @override
  PostgrestFilterBuilder<T> eq(String column, Object value) {
    results = results.where((e) => e[column] == value).toList();
    return this;
  }

  @override
  PostgrestTransformBuilder<Map<String, dynamic>> single() {
    return FakeSingleTransformBuilder(results.single);
  }

  @override
  PostgrestTransformBuilder<Map<String, dynamic>?> maybeSingle() {
    return FakeMaybeSingleTransformBuilder(results.isEmpty ? null : results.first);
  }

  @override
  Future<U> then<U>(FutureOr<U> Function(T value) onValue, {Function? onError}) {
    return Future.value(results as T).then(onValue, onError: onError);
  }
  
  @override
  Future<T> catchError(Function onError, {bool Function(Object error)? test}) {
    return Future.value(results as T).catchError(onError, test: test);
  }

  @override
  Future<T> timeout(Duration timeLimit, {FutureOr<T> Function()? onTimeout}) {
    return Future.value(results as T).timeout(timeLimit, onTimeout: onTimeout);
  }

  @override
  Future<T> whenComplete(FutureOr<void> Function() action) {
    return Future.value(results as T).whenComplete(action);
  }
}

class FakeSingleTransformBuilder extends Fake implements PostgrestTransformBuilder<Map<String, dynamic>> {
  final Map<String, dynamic> result;
  FakeSingleTransformBuilder(this.result);

  @override
  Future<U> then<U>(FutureOr<U> Function(Map<String, dynamic> value) onValue, {Function? onError}) {
    return Future.value(result).then(onValue, onError: onError);
  }
}

class FakeMaybeSingleTransformBuilder extends Fake implements PostgrestTransformBuilder<Map<String, dynamic>?> {
  final Map<String, dynamic>? result;
  FakeMaybeSingleTransformBuilder(this.result);

  @override
  Future<U> then<U>(FutureOr<U> Function(Map<String, dynamic>? value) onValue, {Function? onError}) {
    return Future.value(result).then(onValue, onError: onError);
  }
}

class FakeUpdateBuilder extends FakeFilterBuilder<List<Map<String, dynamic>>> {
  final List<Map<String, dynamic>> sourceList;
  final Map<String, dynamic> updateValues;

  FakeUpdateBuilder(this.sourceList, this.updateValues) : super(sourceList);

  @override
  PostgrestFilterBuilder<List<Map<String, dynamic>>> eq(String column, Object value) {
    for (var e in sourceList) {
      if (e[column] == value) {
        updateValues.forEach((k, v) => e[k] = v);
      }
    }
    return FakeFilterBuilder<List<Map<String, dynamic>>>(sourceList.where((e) => e[column] == value).toList());
  }
}

class FakeDeleteBuilder extends FakeFilterBuilder<List<Map<String, dynamic>>> {
  final List<Map<String, dynamic>> sourceList;

  FakeDeleteBuilder(this.sourceList) : super(sourceList);

  @override
  PostgrestFilterBuilder<List<Map<String, dynamic>>> eq(String column, Object value) {
    sourceList.removeWhere((e) => e[column] == value);
    return FakeFilterBuilder<List<Map<String, dynamic>>>([]);
  }
}
