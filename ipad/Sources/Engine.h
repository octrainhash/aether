#import <Foundation/Foundation.h>
#ifdef __cplusplus
extern "C"
#endif
/// Starts Aether's engine on a thread of its own. It can only be started once.
void AetherEngineStart(NSString *script, NSDictionary<NSString *, NSString *> *env, void (^ended)(int));
