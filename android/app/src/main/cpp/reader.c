// Both ends of the walled-off reader (Reader.kt). In the app: reader_start and reader_stop, which the engine's Python calls
// with ctypes (python/phone_host/android_reader.py), passed on to Kotlin. In the reader's own process: Python, started
// through serious_python's library, and the pictures and pages its Python asks Android for (python/phone_host/eyes.py).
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
#include <sys/stat.h>
#include <sys/syscall.h>
#include <unistd.h>

#define EXPORT __attribute__((visibility("default")))

static JavaVM *vm;
static jclass reader;   // com.sanguity.app.Reader: a thread that isn't Java's can't look it up
static jmethodID start, stop;
static jclass pictures; // com.sanguity.app.Pictures, and out_of_memory: Java's error
static jclass out_of_memory;
static jmethodID english, grey, picture, page;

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
    if (!(found = (*env)->FindClass(env, "com/sanguity/app/Pictures"))) return JNI_ERR;
    if (!(english = (*env)->GetStaticMethodID(env, found, "english", "()[B"))) return JNI_ERR;
    if (!(grey = (*env)->GetStaticMethodID(env, found, "grey", "(Ljava/nio/ByteBuffer;[I)[B"))) return JNI_ERR;
    if (!(picture = (*env)->GetStaticMethodID(env, found, "picture", "(Ljava/nio/ByteBuffer;III)[B"))) return JNI_ERR;
    if (!(page = (*env)->GetStaticMethodID(env, found, "page", "(III)[B"))) return JNI_ERR;
    if (!(pictures = (*env)->NewGlobalRef(env, found))) return JNI_ERR;
    if (!(found = (*env)->FindClass(env, "java/lang/OutOfMemoryError"))) return JNI_ERR;
    if (!(out_of_memory = (*env)->NewGlobalRef(env, found))) return JNI_ERR;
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

// What Kotlin made, in *out for reader_free, and its length; or -errno: -ENOMEM, or -EINVAL for whatever else it threw. Lets go
// of this thread, and of what was made for it
static int64_t given(JNIEnv *env, int attached, jbyteArray made, void **out) {
    jthrowable thrown = (*env)->ExceptionOccurred(env);
    int64_t length = -EINVAL;
    *out = NULL;
    if (thrown) {
        (*env)->ExceptionClear(env);   // its words are never logged
        if ((*env)->IsInstanceOf(env, thrown, out_of_memory)) length = -ENOMEM;
    } else if (made) {
        jsize size = (*env)->GetArrayLength(env, made);
        length = -ENOMEM;
        if ((*out = malloc((size_t)size + 1))) {
            (*env)->GetByteArrayRegion(env, made, 0, size, *out);
            length = size;
        }
    }
    (*env)->PopLocalFrame(env, NULL);
    if (attached) (*vm)->DetachCurrentThread(vm);
    return length;
}

// This thread's way into Java, with room for what's made there; or NULL
static JNIEnv *java_with_room(int *attached) {
    JNIEnv *env = java(attached);
    if (!env || (*env)->PushLocalFrame(env, 8) == 0) return env;
    went_well(env, *attached);
    return NULL;
}

EXPORT void reader_free(void *made) {
    free(made);
}

EXPORT int64_t reader_english(void **out) {
    int attached;
    JNIEnv *env = java_with_room(&attached);
    if (!env) return -ENOMEM;
    return given(env, attached, (*env)->CallStaticObjectMethod(env, pictures, english), out);
}

// A picture's pixels, a byte for each. *width, *height: what it says they are, and then what there is
EXPORT int64_t reader_grey(const void *data, int64_t size, int *width, int *height, void **out) {
    int attached;
    jint sides[2] = {*width, *height};
    jbyteArray made = NULL;
    JNIEnv *env = java_with_room(&attached);
    if (!env) return -ENOMEM;
    jobject held = (*env)->NewDirectByteBuffer(env, (void *)data, size);
    jintArray wide_high = held ? (*env)->NewIntArray(env, 2) : NULL;
    if (wide_high) (*env)->SetIntArrayRegion(env, wide_high, 0, 2, sides);
    if (wide_high) made = (*env)->CallStaticObjectMethod(env, pictures, grey, held, wide_high);
    if (made && !(*env)->ExceptionCheck(env)) (*env)->GetIntArrayRegion(env, wide_high, 0, 2, sides);
    *width = sides[0];
    *height = sides[1];
    return given(env, attached, made, out);
}

// An open file that's only `size` bytes from `at` of this one: PdfRenderer reads from a file's start to its end. This one
// itself if that's all of it, else a copy in this process's memory. Or -errno
static int only(int fd, int64_t at, int64_t size) {
    struct stat is;
    static char piece[1 << 16];   // one job, one thread
    if (fstat(fd, &is) < 0) return -errno;
    int own = at == 0 && size == is.st_size ? fcntl(fd, F_DUPFD_CLOEXEC, 3) : (int)syscall(__NR_memfd_create, "page", 1u /* MFD_CLOEXEC */);
    if (own < 0) return -errno;
    if (at == 0 && size == is.st_size) return own;
    while (size > 0) {
        ssize_t n = pread(fd, piece, size < (int64_t)sizeof piece ? (size_t)size : sizeof piece, at);
        if (n <= 0 || write(own, piece, (size_t)n) != n) {
            close(own);
            return -EIO;
        }
        at += n;
        size -= n;
    }
    return own;
}

// A page as a PNG: of the PDF that's `size` bytes from `at` of the open file `pdf`, or, where that's -1, of the picture `data`,
// which is `wide` x `high` as far as anybody knows, or 0
EXPORT int64_t reader_page(const void *data, int64_t size, int pdf, int64_t at, int number, int width, int wide,
                           int high, void **out) {
    int attached, file = -1;
    jbyteArray made = NULL;
    if (pdf >= 0 && (file = only(pdf, at, size)) < 0) return file;
    JNIEnv *env = java_with_room(&attached);
    if (!env) {
        if (file >= 0) close(file);
        return -ENOMEM;
    }
    if (pdf >= 0) {
        made = (*env)->CallStaticObjectMethod(env, pictures, page, file, number, width);   // which closes it
    } else {
        jobject held = (*env)->NewDirectByteBuffer(env, (void *)data, size);
        if (held) made = (*env)->CallStaticObjectMethod(env, pictures, picture, held, width, wide, high);
    }
    return given(env, attached, made, out);
}
