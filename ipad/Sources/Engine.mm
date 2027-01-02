#import "Engine.h"
#import <NodeMobile/NodeMobile.h>
#include <node_api.h>
#include <mutex>
#include <string>
#include <vector>
extern "C" void aether_sql_register(void);
// From TorrServerKit. Written out here, since its own headers can't be read from this kind of file
extern "C" NSString *TorrserverkitStartServer(long port, NSString *dataDir);
extern "C" NSString *TorrserverkitStopServer(void);

/* ---- TorrServer, the torrent engine, lives in this app and is switched on and off from the engine ---- */
static std::mutex gate; static std::string now = "off"; static dispatch_queue_t line(void) { static dispatch_queue_t q = dispatch_queue_create("aether.torrents", DISPATCH_QUEUE_SERIAL); return q; }
static void say(const std::string &s) { std::lock_guard<std::mutex> l(gate); now = s; }
static napi_value none(napi_env e) { napi_value r; napi_get_undefined(e, &r); return r; }
static napi_value Start(napi_env e, napi_callback_info in) {
  size_t n = 2; napi_value a[2]; napi_get_cb_info(e, in, &n, a, nullptr, nullptr); int32_t port = 0; napi_get_value_int32(e, a[0], &port); size_t z = 0; napi_get_value_string_utf8(e, a[1], nullptr, 0, &z); std::string d(z + 1, 0); napi_get_value_string_utf8(e, a[1], &d[0], z + 1, &z); d.resize(z); NSString *dir = [NSString stringWithUTF8String:d.c_str()]; say("starting");
  dispatch_async(line(), ^{ @autoreleasepool { NSString *r = TorrserverkitStartServer((long)port, dir); BOOL ok = r.length == 0 || [r containsString:@"already running"]; if (!ok) NSLog(@"[torrents] %@", r); say(ok ? "on" : std::string("failed: ") + r.UTF8String); } }); return none(e);
}
static napi_value Stop(napi_env e, napi_callback_info in) { say("off"); dispatch_async(line(), ^{ @autoreleasepool { NSString *r = TorrserverkitStopServer(); if (r.length) NSLog(@"[torrents] %@", r); } }); return none(e); }
static napi_value State(napi_env e, napi_callback_info in) { std::string s; { std::lock_guard<std::mutex> l(gate); s = now; } napi_value r; napi_create_string_utf8(e, s.c_str(), s.size(), &r); return r; }
static napi_value Init(napi_env e, napi_value x) { struct { const char *n; napi_callback f; } l[] = {{"start", Start}, {"stop", Stop}, {"state", State}}; for (auto &i : l) { napi_value f; napi_create_function(e, i.n, NAPI_AUTO_LENGTH, i.f, nullptr, &f); napi_set_named_property(e, x, i.n, f); } return x; }
static napi_module mod = {1, 0, "Engine.mm", Init, "aether_ts", nullptr, {nullptr}};

void AetherEngineStart(NSString *script, NSDictionary<NSString *, NSString *> *env, void (^ended)(int)) {
  static BOOL going = NO; if (going) return; going = YES;
  [env enumerateKeysAndObjectsUsingBlock:^(NSString *k, NSString *v, BOOL *stop) { setenv(k.UTF8String, v.UTF8String, 1); }];
  NSThread *t = [[NSThread alloc] initWithBlock:^{
    aether_sql_register(); napi_module_register(&mod);
    // The engine wants its arguments side by side in one piece of memory
    std::vector<std::string> l = {"node", "--no-warnings", "--max-old-space-size=700", script.UTF8String}; size_t n = 0; for (auto &s : l) n += s.size() + 1; char *all = (char *)calloc(n, 1), *p = all; std::vector<char *> a; for (auto &s : l) { memcpy(p, s.c_str(), s.size() + 1); a.push_back(p); p += s.size() + 1; }
    int code = node_start((int)a.size(), a.data()); dispatch_async(dispatch_get_main_queue(), ^{ ended(code); });
  }]; t.stackSize = 4 * 1024 * 1024; t.name = @"Aether engine"; t.qualityOfService = NSQualityOfServiceUserInitiated; [t start];
}
