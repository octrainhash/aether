// The small part of node:sqlite that Aether uses, on the SQLite every iPad and iPhone already has. Built into the app and handed to the engine under the name "aether_sql".
#include <sqlite3.h>
#include <node_api.h>
#include <map>
#include <string>
#include <vector>
static std::map<int, sqlite3 *> dbs; static int last = 0;
#define OK(x) if ((x) != napi_ok) return nullptr
static napi_value bad(napi_env e, const char *m) { napi_throw_error(e, nullptr, m ? m : "The database refused"); return nullptr; }
static std::string str(napi_env e, napi_value v) { size_t n = 0; if (napi_get_value_string_utf8(e, v, nullptr, 0, &n) != napi_ok) return ""; std::string s(n + 1, 0); napi_get_value_string_utf8(e, v, &s[0], n + 1, &n); s.resize(n); return s; }
static sqlite3 *db(napi_env e, napi_value v) { int32_t i = 0; napi_get_value_int32(e, v, &i); auto f = dbs.find(i); return f == dbs.end() ? nullptr : f->second; }
static napi_value Open(napi_env e, napi_callback_info in) {
  size_t n = 2; napi_value a[2], r; OK(napi_get_cb_info(e, in, &n, a, nullptr, nullptr)); bool ro = false; if (n > 1) napi_get_value_bool(e, a[1], &ro); sqlite3 *d = nullptr;
  if (sqlite3_open_v2(str(e, a[0]).c_str(), &d, ro ? SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nullptr) != SQLITE_OK) { std::string m = d ? sqlite3_errmsg(d) : "Can't open the database"; if (d) sqlite3_close(d); return bad(e, m.c_str()); }
  sqlite3_busy_timeout(d, 5000); dbs[++last] = d; napi_create_int32(e, last, &r); return r;
}
static napi_value Exec(napi_env e, napi_callback_info in) { size_t n = 2; napi_value a[2], r; OK(napi_get_cb_info(e, in, &n, a, nullptr, nullptr)); sqlite3 *d = db(e, a[0]); if (!d) return bad(e, "The database is closed"); char *m = nullptr; if (sqlite3_exec(d, str(e, a[1]).c_str(), nullptr, nullptr, &m) != SQLITE_OK) { std::string s = m ? m : "error"; sqlite3_free(m); return bad(e, s.c_str()); } napi_get_undefined(e, &r); return r; }
static bool bind(napi_env e, sqlite3_stmt *s, int i, napi_value v) {
  napi_valuetype t; napi_typeof(e, v, &t); if (t == napi_undefined || t == napi_null) return sqlite3_bind_null(s, i) == SQLITE_OK; if (t == napi_boolean) { bool b; napi_get_value_bool(e, v, &b); return sqlite3_bind_int(s, i, b) == SQLITE_OK; }
  if (t == napi_number) { double x; napi_get_value_double(e, v, &x); int64_t k = (int64_t)x; return ((double)k == x && x > -9e15 && x < 9e15 ? sqlite3_bind_int64(s, i, k) : sqlite3_bind_double(s, i, x)) == SQLITE_OK; }
  if (t == napi_bigint) { int64_t k; bool l; napi_get_value_bigint_int64(e, v, &k, &l); return sqlite3_bind_int64(s, i, k) == SQLITE_OK; }
  if (t == napi_string) { std::string x = str(e, v); return sqlite3_bind_text(s, i, x.data(), (int)x.size(), SQLITE_TRANSIENT) == SQLITE_OK; }
  bool b = false; void *p = nullptr; size_t z = 0; napi_is_buffer(e, v, &b); if (b) { napi_get_buffer_info(e, v, &p, &z); return sqlite3_bind_blob(s, i, z ? p : "", (int)z, SQLITE_TRANSIENT) == SQLITE_OK; }
  napi_is_typedarray(e, v, &b); if (b) { napi_typedarray_type y; napi_value ab; size_t o; napi_get_typedarray_info(e, v, &y, &z, &p, &ab, &o); return sqlite3_bind_blob(s, i, z ? p : "", (int)z, SQLITE_TRANSIENT) == SQLITE_OK; } return false;
}
/* run(db, sql, list of values or one object of named ones, how many rows at most; below zero means all) gives { rows, changes, last } */
static napi_value Run(napi_env e, napi_callback_info in) {
  size_t n = 4; napi_value a[4], out, rows, v; OK(napi_get_cb_info(e, in, &n, a, nullptr, nullptr)); sqlite3 *d = db(e, a[0]); if (!d) return bad(e, "The database is closed"); std::string q = str(e, a[1]); int32_t most = -1; if (n > 3) napi_get_value_int32(e, a[3], &most); sqlite3_stmt *s = nullptr;
  if (sqlite3_prepare_v2(d, q.c_str(), (int)q.size(), &s, nullptr) != SQLITE_OK) return bad(e, sqlite3_errmsg(d)); bool list = false; napi_is_array(e, a[2], &list);
  if (list) { uint32_t k = 0; napi_get_array_length(e, a[2], &k); for (uint32_t i = 0; i < k; i++) { napi_get_element(e, a[2], i, &v); if (!bind(e, s, i + 1, v)) { std::string m = sqlite3_errmsg(d); sqlite3_finalize(s); return bad(e, m.c_str()); } } }
  else for (int i = 1; i <= sqlite3_bind_parameter_count(s); i++) { const char *name = sqlite3_bind_parameter_name(s, i); if (!name) continue; bool has = false; napi_has_named_property(e, a[2], name, &has); if (!has) { napi_has_named_property(e, a[2], name + 1, &has); if (has) name++; } if (has) { napi_get_named_property(e, a[2], name, &v); bind(e, s, i, v); } }
  napi_create_array(e, &rows); uint32_t c = 0; int w = sqlite3_column_count(s), r; std::vector<napi_value> keys(w); for (int i = 0; i < w; i++) napi_create_string_utf8(e, sqlite3_column_name(s, i), NAPI_AUTO_LENGTH, &keys[i]);
  while ((r = sqlite3_step(s)) == SQLITE_ROW) {
    if (most >= 0 && (int32_t)c >= most) break; napi_handle_scope h; napi_open_handle_scope(e, &h); napi_value o; napi_create_object(e, &o); for (int i = 0; i < w; i++) { switch (sqlite3_column_type(s, i)) { case SQLITE_INTEGER: napi_create_double(e, (double)sqlite3_column_int64(s, i), &v); break; case SQLITE_FLOAT: napi_create_double(e, sqlite3_column_double(s, i), &v); break; case SQLITE_TEXT: napi_create_string_utf8(e, (const char *)sqlite3_column_text(s, i), sqlite3_column_bytes(s, i), &v); break; case SQLITE_BLOB: { void *p; napi_create_buffer_copy(e, sqlite3_column_bytes(s, i), sqlite3_column_blob(s, i), &p, &v); break; } default: napi_get_null(e, &v); } napi_set_property(e, o, keys[i], v); }
    napi_set_element(e, rows, c++, o); napi_close_handle_scope(e, h);
  }
  if (r != SQLITE_ROW && r != SQLITE_DONE) { std::string m = sqlite3_errmsg(d); sqlite3_finalize(s); return bad(e, m.c_str()); } sqlite3_finalize(s); napi_create_object(e, &out); napi_set_named_property(e, out, "rows", rows); napi_create_int32(e, sqlite3_changes(d), &v); napi_set_named_property(e, out, "changes", v); napi_create_double(e, (double)sqlite3_last_insert_rowid(d), &v); napi_set_named_property(e, out, "last", v); return out;
}
static napi_value Close(napi_env e, napi_callback_info in) { size_t n = 1; napi_value a[1], r; OK(napi_get_cb_info(e, in, &n, a, nullptr, nullptr)); int32_t i = 0; napi_get_value_int32(e, a[0], &i); auto f = dbs.find(i); if (f != dbs.end()) { sqlite3_close_v2(f->second); dbs.erase(f); } napi_get_undefined(e, &r); return r; }
static napi_value Init(napi_env e, napi_value x) { struct { const char *n; napi_callback f; } l[] = {{"open", Open}, {"exec", Exec}, {"run", Run}, {"close", Close}}; for (auto &i : l) { napi_value f; napi_create_function(e, i.n, NAPI_AUTO_LENGTH, i.f, nullptr, &f); napi_set_named_property(e, x, i.n, f); } return x; }
static napi_module mod = {1, 0, "sql.cpp", Init, "aether_sql", nullptr, {nullptr}};
extern "C" void aether_sql_register(void) { napi_module_register(&mod); }
#ifdef AETHER_TEST
NAPI_MODULE_INIT() { return Init(env, exports); }
#endif
