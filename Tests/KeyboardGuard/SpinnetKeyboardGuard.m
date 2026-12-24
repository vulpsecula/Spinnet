#import <AppKit/AppKit.h>
#import <dlfcn.h>
#import <objc/runtime.h>
#import "SpinnetKeyboardGuard.h"

// Leaves the user's keyboard alone during a test run. Spinnet's panels take
// the keyboard without activating Spinnet, so a test that made one key sent
// the user's typing to the test process while their App still looked active.
// AppKit asks the window server for the keyboard in one place. A test process
// answers that request itself: the window is key and Spinnet active as far as
// AppKit knows, and the keys keep going to the user's App.
//
// It runs when the test bundle loads, so no test can forget it. It is linked
// into test bundles only.
__attribute__((constructor)) static void SpinnetGuardKeyboard(void) {
    Method method = class_getInstanceMethod(NSApplication.class, NSSelectorFromString(@"_stealKeyFocusWithOptions:"));
    if (method == NULL) return; // testAKeyWindowLeavesTheUsersKeyboardAlone reports it.
    method_setImplementation(method, imp_implementationWithBlock(^int(__unused id app, __unused unsigned options) {
        return 0;
    }));
}

pid_t SpinnetKeyboardProcess(void) {
    void *windowServer = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY);
    void *services = dlopen("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", RTLD_LAZY);
    if (windowServer == NULL || services == NULL) return 0;
    int (*focusedProcess)(ProcessSerialNumber *, void *) = dlsym(windowServer, "SLPSGetKeyFocusProcess");
    int (*processID)(const ProcessSerialNumber *, pid_t *) = dlsym(services, "GetProcessPID");
    if (focusedProcess == NULL || processID == NULL) return 0;
    ProcessSerialNumber process = {0, 0};
    uint64_t details[8] = {0};
    pid_t pid = 0;
    if (focusedProcess(&process, details) != 0 || processID(&process, &pid) != 0) return 0;
    return pid;
}
