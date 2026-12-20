#import "NFBDebugLog.h"
#include <stdatomic.h>
#include <stdbool.h>

static atomic_bool verbose;
void NFBConfigureDebugLogging(BOOL enabled) { atomic_store(&verbose, enabled); }
BOOL NFBDebugLoggingEnabled(void) { return atomic_load(&verbose); }
#include <fcntl.h>
#include <sys/stat.h>
static NSString *NFBLogDirectory;
void NFBConfigureDebugLogDirectory(NSString *directory) {
    NSString *trimmed=[directory isKindOfClass:NSString.class] ?
        [directory stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] : nil;
    NSString *path=trimmed.stringByStandardizingPath;
    @synchronized (NSString.class) { NFBLogDirectory=path.isAbsolutePath && ![path isEqualToString:@"/"] ? [path copy] : nil; }
}
static BOOL NFBAppendLog(NSString *path, NSString *line) {
    const char *name=path.fileSystemRepresentation;
    for (int attempt=0;attempt<2;++attempt) {
        int fd=open(name,O_WRONLY|O_CREAT|O_APPEND|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC,0600);
        if (fd<0) return NO;
        struct stat info;
        if (fstat(fd,&info)!=0 || !S_ISREG(info.st_mode) || info.st_nlink!=1) { close(fd);return NO; }
        if (info.st_size>=1024*1024) {
            close(fd);
            if (attempt || rename(name,[path stringByAppendingString:@".previous"].fileSystemRepresentation)!=0) return NO;
            continue;
        }
        FILE *file=fdopen(fd,"a");
        if (!file) { close(fd);return NO; }
        BOOL wrote=fputs(line.UTF8String,file)>=0;
        return fclose(file)==0 && wrote;
    }
    return NO;
}
static void NFBQueueLog(NSString *level, NSString *format, va_list arguments) {
    if ([level isEqualToString:@"debug"] && !NFBDebugLoggingEnabled()) return;
    static dispatch_queue_t queue;
    static dispatch_semaphore_t capacity;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("local.notifybubbles.logging", DISPATCH_QUEUE_SERIAL);
        capacity = dispatch_semaphore_create(256);
    });
    if (dispatch_semaphore_wait(capacity, DISPATCH_TIME_NOW)) return;
    NSString *message = [[NSString alloc] initWithFormat:format arguments:arguments];
    if (message.length > 4096) message = [message substringToIndex:4096];
    dispatch_async(queue, ^{
        @autoreleasepool {
            NSLog(@"[NFB %@] %@", level, message);
            static NSDateFormatter *formatter;
            if (!formatter) { formatter=[NSDateFormatter new]; formatter.dateFormat=@"MM-dd HH:mm:ss.SSS"; }
            NSString *line=[NSString stringWithFormat:@"%@ pid=%d %@\n",[formatter stringFromDate:NSDate.date],getpid(),message];
            NSString *directory;
            @synchronized (NSString.class) { directory=NFBLogDirectory; }
            if (!(directory && NFBAppendLog([directory stringByAppendingPathComponent:@"nfb-debug.log"],line))) {
                for (NSString *candidate in @[@"/var/tmp/nfb-debug.log", @"/var/mobile/Library/Logs/nfb-debug.log",
                        [NSTemporaryDirectory() stringByAppendingPathComponent:@"nfb-debug.log"]]) {
                    if (NFBAppendLog(candidate,line)) break;
                }
            }
        }
        dispatch_semaphore_signal(capacity);
    });
}
void NFBWriteDebugLog(NSString *format, ...) {
    va_list arguments; va_start(arguments, format); NFBQueueLog(@"debug", format, arguments); va_end(arguments);
}
void NFBErrorLog(NSString *format, ...) {
    va_list arguments; va_start(arguments, format); NFBQueueLog(@"error", format, arguments); va_end(arguments);
}

void NFBInfoLog(NSString *format, ...) {
    va_list arguments; va_start(arguments, format); NFBQueueLog(@"info", format, arguments); va_end(arguments);
}
