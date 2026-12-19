package com.souqi.souqi

import android.database.Cursor
import android.database.sqlite.SQLiteDatabase

/**
 * Statements on a database file NOBODY ELSE HAS OPEN: the copy the
 * automatic backup is made from, and the backup's own new file
 * (lib/data/backup/database_snapshot.dart).
 *
 * Here, and not through sqflite, for the same reason as [DatabaseCheck]:
 * sqflite runs every database of the app on ONE thread, and a statement that
 * copies a year of invoices there makes a sale wait until it is done. This
 * runs on the channel's own thread.
 */
object DatabaseScript {
    /**
     * Opens [path] (and creates it when it is not there), runs [steps] in
     * order and closes it. A step is `sql`, `args` and `read`; the answer
     * holds the rows of every step that reads. The first failure ends it: a
     * transaction that is open then is rolled back by the close.
     *
     * The corruption handler does nothing: Android's own deletes the file.
     */
    fun run(path: String, steps: List<Map<String, Any?>>): List<List<Map<String, Any?>>> {
        val db = SQLiteDatabase.openDatabase(
            path,
            null,
            SQLiteDatabase.OPEN_READWRITE or
                SQLiteDatabase.CREATE_IF_NECESSARY or
                SQLiteDatabase.NO_LOCALIZED_COLLATORS,
            { },
        )
        try {
            val answers = mutableListOf<List<Map<String, Any?>>>()
            for (step in steps) {
                val sql = step["sql"] as String
                val args = (step["args"] as? List<*>).orEmpty()
                if (step["read"] == true) {
                    val texts = args.map { it?.toString() ?: "" }.toTypedArray()
                    db.rawQuery(sql, texts).use { answers.add(rows(it)) }
                } else if (args.isEmpty()) {
                    db.execSQL(sql)
                } else {
                    db.execSQL(sql, args.toTypedArray())
                }
            }
            return answers
        } finally {
            db.close()
        }
    }

    private fun rows(cursor: Cursor): List<Map<String, Any?>> {
        val out = mutableListOf<Map<String, Any?>>()
        while (cursor.moveToNext()) {
            val row = LinkedHashMap<String, Any?>()
            for (i in 0 until cursor.columnCount) {
                row[cursor.getColumnName(i)] = when (cursor.getType(i)) {
                    Cursor.FIELD_TYPE_NULL -> null
                    Cursor.FIELD_TYPE_INTEGER -> cursor.getLong(i)
                    Cursor.FIELD_TYPE_FLOAT -> cursor.getDouble(i)
                    Cursor.FIELD_TYPE_BLOB -> cursor.getBlob(i)
                    else -> cursor.getString(i)
                }
            }
            out.add(row)
        }
        return out
    }
}
