// 独立安装进程：校验并准备同卷副本，等主进程退出后原子交换两个 App。
#import <Foundation/Foundation.h>
#import <CommonCrypto/CommonDigest.h>
#import <mach/machine.h>
#import <poll.h>
#import <sys/file.h>
#import <sys/stat.h>
#import <unistd.h>

// 超时或主动取消时仍经过 finally 清理私有目录。
static volatile sig_atomic_t stopping = 0;
static void stopPreparation(int signalNumber) { stopping = 1; }

static BOOL runTool(NSString *path, NSArray<NSString *> *args) {
    NSTask *task = [[NSTask alloc] init];
    task.executableURL = [NSURL fileURLWithPath:path];
    task.arguments = args;
    task.standardOutput = [NSFileHandle fileHandleWithNullDevice];
    if (![task launchAndReturnError:nil]) return NO;
    NSTimeInterval deadline = NSProcessInfo.processInfo.systemUptime + 90;
    while (task.running && !stopping && NSProcessInfo.processInfo.systemUptime < deadline) usleep(50000);
    if (task.running) {
        [task terminate];
        for (unsigned i = 0; task.running && i < 20; i++) usleep(50000);
        if (task.running) kill(task.processIdentifier, SIGKILL);
    }
    [task waitUntilExit];
    return task.terminationStatus == 0;
}

// 从同卷私有副本读回 ZIP；用户点击重启前可能已关闭弹窗或移动过下载文件。
static NSString *digest(NSString *path) {
    FILE *file = fopen(path.fileSystemRepresentation, "rb");
    if (!file) return nil;
    CC_SHA256_CTX ctx;
    CC_SHA256_Init(&ctx);
    unsigned char buffer[65536];
    size_t n;
    while ((n = fread(buffer, 1, sizeof(buffer), file)) > 0)
        CC_SHA256_Update(&ctx, buffer, (CC_LONG)n);
    BOOL ok = !ferror(file);
    fclose(file);
    if (!ok) return nil;
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256_Final(hash, &ctx);
    NSMutableString *result = [NSMutableString string];
    for (size_t i = 0; i < sizeof(hash); i++) [result appendFormat:@"%02x", hash[i]];
    return result;
}

static BOOL validBundle(NSString *path, NSString *version) {
    NSBundle *bundle = [NSBundle bundleWithPath:path];
    return [bundle.bundleIdentifier isEqual:@"com.github.anydeck"]
        && [[bundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] isEqual:version];
}

// 注册到父进程；只有该次调用者确实退出才安装。退出失败时 Dart 可通过 stdin 撤销。
static BOOL waitForQuit(pid_t parent) {
    struct pollfd input = { .fd = STDIN_FILENO, .events = POLLIN };
    for (unsigned i = 0; i < 600; i++) {
        if (stopping) return NO;
        if (getppid() != parent) return YES;
        if (poll(&input, 1, 0) > 0 && (input.revents & POLLIN)) {
            char byte;
            if (read(STDIN_FILENO, &byte, 1) > 0) return NO;
        }
        usleep(100000);
    }
    return NO;
}

// 退出之后用 Launch Services 打开指定路径；拒绝启动时交换回来并打开旧版。
static BOOL reopen(NSString *path) {
    return runTool(@"/usr/bin/open", @[@"-n", path]);
}

// 原子交换保留完整旧包，由启动结果决定提交或回滚。
static int exchangeAndReopen(NSString *app, NSString *candidate, struct stat original,
                             BOOL *keepBackup, BOOL (*launch)(NSString *)) {
    struct stat current;
    if (lstat(app.fileSystemRepresentation, &current) || current.st_dev != original.st_dev
        || current.st_ino != original.st_ino
        || renamex_np(app.fileSystemRepresentation, candidate.fileSystemRepresentation, RENAME_SWAP)) {
        launch(app);
        return 12;
    }
    if (!launch(app)) {
        // 回滚交换若遇文件系统错误，必须保留暂存目录里的完整旧版。
        *keepBackup = renamex_np(app.fileSystemRepresentation, candidate.fileSystemRepresentation, RENAME_SWAP) != 0;
        if (!*keepBackup) launch(app);
        return 13;
    }
    return 0;
}

static void notifyFailure(void) {
    BOOL zh = [NSLocale.preferredLanguages.firstObject hasPrefix:@"zh"];
    CFUserNotificationDisplayNotice(30, kCFUserNotificationStopAlertLevel, NULL, NULL, NULL,
        CFSTR("AnyDeck"), zh ? CFSTR("更新未完成。请检查当前版本，或从官方发布页手动安装。")
                               : CFSTR("Update did not complete. Check your version or install from the official release page."),
        NULL);
}

static int install(NSArray<NSString *> *args) {
    if (args.count != 6) return 2;
    NSString *helper = args[0].stringByResolvingSymlinksInPath;
    NSString *app = helper.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent;
    pid_t parent = args[5].intValue;
    if (![app.pathExtension isEqual:@"app"] || getppid() != parent || !validBundle(app, args[3])) return 3;
    // flock 序列化针对此安装的更新，记录 inode 防止覆盖其他进程刚刚安装的版本。
    int lock = open(app.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    struct stat original;
    if (lock < 0 || flock(lock, LOCK_EX | LOCK_NB) || fstat(lock, &original)) return 4;

    NSString *pattern = [app.stringByDeletingLastPathComponent stringByAppendingPathComponent:@".anydeck-update.XXXXXX"];
    char *stage = strdup(pattern.fileSystemRepresentation);
    if (!stage || !mkdtemp(stage)) { free(stage); return 5; }
    NSString *folder = [NSFileManager.defaultManager stringWithFileSystemRepresentation:stage length:strlen(stage)];
    free(stage);
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *zip = [folder stringByAppendingPathComponent:@"verified.zip"];
    NSString *candidate = [folder stringByAppendingPathComponent:@"AnyDeck.app"];
    BOOL keepBackup = NO;
    @try {
        if (![fm copyItemAtPath:args[1] toPath:zip error:nil] || ![digest(zip) isEqual:args[2]]) return 6;
        if (!runTool(@"/usr/bin/ditto", @[@"-x", @"-k", zip, folder])) return 7;
        if (!validBundle(candidate, args[4])) return 8;
#if defined(__arm64__)
        NSNumber *architecture = @(CPU_TYPE_ARM64);
#else
        NSNumber *architecture = @(CPU_TYPE_X86_64);
#endif
        if (![[NSBundle bundleWithPath:candidate].executableArchitectures containsObject:architecture]
            || !runTool(@"/usr/bin/codesign", @[@"--verify", @"--deep", @"--strict", candidate])) return 9;
        [fm removeItemAtPath:zip error:nil];
        if (stopping || getppid() != parent) return 10;
        puts("READY");
        fflush(stdout);
        if (!waitForQuit(parent)) return 11;

        int result = exchangeAndReopen(app, candidate, original, &keepBackup, reopen);
        if (result) notifyFailure();
        return result;
    } @finally {
        if (!keepBackup) [fm removeItemAtPath:folder error:nil];
        close(lock);
    }
}

int main(void) {
    @autoreleasepool {
        signal(SIGTERM, stopPreparation);
        signal(SIGPIPE, SIG_IGN);
        return install(NSProcessInfo.processInfo.arguments);
    }
}
