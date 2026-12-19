package com.souqi.souqi

import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteDatabaseCorruptException

/**
 * The nightly look at the shop's database (app 1.4.6) — at a COPY of it
 * that Dart made and deletes again (lib/data/db/database_health.dart).
 *
 * Here, and not through sqflite, for one reason: sqflite runs every
 * connection of the process on ONE thread. Reading a whole shop on that
 * thread would make a sale saved in the open app wait for it, although the
 * copy is nobody's. This runs on the channel's own thread.
 */
object DatabaseCheck {
    /**
     * What `PRAGMA quick_check` answers for the file at [path]: "ok" alone
     * when every page is sound. Opened read-only, with a corruption handler
     * that does nothing — Android's own would delete the file.
     */
    fun quickCheck(path: String): List<String> {
        try {
            val db = SQLiteDatabase.openDatabase(
                path,
                null,
                SQLiteDatabase.OPEN_READONLY or SQLiteDatabase.NO_LOCALIZED_COLLATORS,
                { },
            )
            try {
                val lines = mutableListOf<String>()
                db.rawQuery("PRAGMA quick_check(3)", null).use { cursor ->
                    while (cursor.moveToNext()) lines.add(cursor.getString(0) ?: "")
                }
                return lines
            } finally {
                db.close()
            }
        } catch (e: SQLiteDatabaseCorruptException) {
            return listOf("malformed: ${e.message ?: "corrupt"}")
        }
    }
}
