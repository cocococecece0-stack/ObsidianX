#import "../Bridges/ObsidianX-Bridging-Header.h"
#include <dlfcn.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>

// OpenJDK 21 src/java.base/share/native/libjli/java.h. jboolean is unsigned char.
typedef int (*Launch)(int, char **, int, const char **, int, const char **,
                      const char *, const char *, const char *, const char *,
                      unsigned char, unsigned char, unsigned char, int);
static pthread_mutex_t launchLock = PTHREAD_MUTEX_INITIALIZER;
static BOOL consumed;

static NSString *loaderError(NSString *library) {
    const char *reason = dlerror();
    return [NSString stringWithFormat:@"%@ · %s", library, reason ?: "symbol not found"];
}

static NSString *invoke(NSURL *home, NSURL *game, NSArray<NSString *> *args) {
    if (consumed) return @"Для повторного запуска HotSpot перезапустите приложение.";
    if (!args.count || args.count > 4095) return @"Некорректные аргументы Java.";
    NSURL *jli = [home URLByAppendingPathComponent:@"lib/libjli.dylib"];
    NSURL *jvm = [home URLByAppendingPathComponent:@"lib/server/libjvm.dylib"];
    if (setenv("JAVA_HOME", home.fileSystemRepresentation, 1) ||
        setenv("INTERNAL_JLI_PATH", jli.fileSystemRepresentation, 1)) return @"Не удалось настроить JAVA_HOME.";

    // Keep the VM mapped for process lifetime. HotSpot cannot be safely unloaded.
    void *lib = dlopen(jli.fileSystemRepresentation, RTLD_NOW | RTLD_GLOBAL);
    if (!lib) return loaderError(@"libjli");
    Launch run = (Launch)dlsym(lib, "JLI_Launch");
    if (!run) return loaderError(@"JLI_Launch");
    void *vm = dlopen(jvm.fileSystemRepresentation, RTLD_NOW | RTLD_GLOBAL);
    if (!vm || !dlsym(vm, "JNI_CreateJavaVM")) return loaderError(@"libjvm");

    int dir = open(game.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_NOFOLLOW);
    if (dir < 0) return @"Каталог игры недоступен.";
    if (mkdirat(dir, "logs", 0700) && errno != EEXIST) { close(dir); return @"Не удалось создать logs."; }
    int logs = openat(dir, "logs", O_RDONLY | O_DIRECTORY | O_NOFOLLOW);
    close(dir);
    if (logs < 0) return @"Недопустимый каталог logs.";
    int fd = openat(logs, "obsidian-jvm.log", O_WRONLY | O_CREAT | O_NOFOLLOW | O_NONBLOCK, 0600);
    close(logs);
    struct stat st;
    if (fd < 0 || fstat(fd, &st) || !S_ISREG(st.st_mode) || st.st_nlink != 1 || ftruncate(fd, 0)) {
        if (fd >= 0) close(fd);
        return @"Невозможно открыть журнал JVM.";
    }
    NSMutableArray<NSString *> *tokens = [NSMutableArray arrayWithObjects:
        [home.path stringByAppendingPathComponent:@"bin/java"],
        [@"-Djava.home=" stringByAppendingString:home.path],
        [@"-Duser.dir=" stringByAppendingString:game.path], nil];
    [tokens addObjectsFromArray:args];
    int argc = (int)tokens.count;
    char **argv = calloc(argc + 1, sizeof(char *));
    char **owned = calloc(argc, sizeof(char *));
    NSString *error = @"Недостаточно памяти для аргументов Java.";
    int out = -1, err = -1;
    if (!argv || !owned) goto cleanup;
    for (int i = 0; i < argc; i++) {
        const char *token = tokens[i].UTF8String;
        if (!token || strlen(token) != [tokens[i] lengthOfBytesUsingEncoding:NSUTF8StringEncoding]) goto cleanup;
        argv[i] = owned[i] = strdup(token);
        if (!argv[i]) goto cleanup;
    }
    fflush(NULL);
    out = dup(STDOUT_FILENO);
    err = dup(STDERR_FILENO);
    if (out < 0 || err < 0 || dup2(fd, STDOUT_FILENO) < 0 || dup2(fd, STDERR_FILENO) < 0) {
        error = @"Не удалось перенаправить stdout/stderr.";
        goto cleanup;
    }
    consumed = YES;
    int status = run(argc, argv, 0, NULL, 0, NULL, "21.0.8", "21", "java", "java", 0, 0, 0, 0);
    error = status ? [NSString stringWithFormat:@"JLI_Launch завершился с кодом %d.", status] : nil;
cleanup:
    fflush(NULL);
    if (out >= 0) { dup2(out, STDOUT_FILENO); close(out); }
    if (err >= 0) { dup2(err, STDERR_FILENO); close(err); }
    close(fd);
    if (owned) for (int i = 0; i < argc; i++) free(owned[i]);
    free(owned);
    free(argv);
    return error;
}

NSString *OXLaunchJava(NSURL *home, NSURL *game, NSArray<NSString *> *arguments) {
    if ([NSThread isMainThread]) return @"JVM требует фонового потока.";
    if (pthread_mutex_trylock(&launchLock)) return @"JVM уже запускается.";
    @try { return invoke(home, game, arguments); }
    @finally { pthread_mutex_unlock(&launchLock); }
}
