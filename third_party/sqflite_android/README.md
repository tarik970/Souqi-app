# sqflite_android 2.4.6, with one change

A copy of [sqflite_android 2.4.6](https://pub.dev/packages/sqflite_android)
(BSD licence, see `LICENSE`), without its example, tests and skills. The app
uses it through `dependency_overrides` in `pubspec.yaml`.

**The change** is in `Database.java`, method `open()`, marked `SOUQI`: the
database is opened with a `DatabaseErrorHandler` that does nothing. Android's
default handler closes a database and **deletes its file** as soon as any
statement reports it corrupt. With the change the statement fails with an
error, the file stays, and the app shows its "data file is damaged" screen
(`lib/data/db/damage_watch.dart`).

To upgrade: copy the new version here, make the same change, set the version
in the comment in `pubspec.yaml`, and run `flutter pub get`.
`test/data/damage_watch_test.dart` fails when the change is missing.
