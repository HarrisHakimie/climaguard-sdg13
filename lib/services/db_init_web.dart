// Web only: sqflite has no web support by itself, so the browser uses
// SQLite compiled to WebAssembly (sqflite_common_ffi_web). The data is kept
// in the browser's own storage (IndexedDB), so it survives a page refresh.
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

Future<void> initDatabaseFactory() async {
  databaseFactory = databaseFactoryFfiWeb;
}
