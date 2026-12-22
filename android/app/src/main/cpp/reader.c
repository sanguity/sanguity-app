// Trial: starts Python in the reading process, through serious_python's own library, and tries what Python itself will
// need of the files it's handed, so that a Python that can't start still leaves its reason. Built by scripts/build_shim.sh.
#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <jni.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <unistd.h>

// serious_python_run.c's
typedef struct {
    int mode;   // 1: script_source is what to run
    const char *app_path, *script_source, *program_name;
    const char **module_paths, **env_keys, **env_values;
    int sync;
    int64_t completion_port;
} sp_run_config_t;

// A NULL-terminated copy; never freed: the process ends with its one job
static const char **strings(JNIEnv *env, jobjectArray from) {
    jsize n = (*env)->GetArrayLength(env, from);
    const char **to = calloc((size_t)n + 1, sizeof *to);
    for (jsize i = 0; to && i < n; i++) {
        jstring s = (*env)->GetObjectArrayElement(env, from, i);
        const char *c = (*env)->GetStringUTFChars(env, s, NULL);
        to[i] = strdup(c);
        (*env)->ReleaseStringUTFChars(env, s, c);
        (*env)->DeleteLocalRef(env, s);
    }
    return to;
}

// Python, run to its end: 0, its exit code, or -1 with the reason written to out
JNIEXPORT jint JNICALL Java_com_sanguity_app_Shim_run(JNIEnv *env, jobject self, jint out, jstring script,
                                                      jobjectArray paths, jobjectArray keys, jobjectArray values) {
    void *lib = dlopen("libdart_bridge.so", RTLD_NOW);
    int (*run)(const sp_run_config_t *) = lib ? (int (*)(const sp_run_config_t *))dlsym(lib, "serious_python_run") : NULL;
    if (!run) {
        const char *why = dlerror();
        char said[400];
        snprintf(said, sizeof said, "%s", why ? why : "");
        for (char *c = said; *c; c++)
            if (*c == '"' || *c == '\\' || *c < ' ') *c = '\'';
        dprintf(out, "{\"shim\": \"%s\"}\n", said);
        return -1;
    }
    const char *source = (*env)->GetStringUTFChars(env, script, NULL);
    sp_run_config_t config = {.mode = 1, .script_source = source, .module_paths = strings(env, paths),
                              .env_keys = strings(env, keys), .env_values = strings(env, values), .sync = 1};
    return run(&config);
}

static const char *outcome(int ok) { return ok ? "yes" : strerror(errno); }

// What can be done with an open file: looked at, read, and opened again by its /proc name, which is all Python can do
JNIEXPORT jstring JNICALL Java_com_sanguity_app_Shim_tryFile(JNIEnv *env, jobject self, jint fd) {
    char path[32], first[4], said[512];
    struct stat st;
    snprintf(path, sizeof path, "/proc/self/fd/%d", fd);
    int n = snprintf(said, sizeof said, "read: %s", outcome(pread(fd, first, sizeof first, 0) == sizeof first));
    n += snprintf(said + n, sizeof said - (size_t)n, "; stat by /proc name: %s", outcome(stat(path, &st) == 0));
    int again = open(path, O_RDONLY | O_CLOEXEC);
    snprintf(said + n, sizeof said - (size_t)n, "; open by /proc name: %s", outcome(again >= 0));
    if (again >= 0) close(again);
    return (*env)->NewStringUTF(env, said);
}

// A copy of an open file in memory: its number, or -errno
JNIEXPORT jint JNICALL Java_com_sanguity_app_Shim_inMemory(JNIEnv *env, jobject self, jint fd) {
    int to = (int)syscall(SYS_memfd_create, "reader", 0u);
    if (to < 0) return -errno;
    static char piece[1 << 20];
    off_t at = 0;
    ssize_t n;
    while ((n = pread(fd, piece, sizeof piece, at)) > 0) {
        for (ssize_t done = 0; done < n;) {
            ssize_t w = write(to, piece + done, (size_t)(n - done));
            if (w < 0) return -errno;
            done += w;
        }
        at += n;
    }
    return n < 0 ? -errno : to;
}
