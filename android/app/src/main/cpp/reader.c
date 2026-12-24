// Both ends of the walled-off reader (Reader.kt). In the app: reader_start and reader_stop, which the engine's Python calls
// with ctypes (python/phone_host/android_reader.py), passed on to Kotlin. In the reader's own process: Python, started
// through serious_python's library.
#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <jni.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>
#include <unistd.h>

#define EXPORT __attribute__((visibility("default")))

static JavaVM *vm;
static jclass reader;   // com.sanguity.app.Reader: a thread that isn't Java's can't look it up
static jmethodID start, stop;

JNIEXPORT jint JNICALL JNI_OnLoad(JavaVM *from, void *reserved) {
    JNIEnv *env;
    if ((*from)->GetEnv(from, (void **)&env, JNI_VERSION_1_6) != JNI_OK) return JNI_ERR;
    jclass found = (*env)->FindClass(env, "com/sanguity/app/Reader");
    if (!found) return JNI_ERR;
    start = (*env)->GetStaticMethodID(env, found, "start", "(IIII)V");
    if (!start) return JNI_ERR;
    stop = (*env)->GetStaticMethodID(env, found, "stop", "(I)V");
    if (!stop) return JNI_ERR;
    reader = (*env)->NewGlobalRef(env, found);
    if (!reader) return JNI_ERR;
    vm = from;
    return JNI_VERSION_1_6;
}

// ---- in the app

// This thread's way into Java, or NULL. *attached: it had none, and has to let go again
static JNIEnv *java(int *attached) {
    JNIEnv *env = NULL;
    *attached = 0;
    if (!vm) return NULL;
    if ((*vm)->GetEnv(vm, (void **)&env, JNI_VERSION_1_6) == JNI_OK) return env;
    if ((*vm)->AttachCurrentThread(vm, &env, NULL) != JNI_OK) return NULL;
    *attached = 1;
    return env;
}

// Whether nothing was thrown. Its words are never logged
static int went_well(JNIEnv *env, int attached) {
    int thrown = (*env)->ExceptionCheck(env);
    if (thrown) (*env)->ExceptionClear(env);
    if (attached) (*vm)->DetachCurrentThread(vm);
    return !thrown;
}

// An open file, opened anew: to be read only, and with a place in it and settings of its own, whatever the app does with its
// one. Or -errno. Where it can't be, a copy will do if the app can only read it too
static int to_read(int fd) {
    char path[32];
    int how = fcntl(fd, F_GETFL), copy;
    if (how < 0) return -errno;
    snprintf(path, sizeof path, "/proc/self/fd/%d", fd);
    copy = open(path, O_RDONLY | O_CLOEXEC);
    if (copy < 0 && (how & O_ACCMODE) == O_RDONLY) copy = fcntl(fd, F_DUPFD_CLOEXEC, 3);
    return copy < 0 ? -errno : copy;
}

// Asks for a new reader, and returns at once: the pipe's end to read its answer from, or -errno. It has copies of its own of
// both files. The pipe just ends if the reader can't start or dies.
EXPORT int reader_start(int job_fd, int files_fd) {
    int pipe_fds[2], job, files, attached;
    JNIEnv *env = java(&attached);
    if (!env) return -ENOSYS;
    if ((job = to_read(job_fd)) < 0) {
        went_well(env, attached);
        return job;
    }
    if ((files = to_read(files_fd)) < 0) {
        close(job);
        went_well(env, attached);
        return files;
    }
    if (pipe2(pipe_fds, O_CLOEXEC) < 0) {
        int error = errno;
        close(job);
        close(files);
        went_well(env, attached);
        return -error;
    }
    // These three are Kotlin's to close from here on, also when it fails
    (*env)->CallStaticVoidMethod(env, reader, start, pipe_fds[0], job, files, pipe_fds[1]);
    if (went_well(env, attached)) return pipe_fds[0];
    close(pipe_fds[0]);
    return -EIO;
}

// Ends the reader that answers on this pipe, whatever it's doing. The pipe must still be open: its number says which one.
EXPORT void reader_stop(int pipe_fd) {
    int attached;
    JNIEnv *env = java(&attached);
    if (!env) return;
    (*env)->CallStaticVoidMethod(env, reader, stop, pipe_fd);
    went_well(env, attached);
}

// ---- in the reader's process

// serious_python_run.c's
typedef struct {
    int mode;   // 1: script_source is what to run
    const char *app_path, *script_source, *program_name;
    const char **module_paths, **env_keys, **env_values;
    int sync;   // 1: returns when it has ended
    int64_t completion_port;
} sp_run_config_t;

// A NULL-terminated copy; never freed: the process ends with its one job
static const char **strings(JNIEnv *env, jobjectArray from) {
    jsize n = (*env)->GetArrayLength(env, from);
    const char **to = calloc((size_t)n + 1, sizeof *to);
    for (jsize i = 0; to && i < n; i++) {
        jstring s = (*env)->GetObjectArrayElement(env, from, i);
        const char *c = (*env)->GetStringUTFChars(env, s, NULL);
        to[i] = c ? strdup(c) : NULL;
        if (c) (*env)->ReleaseStringUTFChars(env, s, c);
        (*env)->DeleteLocalRef(env, s);
    }
    return to;
}

// Processes and threads together, of this user number, which is the reader's alone. Android's own threads are some 20
#define MOST_TASKS 64

// Python, run to its end
JNIEXPORT void JNICALL Java_com_sanguity_app_ReaderService_run(JNIEnv *env, jobject self, jstring script, jobjectArray paths,
                                                               jobjectArray keys, jobjectArray values) {
    void *lib = dlopen("libdart_bridge.so", RTLD_NOW);
    int (*run)(const sp_run_config_t *) = lib ? (int (*)(const sp_run_config_t *))dlsym(lib, "serious_python_run") : NULL;
    const char *source = (*env)->GetStringUTFChars(env, script, NULL);
    struct rlimit most = {MOST_TASKS, MOST_TASKS};
    if (!run || !source || setrlimit(RLIMIT_NPROC, &most) != 0) return;
    sp_run_config_t config = {.mode = 1, .script_source = source, .module_paths = strings(env, paths),
                              .env_keys = strings(env, keys), .env_values = strings(env, values), .sync = 1};
    run(&config);
}
