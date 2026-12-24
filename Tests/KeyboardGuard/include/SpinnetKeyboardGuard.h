#include <sys/types.h>

/// The process the window server sends the user's keys to, or 0 when it
/// cannot be read.
pid_t SpinnetKeyboardProcess(void);
