// Runs Python source in the app's own Python, the engine's, beside whatever that is doing.
#include <dlfcn.h>
#include <jni.h>

#define FILE_INPUT 257   // Py_file_input

void *ways(void *python);   // ways.c

// What the source left in `said`; NULL while the app has no Python yet. The source has `asked`, from ways.c
JNIEXPORT jstring JNICALL Java_com_sanguity_app_check_ReaderCheck_python(JNIEnv *env, jobject self, jstring source) {
    void *lib = dlopen("libdart_bridge.so", RTLD_NOW | RTLD_NOLOAD);   // Python's is one of its parts
    if (!lib) return NULL;
    int (*initialized)(void) = (int (*)(void))dlsym(lib, "Py_IsInitialized");
    int (*ensure)(void) = (int (*)(void))dlsym(lib, "PyGILState_Ensure");
    void (*release)(int) = (void (*)(int))dlsym(lib, "PyGILState_Release");
    void *(*dict)(void) = (void *(*)(void))dlsym(lib, "PyDict_New");
    void *(*run)(const char *, int, void *, void *) = (void *(*)(const char *, int, void *, void *))dlsym(lib, "PyRun_String");
    void *(*get)(void *, const char *) = (void *(*)(void *, const char *))dlsym(lib, "PyDict_GetItemString");
    int (*set)(void *, const char *, void *) = (int (*)(void *, const char *, void *))dlsym(lib, "PyDict_SetItemString");
    const char *(*text)(void *) = (const char *(*)(void *))dlsym(lib, "PyUnicode_AsUTF8");
    void (*print)(void) = (void (*)(void))dlsym(lib, "PyErr_Print");
    if (!initialized || !ensure || !release || !dict || !run || !get || !set || !text || !print)
        return (*env)->NewStringUTF(env, "FAIL Python isn't as expected");
    if (!initialized()) return NULL;
    const char *code = (*env)->GetStringUTFChars(env, source, NULL);
    int state = ensure();
    void *names = dict(), *asked = ways(lib);
    if (!asked || set(names, "asked", asked) || !run(code, FILE_INPUT, names, names)) print();
    void *said = get(names, "said");
    const char *words = said ? text(said) : "FAIL the check broke: the phone's log says where";
    jstring out = (*env)->NewStringUTF(env, words);
    release(state);
    (*env)->ReleaseStringUTFChars(env, source, code);
    return out;
}
