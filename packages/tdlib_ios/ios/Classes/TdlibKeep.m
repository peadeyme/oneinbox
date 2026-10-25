#import <Foundation/Foundation.h>

// TDLib is a static library. Referencing its entry points here makes the
// linker keep them, so Dart FFI can find them at runtime via
// DynamicLibrary.process().
extern int td_create_client_id(void);
extern void td_send(int client_id, const char *request);
extern const char *td_receive(double timeout);
extern const char *td_execute(const char *request);

__attribute__((used)) static void *tdlib_ios_keep_symbols[] = {
  (void *)td_create_client_id,
  (void *)td_send,
  (void *)td_receive,
  (void *)td_execute,
};

@interface TdlibIosKeep : NSObject
@end

@implementation TdlibIosKeep
+ (void *)keep { return tdlib_ios_keep_symbols; }
@end
