import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

/// Initializes sqflite to use the WebAssembly + IndexedDB worker backend on Web.
void initDatabaseFactory() {
  databaseFactory = databaseFactoryFfiWeb;
}
