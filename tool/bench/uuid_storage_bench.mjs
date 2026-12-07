// Storage cost of the row identity: TEXT uuid (schema v13 today) vs BLOB(16)
// vs an (origin, seq) integer pair. Synthetic tables shaped like Souqi's
// invoices / invoice_items (same column counts and index set), 50,000 sales
// of 3 lines each, one change-log line per row.
//
// The numbers of docs/sync-design.md §14 (why schema 14 stores a row's id
// as a 16-byte BLOB) come from this script.
//
//   node tool/bench/uuid_storage_bench.mjs <an empty folder OUTSIDE the repo>
//
// Needs Node 22.5+ (node:sqlite). It creates its databases in <dir> — a few
// hundred MB — and deletes nothing else. It never opens the app's database.
import { DatabaseSync } from 'node:sqlite';
import { deflateSync } from 'node:zlib';
import { readFileSync, rmSync, statSync, mkdirSync } from 'node:fs';
import { join } from 'node:path';
import { randomBytes } from 'node:crypto';

const dir = process.argv[2];
mkdirSync(dir, { recursive: true });
const SALES = 50000;
const LINES = 3;

const uuidTextSql =
  "(lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || " +
  "substr(lower(hex(randomblob(2))), 2) || '-' || " +
  "substr('89ab', 1 + (random() & 3), 1) || " +
  "substr(lower(hex(randomblob(2))), 2) || '-' || lower(hex(randomblob(6))))";

const deviceText = '3f2b8c1e-9a4d-4e7b-8c21-5d6f7a8b9c0d';

// identity columns, their values on insert, the unique index, the log table
const variants = {
  none: { cols: '', vals: '', index: null, log: null },
  text: {
    cols: ', uuid TEXT, device_id TEXT, row_version INTEGER, updated_at INTEGER, created_by_user_id INTEGER, updated_by_user_id INTEGER',
    vals: `, ${uuidTextSql}, '${deviceText}', 1, 1765000000000, NULL, NULL`,
    index: (t) => `CREATE UNIQUE INDEX idx_${t}_uuid ON ${t}(uuid)`,
    log: {
      ddl: `CREATE TABLE change_log (seq INTEGER PRIMARY KEY AUTOINCREMENT, table_name TEXT NOT NULL, row_uuid TEXT NOT NULL, op TEXT NOT NULL, at INTEGER NOT NULL, device_id TEXT)`,
      ins: (t) => `INSERT INTO change_log (table_name, row_uuid, op, at, device_id) SELECT '${t}', uuid, 'I', 1765000000000, '${deviceText}' FROM ${t} WHERE id = ?`,
    },
    tomb: `CREATE TABLE deleted_rows (table_name TEXT NOT NULL, row_uuid TEXT NOT NULL, row_version INTEGER NOT NULL, deleted_at INTEGER NOT NULL, device_id TEXT, deleted_by_user_id INTEGER, PRIMARY KEY (table_name, row_uuid))`,
    tombIns: `INSERT INTO deleted_rows SELECT 'invoices', uuid, 2, 1765000000000, '${deviceText}', NULL FROM invoices`,
    lookup: 'SELECT id FROM invoice_items WHERE uuid = ?',
    key: (db) => db.prepare('SELECT uuid FROM invoice_items ORDER BY id').all().map((r) => r.uuid),
  },
  blob: {
    cols: ', uuid BLOB, device_no INTEGER, row_version INTEGER, updated_at INTEGER, created_by_user_id INTEGER, updated_by_user_id INTEGER',
    vals: `, randomblob(16), 1, 1, 1765000000000, NULL, NULL`,
    index: (t) => `CREATE UNIQUE INDEX idx_${t}_uuid ON ${t}(uuid)`,
    log: {
      ddl: `CREATE TABLE change_log (seq INTEGER PRIMARY KEY AUTOINCREMENT, tbl INTEGER NOT NULL, row_uuid BLOB NOT NULL, op INTEGER NOT NULL, at INTEGER NOT NULL, device_no INTEGER, cols INTEGER)`,
      ins: (t) => `INSERT INTO change_log (tbl, row_uuid, op, at, device_no, cols) SELECT ${t === 'invoices' ? 17 : 18}, uuid, 1, 1765000000000, 1, NULL FROM ${t} WHERE id = ?`,
    },
    tomb: `CREATE TABLE deleted_rows (tbl INTEGER NOT NULL, row_uuid BLOB NOT NULL, row_version INTEGER NOT NULL, deleted_at INTEGER NOT NULL, device_no INTEGER, deleted_by_user_id INTEGER, PRIMARY KEY (tbl, row_uuid)) WITHOUT ROWID`,
    tombIns: `INSERT INTO deleted_rows SELECT 17, uuid, 2, 1765000000000, 1, NULL FROM invoices`,
    lookup: 'SELECT id FROM invoice_items WHERE uuid = ?',
    key: (db) => db.prepare('SELECT uuid FROM invoice_items ORDER BY id').all().map((r) => r.uuid),
  },
  blobt: {
    cols: ', uuid BLOB, device_no INTEGER, row_version INTEGER, updated_at INTEGER, created_by_user_id INTEGER, updated_by_user_id INTEGER',
    vals: `, (CAST(char(((1765000000000 + ?)>>35)&127,((1765000000000 + ?)>>28)&127,((1765000000000 + ?)>>21)&127,((1765000000000 + ?)>>14)&127,((1765000000000 + ?)>>7)&127,(1765000000000 + ?)&127) AS BLOB) || randomblob(10)), 1, 1, 1765000000000, NULL, NULL`,
    timeArgs: 6,
    index: (t) => `CREATE UNIQUE INDEX idx_${t}_uuid ON ${t}(uuid)`,
    log: {
      ddl: `CREATE TABLE change_log (seq INTEGER PRIMARY KEY AUTOINCREMENT, tbl INTEGER NOT NULL, row_uuid BLOB NOT NULL, op INTEGER NOT NULL, at INTEGER NOT NULL, device_no INTEGER, cols INTEGER)`,
      ins: (t) => `INSERT INTO change_log (tbl, row_uuid, op, at, device_no, cols) SELECT ${t === 'invoices' ? 17 : 18}, uuid, 1, 1765000000000, 1, NULL FROM ${t} WHERE id = ?`,
    },
    tomb: `CREATE TABLE deleted_rows (tbl INTEGER NOT NULL, row_uuid BLOB NOT NULL, row_version INTEGER NOT NULL, deleted_at INTEGER NOT NULL, device_no INTEGER, deleted_by_user_id INTEGER, PRIMARY KEY (tbl, row_uuid)) WITHOUT ROWID`,
    tombIns: `INSERT INTO deleted_rows SELECT 17, uuid, 2, 1765000000000, 1, NULL FROM invoices`,
    lookup: 'SELECT id FROM invoice_items WHERE uuid = ?',
    key: (db) => db.prepare('SELECT uuid FROM invoice_items ORDER BY id').all().map((r) => r.uuid),
  },
  pair: {
    cols: ', origin INTEGER, oseq INTEGER, device_no INTEGER, row_version INTEGER, updated_at INTEGER, created_by_user_id INTEGER, updated_by_user_id INTEGER',
    vals: null, // per table, below
    index: (t) => `CREATE UNIQUE INDEX idx_${t}_uuid ON ${t}(origin, oseq)`,
    log: {
      ddl: `CREATE TABLE change_log (seq INTEGER PRIMARY KEY AUTOINCREMENT, tbl INTEGER NOT NULL, origin INTEGER NOT NULL, oseq INTEGER NOT NULL, op INTEGER NOT NULL, at INTEGER NOT NULL, device_no INTEGER, cols INTEGER)`,
      ins: (t) => `INSERT INTO change_log (tbl, origin, oseq, op, at, device_no, cols) SELECT ${t === 'invoices' ? 17 : 18}, origin, oseq, 1, 1765000000000, 1, NULL FROM ${t} WHERE id = ?`,
    },
    tomb: `CREATE TABLE deleted_rows (tbl INTEGER NOT NULL, origin INTEGER NOT NULL, oseq INTEGER NOT NULL, row_version INTEGER NOT NULL, deleted_at INTEGER NOT NULL, device_no INTEGER, deleted_by_user_id INTEGER, PRIMARY KEY (tbl, origin, oseq)) WITHOUT ROWID`,
    tombIns: `INSERT INTO deleted_rows SELECT 17, origin, oseq, 2, 1765000000000, 1, NULL FROM invoices`,
    lookup: 'SELECT id FROM invoice_items WHERE origin = 1 AND oseq = ?',
    key: (db) => db.prepare('SELECT oseq FROM invoice_items ORDER BY id').all().map((r) => r.oseq),
  },
};

const names = ['سكر أبيض', 'رز مصري', 'زيت دوار الشمس 1 لتر', 'شاي أسود', 'باقة إنترنت 100 غيغا', 'معكرونة', 'حليب مجفف', 'قهوة مطحونة'];

function build(name) {
  const v = variants[name];
  const file = join(dir, `${name}.db`);
  for (const s of ['', '-journal', '-wal', '-shm']) rmSync(file + s, { force: true });
  const db = new DatabaseSync(file);
  db.exec('PRAGMA page_size = 4096; PRAGMA journal_mode = DELETE; PRAGMA synchronous = OFF; PRAGMA foreign_keys = ON;');
  // The column set of the real `invoices` (v13), types only.
  db.exec(`CREATE TABLE invoices (
    id INTEGER PRIMARY KEY AUTOINCREMENT, invoice_no INTEGER NOT NULL UNIQUE, created_at INTEGER NOT NULL,
    currency_code TEXT NOT NULL, base_currency_code TEXT NOT NULL, rate_num INTEGER NOT NULL, rate_den INTEGER NOT NULL,
    subtotal_minor INTEGER NOT NULL, discount_type TEXT, discount_value INTEGER, discount_minor INTEGER NOT NULL DEFAULT 0,
    total_minor INTEGER NOT NULL, total_base_minor INTEGER NOT NULL,
    extra1_currency_code TEXT, extra1_rate_num INTEGER, extra1_rate_den INTEGER, extra1_total_minor INTEGER,
    extra2_currency_code TEXT, extra2_rate_num INTEGER, extra2_rate_den INTEGER, extra2_total_minor INTEGER,
    customer_id INTEGER, customer_name TEXT, customer_phone TEXT, account_id INTEGER, account_number TEXT, account_provider TEXT, note TEXT,
    customer_name_norm TEXT, customer_phone_norm TEXT, account_number_norm TEXT,
    paid_minor INTEGER, credit_used_minor INTEGER, prev_balance_base_minor INTEGER, new_balance_base_minor INTEGER,
    voided_at INTEGER, void_reason TEXT, renewal_prev_stored INTEGER NOT NULL DEFAULT 0, prev_last_renewal_at INTEGER, prev_next_due_at INTEGER, renewal_undone INTEGER NOT NULL DEFAULT 0,
    price_level_id INTEGER, price_level_name TEXT, customer_address TEXT,
    tax_mode TEXT, tax_minor INTEGER NOT NULL DEFAULT 0, tax_base_minor INTEGER NOT NULL DEFAULT 0, tax_breakdown TEXT,
    cashier_name TEXT, voided_by_user_id INTEGER, shift_id INTEGER, void_shift_id INTEGER, series_prefix TEXT, series_no INTEGER
    ${v.cols})`);
  db.exec(`CREATE TABLE invoice_items (
    id INTEGER PRIMARY KEY AUTOINCREMENT, invoice_id INTEGER NOT NULL REFERENCES invoices(id) ON DELETE CASCADE, product_id INTEGER, sort_order INTEGER NOT NULL DEFAULT 0,
    product_name TEXT NOT NULL, product_code TEXT, kind TEXT NOT NULL, unit_name TEXT, qty_thousandths INTEGER NOT NULL,
    orig_unit_price_minor INTEGER NOT NULL, orig_currency_code TEXT NOT NULL, orig_rate_num INTEGER NOT NULL, orig_rate_den INTEGER NOT NULL,
    unit_price_minor INTEGER NOT NULL, line_total_minor INTEGER NOT NULL, product_name_norm TEXT NOT NULL DEFAULT '',
    price_source TEXT, package_id INTEGER, package_factor_thousandths INTEGER, base_qty_thousandths INTEGER, base_unit_name TEXT,
    tax_rate_bp INTEGER, cost_unit_minor INTEGER, cost_currency_code TEXT, cost_rate_num INTEGER, cost_rate_den INTEGER, cost_basis TEXT, cost_base_minor INTEGER, net_base_minor INTEGER,
    created_at INTEGER
    ${v.cols})`);
  db.exec(`CREATE INDEX idx_invoices_created ON invoices(created_at);
    CREATE INDEX idx_invoices_customer ON invoices(customer_id) WHERE customer_id IS NOT NULL;
    CREATE INDEX idx_items_invoice ON invoice_items(invoice_id);
    CREATE INDEX idx_items_product ON invoice_items(product_id) WHERE product_id IS NOT NULL;
    CREATE INDEX idx_items_name_norm ON invoice_items(product_name_norm);`);
  if (v.index) { db.exec(v.index('invoices')); db.exec(v.index('invoice_items')); }
  if (v.log) db.exec(v.log.ddl);

  const invVals = name === 'pair' ? ', 1, ?, 1, 1, 1765000000000, NULL, NULL' : v.vals;
  const pairExtra = name === 'pair'; const tArgs = v.timeArgs || 0; const tv = (n) => Array(tArgs).fill(n);
  const insInv = db.prepare(`INSERT INTO invoices (invoice_no, created_at, currency_code, base_currency_code, rate_num, rate_den, subtotal_minor, total_minor, total_base_minor, paid_minor, series_no
    ${v.cols ? ', ' + v.cols.split(',').slice(1).map((c) => c.trim().split(' ')[0]).join(', ') : ''})
    VALUES (?, ?, 'SYP', 'SYP', 1, 1, ?, ?, ?, ?, ?${invVals})`);
  const insItem = db.prepare(`INSERT INTO invoice_items (invoice_id, product_id, sort_order, product_name, kind, unit_name, qty_thousandths, orig_unit_price_minor, orig_currency_code, orig_rate_num, orig_rate_den, unit_price_minor, line_total_minor, product_name_norm, price_source, cost_unit_minor, cost_currency_code, cost_rate_num, cost_rate_den, cost_basis, cost_base_minor, net_base_minor, created_at
    ${v.cols ? ', ' + v.cols.split(',').slice(1).map((c) => c.trim().split(' ')[0]).join(', ') : ''})
    VALUES (?, ?, ?, ?, 'GOODS', 'كغ', 1000, ?, 'SYP', 1, 1, ?, ?, ?, 'LEVEL', ?, 'SYP', 1, 1, 'UNIT', ?, ?, ?${invVals})`);
  const logInv = v.log ? db.prepare(v.log.ins('invoices')) : null;
  const logItem = v.log ? db.prepare(v.log.ins('invoice_items')) : null;

  const t0 = performance.now();
  let itemId = 0;
  for (let i = 1; i <= SALES; i++) {
    if (i % 1000 === 1) db.exec('BEGIN');
    const at = 1733000000000 + i * 600000;
    const total = 15000 + (i % 37) * 500;
    const a = [i, at, total, total, total, total, i];
    if (pairExtra) a.push(i); a.push(...tv(i * 600000));
    const r = insInv.run(...a);
    if (logInv) logInv.run(r.lastInsertRowid);
    for (let l = 0; l < LINES; l++) {
      itemId++;
      const n = names[(i + l) % names.length];
      const price = 5000 + ((i + l) % 13) * 250;
      const b = [i, 1 + ((i + l) % 400), l, n, price, price, price, n, price - 300, price - 300, price, at];
      if (pairExtra) b.push(itemId); b.push(...tv(i * 600000 + l));
      const ri = insItem.run(...b);
      if (logItem) logItem.run(ri.lastInsertRowid);
    }
    if (i % 1000 === 0) db.exec('COMMIT');
  }
  const insertMs = performance.now() - t0;
  const size = () => db.prepare('PRAGMA page_count').get().page_count * 4096;
  const afterInsert = size();

  // random lookups by identity (what applying a pulled row does)
  let lookupMs = null;
  if (v.lookup) {
    const keys = v.key(db);
    const q = db.prepare(v.lookup);
    const N = 100000;
    let seed = 12345;
    const t1 = performance.now();
    for (let k = 0; k < N; k++) {
      seed = (seed * 1103515245 + 12345) & 0x7fffffff;
      q.get(keys[seed % keys.length]);
    }
    lookupMs = performance.now() - t1;
  }

  // size of the pieces
  let parts = {};
  try {
    for (const r of db.prepare("SELECT name, SUM(pgsize) AS b FROM dbstat GROUP BY name").all()) parts[r.name] = r.b;
  } catch (e) { parts = null; }

  // tombstones of every invoice (what "delete 50,000 old invoices" leaves)
  let tombBytes = null;
  if (v.tomb) {
    db.exec(v.tomb);
    const before = size();
    db.exec(v.tombIns);
    tombBytes = size() - before;
  }
  db.close();
  const raw = readFileSync(file);
  const zipped = deflateSync(raw, { level: 6 }).length;
  return { name, bytes: afterInsert, perSale: afterInsert / SALES, insertMs, lookupMs, parts, tombBytes, file: statSync(file).size, zipped };
}

const results = [];
for (const name of Object.keys(variants)) results.push(build(name));
const base = results[0];
console.log(`sales=${SALES}, lines per sale=${LINES}, rows=${SALES * (1 + LINES)}`);
for (const r of results) {
  console.log(`\n[${r.name}] file ${(r.bytes / 1048576).toFixed(1)} MB  bytes/sale ${r.perSale.toFixed(0)}  overhead/sale ${(r.perSale - base.perSale).toFixed(0)}  overhead/row ${((r.bytes - base.bytes) / (SALES * (1 + LINES))).toFixed(0)}`);
  console.log(`  insert ${r.insertMs.toFixed(0)} ms  100k lookups ${r.lookupMs == null ? '-' : r.lookupMs.toFixed(0) + ' ms'}  50k tombstones ${r.tombBytes == null ? '-' : (r.tombBytes / 1048576).toFixed(2) + ' MB'}  deflated file ${(r.zipped / 1048576).toFixed(1)} MB`);
  if (r.parts) {
    const pick = ['invoices', 'invoice_items', 'idx_invoices_uuid', 'idx_invoice_items_uuid', 'change_log'];
    console.log('  ' + pick.filter((p) => r.parts[p]).map((p) => `${p} ${(r.parts[p] / 1048576).toFixed(2)} MB`).join(' | '));
  }
}
