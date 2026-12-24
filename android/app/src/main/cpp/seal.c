// The last part of the reader's wall (Reader.kt), which its own process puts up: python/reader_start.py calls it once all it needs
// is loaded, before it opens the job or the person's file. python/tests/test_seal.py tries it on a computer, scripts/reader_check/
// on a phone.
#define _GNU_SOURCE
#include <errno.h>
#include <linux/audit.h>
#include <linux/filter.h>
#include <linux/seccomp.h>
#include <sched.h>
#include <stddef.h>
#include <sys/prctl.h>
#include <sys/syscall.h>
#include <unistd.h>

#if defined(__aarch64__)
#define OURS AUDIT_ARCH_AARCH64
#elif defined(__x86_64__)
#define OURS AUDIT_ARCH_X86_64
#else
#error "The app is built for these two only"
#endif

#define TAKE(what) BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, what))
#define ANSWER(what) BPF_STMT(BPF_RET | BPF_K, what)
#define NO ANSWER(SECCOMP_RET_ERRNO | EPERM)
#define NEVER(call) BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, __NR_##call, 0, 1), NO
#define NO_SUCH(call) BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, __NR_##call, 0, 1), ANSWER(SECCOMP_RET_ERRNO | ENOSYS)

// From here on this process can't make a socket or send to an address, start another process or program, or get into another
// process, whatever a file makes of it: every thread it has, and those it still starts. 0, or -errno: then it isn't to read
// anything. What Android's wall refuses already stays refused. Android's own code gets an EPERM too, and lives with it.
// watched: only the check's, on a reader that's sealed already. The same once more, but the phone's log says what's refused
__attribute__((visibility("default"))) int reader_seal(int watched) {
    static struct sock_filter filter[] = {
        // The numbers below are this kind of processor's. A call by another's is never made: the process ends, or on a kernel
        // before 4.14 (some with Android 9) only the thread that asked, and then the app's time limit ends the reading
        TAKE(arch),
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, OURS, 1, 0),
        ANSWER(SECCOMP_RET_KILL_PROCESS),
        TAKE(nr),
#ifdef __x86_64__
        BPF_JUMP(BPF_JMP | BPF_JSET | BPF_K, 0x40000000, 0, 1),   // the same calls by other numbers (x32)
        ANSWER(SECCOMP_RET_KILL_PROCESS),
        NEVER(fork), NEVER(vfork),
#endif
        NEVER(socket), NEVER(socketpair), NEVER(connect), NEVER(bind), NEVER(listen), NEVER(accept), NEVER(accept4),
        NEVER(sendmsg), NEVER(sendmmsg),   // which can name an address, where a filter can't look
        NEVER(execve), NEVER(execveat),
        NEVER(ptrace), NEVER(process_vm_readv), NEVER(process_vm_writev), NEVER(pidfd_open), NEVER(pidfd_getfd),
        // These keep what they're asked for where a filter can't look: "there's no such call", and whoever asks takes the older
        // way. io_uring makes sockets and sends by itself, and clone3 processes
        NO_SUCH(io_uring_setup), NO_SUCH(io_uring_enter), NO_SUCH(io_uring_register), NO_SUCH(clone3),
        // A new thread, but no process
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, __NR_clone, 0, 4),
        TAKE(args[0]),
        BPF_JUMP(BPF_JMP | BPF_JSET | BPF_K, CLONE_THREAD, 0, 1),
        ANSWER(SECCOMP_RET_ALLOW),
        NO,
        // send() is sendto with no address
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, __NR_sendto, 0, 5),
        TAKE(args[4]),
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, 0, 0, 2),
        BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, args[4]) + 4),
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, 0, 1, 0),
        NO,
        ANSWER(SECCOMP_RET_ALLOW),
    };
    struct sock_fprog program = {sizeof filter / sizeof *filter, filter};
    if (prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0) != 0) return -errno;
    // With TSYNC it's for all threads or none: the number of one that couldn't have it is what comes back then
    long others = syscall(__NR_seccomp, SECCOMP_SET_MODE_FILTER,
                          SECCOMP_FILTER_FLAG_TSYNC | (watched ? SECCOMP_FILTER_FLAG_LOG : 0), &program);
    return others == 0 ? 0 : others > 0 ? -ESRCH : -errno;
}
