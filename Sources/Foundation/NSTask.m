/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/processes.md */
#import <Foundation/Foundation.h>

#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <signal.h>
#include <spawn.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>
#include "TqFiles.h"
#include "TqMonitor.h"
#include "TqRuntime.h"
#include "TqSystem.h"

NSNotificationName const NSTaskDidTerminateNotification = @"NSTaskDidTerminateNotification";

typedef struct {
    pthread_mutex_t lock;
    NSString *path, *folder;
    NSArray *arguments;
    NSDictionary *environment;
    id streams[3];
    bool set[3]; /* nil too is an answer */
    void (^handler)(NSTask *);
    NSQualityOfService service;
    pid_t child; /* 0 before the launch */
    bool running, by_signal;
    int status, suspensions;
    NSThread *thread;         /* which launched */
    TqMonitor *monitor;
} Task;
#define OWN ((Task *)_tq_task)

static NSError *no_file(NSString *path) {
    return [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileNoSuchFileError userInfo:path ? @{NSFilePathErrorKey : path} : nil];
}

/* ---- The end */

@implementation NSTask

- (void)tq_post { [[NSNotificationCenter defaultCenter] postNotificationName:NSTaskDidTerminateNotification object:self]; }

/* Asks once whether the child has ended. True if that is known, by this call or before. */
static bool ask(NSTask *self, bool waits) {
    Task *own = self->_tq_task;
    int status = 0;
    pthread_mutex_lock(&own->lock);
    if (!own->running) {
        pthread_mutex_unlock(&own->lock);
        return true;
    }
    pid_t found;
    do
        found = waitpid(own->child, &status, waits ? 0 : WNOHANG);
    while (found < 0 && errno == EINTR);
    if (!found) {
        pthread_mutex_unlock(&own->lock);
        return false;
    }
    if (found < 0)
        status = 0; /* somebody else has had it */
    own->by_signal = WIFSIGNALED(status);
    own->status = own->by_signal ? WTERMSIG(status) : WEXITSTATUS(status);
    own->running = false;
    void (^handler)(NSTask *) = own->handler;
    own->handler = nil;
    NSThread *thread = own->thread;
    own->thread = nil;
    TqMonitor *monitor = own->monitor;
    own->monitor = NULL;
    pthread_mutex_unlock(&own->lock);

    if (handler) {
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{ handler(self); });
        [handler release];
    } else if (![thread isFinished])
        [self performSelector:@selector(tq_post) onThread:thread withObject:nil waitUntilDone:NO modes:@[NSRunLoopCommonModes]];
    [thread release];
    if (monitor)
        TqMonitorCancel(monitor);
    [self autorelease]; /* as one that runs */
    return true;
}

static void ended(void *context) {
    NSTask *self = context;
    @autoreleasepool {
        [[self retain] autorelease];
        /* On some systems the event comes a moment before the status. */
        for (int i = 0; !ask(self, false) && i < 1000; i++)
            usleep(100);
    }
}
static void unwatched(void *context) { [(NSTask *)context release]; }
static void watch(NSTask *self) {
    Task *own = self->_tq_task;
    dispatch_queue_t queue = dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0);
    TqMonitor *monitor = TqMonitorCreate(TqMonitorExit, own->child, queue, [self retain], ended, unwatched);
    pthread_mutex_lock(&own->lock);
    bool running = own->running; /* waitUntilExit of another thread may have asked first */
    if (running)
        own->monitor = monitor;
    if (monitor)
        TqMonitorResume(monitor);
    pthread_mutex_unlock(&own->lock);
    if (monitor && !running)
        TqMonitorCancel(monitor);
    if (monitor) {
        ask(self, false);
        return;
    }
    dispatch_async(queue, ^{ /* a thread waits */
        siginfo_t info;
        while (waitid(P_PID, (id_t)own->child, &info, WEXITED | WNOWAIT) < 0 && errno == EINTR)
            ;
        ended(self);
        [self release];
    });
}

/* ---- The start */

/* The descriptor of what is set for a stream, or -1 and an error. The other end of a pipe is the child's, to be closed here after. */
static int descriptor_of(id stream, int which, id *end) {
    if ([stream isKindOfClass:[NSPipe class]])
        stream = *end = which == 0 ? [stream fileHandleForReading] : [stream fileHandleForWriting];
    return [stream fileDescriptor];
}

static char **texts(NSArray *strings) {
    char **list = calloc([strings count] + 1, sizeof *list);
    size_t count = 0;
    for (NSString *each in strings)
        list[count++] = (char *)(uintptr_t)[[each description] UTF8String]; /* autoreleased */
    return list;
}

- (BOOL)tq_launch:(NSError **)error {
    NSError *none = nil;
    if (!error)
        error = &none;
    pthread_mutex_lock(&OWN->lock);
    bool launched = OWN->child != 0;
    NSString *path = [[OWN->path retain] autorelease], *folder = [[OWN->folder retain] autorelease];
    NSArray *arguments = [[OWN->arguments retain] autorelease];
    NSDictionary *environment = [[OWN->environment retain] autorelease];
    pthread_mutex_unlock(&OWN->lock);
    if (launched)
        TqRaise(TqInvalidArgument, "task already launched");
    char file[PATH_MAX], place[PATH_MAX];
    struct stat found;
    if (!path || !TqFilePath((CFStringRef)path, file) || stat(file, &found) || (S_ISREG(found.st_mode) && access(file, X_OK))) {
        *error = no_file(path);
        return NO;
    }
    if (folder && (!TqFilePath((CFStringRef)folder, place) || stat(place, &found) || !S_ISDIR(found.st_mode))) {
        *error = no_file(folder);
        return NO;
    }

    posix_spawn_file_actions_t actions;
    posix_spawnattr_t attributes;
    posix_spawn_file_actions_init(&actions);
    posix_spawnattr_init(&attributes);
    id ends[3] = {nil, nil, nil};
    int copies[3] = {-1, -1, -1}, number = 0;
    for (int i = 0; i < 3 && !number; i++) {
        id stream = OWN->streams[i];
        if (stream == [NSFileHandle fileHandleWithNullDevice])
            stream = nil; /* it has no descriptor */
        bool null = OWN->set[i] && !stream;
        int from = null ? open("/dev/null", (i ? O_WRONLY : O_RDONLY) | O_CLOEXEC) : stream ? descriptor_of(stream, i, &ends[i]) : i;
        copies[i] = fcntl(from, F_DUPFD_CLOEXEC, 3); /* above 2, so that no action spoils what a later one needs */
        if (null)
            close(from);
        if (copies[i] < 0) {
            if (stream)
                number = errno;
            else
                posix_spawn_file_actions_addclose(&actions, i); /* this process has it closed */
        } else
            posix_spawn_file_actions_adddup2(&actions, copies[i], i);
    }
    if (folder)
        posix_spawn_file_actions_addchdir_np(&actions, place);
    sigset_t all, no_signals;
    sigfillset(&all);
    sigdelset(&all, SIGKILL);
    sigdelset(&all, SIGSTOP);
    sigemptyset(&no_signals);
    short flags = POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETPGROUP;
    posix_spawnattr_setsigdefault(&attributes, &all);
    posix_spawnattr_setsigmask(&attributes, &no_signals);
    posix_spawnattr_setpgroup(&attributes, 0);
#ifdef __APPLE__
    flags |= POSIX_SPAWN_CLOEXEC_DEFAULT;
#else
    posix_spawn_file_actions_addclosefrom_np(&actions, 3);
#endif
    posix_spawnattr_setflags(&attributes, flags);

    NSMutableArray *words = [NSMutableArray arrayWithObject:path];
    [words addObjectsFromArray:arguments];
    char **argv = texts(words), *nothing[] = {NULL}, **envp = TqEnvironment ? TqEnvironment : nothing;
    if (environment) {
        NSMutableArray *pairs = [NSMutableArray array];
        for (NSString *key in environment)
            [pairs addObject:[NSString stringWithFormat:@"%@=%@", key, [environment objectForKey:key]]];
        envp = texts(pairs);
    }
    pid_t child = 0;
    pthread_mutex_lock(&OWN->lock); /* so that nobody sees half of it */
    if (OWN->child)
        number = EALREADY;
    if (!number)
        number = posix_spawn(&child, file, &actions, &attributes, argv, envp);
    if (!number) {
        OWN->child = child;
        OWN->running = true;
        OWN->thread = [[NSThread currentThread] retain];
        [self retain]; /* while it runs */
    }
    pthread_mutex_unlock(&OWN->lock);
    free(argv);
    if (environment)
        free(envp);
    posix_spawnattr_destroy(&attributes);
    posix_spawn_file_actions_destroy(&actions);
    for (int i = 0; i < 3; i++)
        if (copies[i] >= 0)
            close(copies[i]);
    if (number) {
        *error = number == ENOENT ? no_file(path) : [NSError errorWithDomain:NSPOSIXErrorDomain code:number userInfo:nil];
        return NO;
    }
    for (int i = 0; i < 3; i++)
        [ends[i] closeFile];
    watch(self);
    return YES;
}
- (BOOL)launchAndReturnError:(NSError **)error { return [self tq_launch:error]; }

/* ---- Signals */

static pid_t child_of(NSTask *self, SEL _cmd) {
    Task *own = self->_tq_task;
    if (!own->child)
        TqRaise(TqInvalidArgument, "*** -[NSConcreteTask %s]: task not launched", sel_getName(_cmd));
    return own->child;
}
/* The lock keeps the child from being reaped, and its number from being another's. */
static void signal_child(NSTask *self, int number) {
    Task *own = self->_tq_task;
    pthread_mutex_lock(&own->lock);
    if (own->running)
        kill(own->child, number);
    pthread_mutex_unlock(&own->lock);
}
- (void)interrupt {
    child_of(self, _cmd);
    signal_child(self, SIGINT);
}
- (void)terminate {
    child_of(self, _cmd);
    signal_child(self, SIGTERM);
}
- (BOOL)suspend {
    pthread_mutex_lock(&OWN->lock);
    BOOL may = OWN->running && (OWN->suspensions || kill(OWN->child, SIGSTOP) == 0);
    if (may)
        OWN->suspensions++;
    pthread_mutex_unlock(&OWN->lock);
    return may;
}
- (BOOL)resume {
    pthread_mutex_lock(&OWN->lock);
    BOOL may = OWN->child != 0;
    if (OWN->running && OWN->suspensions && !--OWN->suspensions)
        may = kill(OWN->child, SIGCONT) == 0;
    pthread_mutex_unlock(&OWN->lock);
    return may;
}

/* ---- What it is */

- (instancetype)init {
    if ((self = [super init])) {
        Task *own = calloc(1, sizeof *own);
        pthread_mutex_init(&own->lock, NULL);
        own->service = NSQualityOfServiceDefault;
        _tq_task = own;
    }
    return self;
}
- (void)dealloc {
    if (OWN) {
        [OWN->path release];
        [OWN->folder release];
        [OWN->arguments release];
        [OWN->environment release];
        for (int i = 0; i < 3; i++)
            [OWN->streams[i] release];
        [OWN->handler release];
        [OWN->thread release];
        pthread_mutex_destroy(&OWN->lock);
        free(OWN);
    }
    [super dealloc];
}

- (int)processIdentifier { return OWN->child; }
- (BOOL)isRunning {
    pthread_mutex_lock(&OWN->lock);
    BOOL running = OWN->running;
    pthread_mutex_unlock(&OWN->lock);
    return running;
}
- (int)terminationStatus {
    child_of(self, _cmd);
    if ([self isRunning])
        TqRaise(TqInvalidArgument, "*** -[NSConcreteTask terminationStatus]: task still running");
    return OWN->status;
}
- (NSTaskTerminationReason)terminationReason {
    child_of(self, _cmd);
    if ([self isRunning])
        TqRaise(TqInvalidArgument, "*** -[NSConcreteTask terminationReason]: task still running");
    return OWN->by_signal ? NSTaskTerminationReasonUncaughtSignal : NSTaskTerminationReasonExit;
}
- (NSQualityOfService)qualityOfService { return OWN->service; }

static id read_object(Task *own, id *place) {
    pthread_mutex_lock(&own->lock);
    id value = [*place retain];
    pthread_mutex_unlock(&own->lock);
    return [value autorelease];
}
static void check_before(NSTask *self) {
    if (((Task *)self->_tq_task)->child)
        TqRaise(TqInvalidArgument, "task already launched");
}
/* Takes over the value. */
static void write_object(NSTask *self, id *place, id value) {
    Task *own = self->_tq_task;
    pthread_mutex_lock(&own->lock);
    id old = *place;
    *place = value;
    pthread_mutex_unlock(&own->lock);
    [old release];
}
- (void)setQualityOfService:(NSQualityOfService)service {
    check_before(self);
    OWN->service = service;
}
- (NSArray *)arguments { return read_object(OWN, &OWN->arguments); }
- (void)setArguments:(NSArray *)arguments {
    check_before(self);
    if (!arguments)
        TqRaise(TqInvalidArgument, "must provide array of arguments");
    write_object(self, &OWN->arguments, [arguments copy]);
}
- (NSDictionary *)environment { return read_object(OWN, &OWN->environment); }
- (void)setEnvironment:(NSDictionary *)environment {
    check_before(self);
    write_object(self, &OWN->environment, [environment copy]);
}
- (void (^)(NSTask *))terminationHandler { return read_object(OWN, (id *)&OWN->handler); }
- (void)setTerminationHandler:(void (^)(NSTask *))handler { write_object(self, (id *)&OWN->handler, [handler copy]); }

- (NSURL *)executableURL {
    NSString *path = read_object(OWN, &OWN->path);
    return path ? [NSURL fileURLWithPath:path] : nil;
}
static NSString *path_of(NSTask *self, NSURL *url, SEL _cmd) {
    check_before(self);
    if (url && ![url isFileURL])
        TqRaise(TqInvalidArgument, "*** -[NSConcreteTask %s]: non-file URL argument", sel_getName(_cmd));
    return [url path];
}
- (void)setExecutableURL:(NSURL *)url { write_object(self, &OWN->path, [path_of(self, url, _cmd) copy]); }
- (NSString *)currentDirectoryPath {
    NSString *folder = read_object(OWN, &OWN->folder);
    return folder ? folder : [[NSFileManager defaultManager] currentDirectoryPath];
}
- (void)setCurrentDirectoryPath:(NSString *)path {
    check_before(self);
    write_object(self, &OWN->folder, [path copy]);
}
- (NSURL *)currentDirectoryURL { return [NSURL fileURLWithPath:[self currentDirectoryPath] isDirectory:YES]; }
- (void)setCurrentDirectoryURL:(NSURL *)url { write_object(self, &OWN->folder, [path_of(self, url, _cmd) copy]); }

static void set_stream(NSTask *self, int which, id stream) {
    Task *own = self->_tq_task;
    check_before(self);
    if (stream && ![stream isKindOfClass:[NSPipe class]] && ![stream respondsToSelector:@selector(fileDescriptor)])
        TqRaise(TqInvalidArgument, "*** NSTask: a standard stream is an NSPipe or an NSFileHandle");
    write_object(self, &own->streams[which], [stream retain]);
    own->set[which] = true;
}
static id stream_of(NSTask *self, int which) {
    Task *own = self->_tq_task;
    if (own->set[which])
        return read_object(own, &own->streams[which]);
    return which == 0 ? [NSFileHandle fileHandleWithStandardInput] : which == 1 ? [NSFileHandle fileHandleWithStandardOutput]
                                                                                : [NSFileHandle fileHandleWithStandardError];
}
- (id)standardInput { return stream_of(self, 0); }
- (void)setStandardInput:(id)stream { set_stream(self, 0, stream); }
- (id)standardOutput { return stream_of(self, 1); }
- (void)setStandardOutput:(id)stream { set_stream(self, 1, stream); }
- (id)standardError { return stream_of(self, 2); }
- (void)setStandardError:(id)stream { set_stream(self, 2, stream); }

@end

@implementation NSTask (NSTaskConveniences)
+ (NSTask *)launchedTaskWithExecutableURL:(NSURL *)url arguments:(NSArray *)arguments error:(NSError **)error terminationHandler:(void (^)(NSTask *))handler {
    NSTask *task = [[[self alloc] init] autorelease];
    [task setExecutableURL:url];
    [task setArguments:arguments];
    [task setTerminationHandler:handler];
    return [task launchAndReturnError:error] ? task : nil;
}
/* The loop is run in short steps, since what tells of the end need not be on it. */
- (void)waitUntilExit {
    if (!OWN->child)
        return;
    double step = 0.0005;
    while (!ask(self, false)) {
        CFRunLoopRunResult ended = CFRunLoopRunInMode(kCFRunLoopDefaultMode, step, true);
        if (ended == kCFRunLoopRunFinished)
            usleep((useconds_t)(step * 1e6)); /* the loop has nothing to wait for */
        if (step < 0.01)
            step *= 1.5;
    }
}
@end

@implementation NSTask (NSDeprecated)
- (NSString *)launchPath { return read_object(OWN, &OWN->path); }
- (void)setLaunchPath:(NSString *)path {
    check_before(self);
    if (!path)
        TqRaise(TqInvalidArgument, "must provide a launch path");
    write_object(self, &OWN->path, [path copy]);
}
- (void)launch {
    NSError *error = nil;
    if (![self tq_launch:&error])
        TqRaise(TqInvalidArgument, "%s", [[error domain] isEqualToString:NSCocoaErrorDomain] ? "launch path not accessible" : strerror((int)[error code]));
}
+ (NSTask *)launchedTaskWithLaunchPath:(NSString *)path arguments:(NSArray *)arguments {
    NSTask *task = [[[self alloc] init] autorelease];
    [task setLaunchPath:path];
    [task setArguments:arguments];
    [task launch];
    return task;
}
@end
