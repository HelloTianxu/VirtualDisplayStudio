#import "CGVirtualDisplayPrivate.h"
#import <dlfcn.h>

typedef CFDictionaryRef _Nullable (*CoreDisplayInfoFn)(CGDirectDisplayID);

CFDictionaryRef _Nullable VDSCopyCoreDisplayInfoDictionary(CGDirectDisplayID displayID) {
    static CoreDisplayInfoFn fn = NULL;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        void *handle = dlopen("/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay", RTLD_LAZY);
        if (handle) {
            fn = (CoreDisplayInfoFn)dlsym(handle, "CoreDisplay_DisplayCreateInfoDictionary");
        }
        if (!fn) {
            void *sl = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY);
            if (sl) {
                fn = (CoreDisplayInfoFn)dlsym(sl, "CoreDisplay_DisplayCreateInfoDictionary");
            }
        }
    });
    if (!fn) {
        return NULL;
    }
    return fn(displayID);
}
