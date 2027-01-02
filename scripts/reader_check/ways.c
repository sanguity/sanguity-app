// What reader_check.py asks the phone for in the app's own process, where Python itself refuses it (no_network in python/main.py): it's
// the phone's answer that the check needs, for the app and for the reader. This is only in the check, which Android runs inside the app
// (check.c); python/tests/test_android_reader.py builds it for a computer.
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <dlfcn.h>
#include <errno.h>
#include <stddef.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <sys/un.h>
#include <unistd.h>

// A name without a file, of this phone only
static socklen_t local(struct sockaddr_un *at, const char *name) {
    memset(at, 0, sizeof *at);
    at->sun_family = AF_UNIX;
    size_t size = strnlen(name, sizeof at->sun_path - 1);
    memcpy(at->sun_path + 1, name, size);
    return (socklen_t)(offsetof(struct sockaddr_un, sun_path) + 1 + size);
}

static int connected(int kind, const struct sockaddr *to, socklen_t size) {
    int s = socket(kind, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (s < 0) return errno;
    struct timeval most = {5, 0};   // connect's, too
    int error = setsockopt(s, SOL_SOCKET, SO_SNDTIMEO, &most, sizeof most) || connect(s, to, size) ? errno : 0;
    close(s);
    return error;
}

// By one of the phone's own programs, as the reader asks: found, or no such thing
static int service(const char *name) {
    char asks[256], said[256] = "";
    if (snprintf(asks, sizeof asks, "/system/bin/service check '%s' 2>/dev/null", name) >= (int)sizeof asks) return ENAMETOOLONG;
    FILE *from = popen(asks, "re");
    if (!from) return errno ? errno : ENOMEM;
    if (!fgets(said, sizeof said, from)) said[0] = 0;
    pclose(from);
    return strstr(said, ": found") ? 0 : ENOENT;
}

// 0 once it's done, or the phone's error. n: the port, or the socket that gets the name
static int asked(const char *what, const char *name, int n) {
    struct sockaddr_un here;
    socklen_t size = local(&here, name);
    if (!strcmp(what, "network")) {
        struct sockaddr_in there = {.sin_family = AF_INET, .sin_port = htons((uint16_t)n)};
        if (inet_pton(AF_INET, name, &there.sin_addr) != 1) return EINVAL;
        return connected(AF_INET, (struct sockaddr *)&there, sizeof there);
    }
    if (!strcmp(what, "local")) return connected(AF_UNIX, (struct sockaddr *)&here, size);
    if (!strcmp(what, "bind")) return bind(n, (struct sockaddr *)&here, size) ? errno : 0;
    if (!strcmp(what, "service")) return service(name);
    return EINVAL;
}

// Python's own functions, found in the app as it runs: nothing of Python's is here to build with
static int (*taken)(void *, const char *, ...);
static void *(*number)(long);
static void *(*let_go)(void);
static void (*take_back)(void *);

static void *from_python(void *self, void *args) {
    (void)self;
    const char *what, *name;
    int n;
    if (!taken(args, "ssi", &what, &name, &n)) return NULL;
    void *state = let_go();   // the app's own threads go on meanwhile
    int error = asked(what, name, n);
    take_back(state);
    return number(error);
}

// asked(what, name, n) for Python, whose library this is; NULL if it isn't as expected. Python has to be held
void *ways(void *python) {
    static struct { const char *name; void *(*does)(void *, void *); int how; const char *about; }   // a PyMethodDef
        method = {"asked", from_python, 1 /* METH_VARARGS */, NULL};
    void *(*made)(void *, void *, void *) = (void *(*)(void *, void *, void *))dlsym(python, "PyCFunction_NewEx");
    taken = (int (*)(void *, const char *, ...))dlsym(python, "PyArg_ParseTuple");
    number = (void *(*)(long))dlsym(python, "PyLong_FromLong");
    let_go = (void *(*)(void))dlsym(python, "PyEval_SaveThread");
    take_back = (void (*)(void *))dlsym(python, "PyEval_RestoreThread");
    return made && taken && number && let_go && take_back ? made(&method, NULL, NULL) : NULL;
}
