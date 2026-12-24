import javax.inject.Inject
import org.gradle.process.ExecOperations

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.sanguity.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.sanguity.app"
        minSdk = 28 // Android 9
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        externalNativeBuild {
            cmake {
                abiFilters("arm64-v8a", "x86_64")
            }
        }
    }

    externalNativeBuild {
        cmake {
            path = file("src/main/cpp/CMakeLists.txt")
        }
    }

    // What Tesseract reads English by, which scripts/build_tesseract.sh gets
    sourceSets["main"].assets.srcDir("../../build/tesseract/assets")

    packaging {
        jniLibs {
            excludes += "lib/armeabi-v7a/**" // a library brings some, but Python and the reader have none for it
        }
    }

    // The reader's Python (below) is imported straight from the app's package: so none of its modules compressed, as Python can't
    // unpack one before it has imported some. The packages' data files may be. And folders that start with _ too, which
    // Android's tools leave out unless told otherwise
    androidResources {
        noCompress += listOf("pyc", "soref", "json")
        ignoreAssetsPattern = "!.svn:!.git:!.ds_store:!*.scc:!CVS:!thumbs.db:!picasa.ini:!*~"
    }

    buildTypes {
        release {
            // Debug keys: enough to install and try a build, not to publish one. A release is built without any key
            // (.github/workflows/release.yml) and signed elsewhere
            if (!providers.gradleProperty("unsigned").isPresent) {
                signingConfig = signingConfigs.getByName("debug")
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

/** The Python of the reader (Reader.kt), loose, out of the zips serious_python makes for the app's. */
@DisableCachingByDefault(because = "it only copies")
abstract class PackReader : DefaultTask() {
    @get:InputFiles
    @get:PathSensitive(PathSensitivity.NAME_ONLY)
    abstract val zips: ConfigurableFileCollection

    @get:InputFile
    @get:PathSensitive(PathSensitivity.NONE)
    abstract val script: RegularFileProperty

    /** Where scripts/package_python.sh leaves the Python of the app's version: compiled Python is for one version. */
    @get:Internal
    abstract val build: DirectoryProperty

    @get:OutputDirectory
    abstract val out: DirectoryProperty

    @get:Inject
    abstract val execs: ExecOperations

    @TaskAction
    fun pack() {
        val python = build.get().asFile.listFiles { file -> file.name.startsWith("build_python_") }
            ?.maxByOrNull { it.lastModified() }?.resolve("python/bin/python3")
            ?: throw GradleException("No Python in build/: run bash scripts/package_python.sh Android first")
        execs.exec {
            commandLine(python.path, "-I", script.get().asFile.path, out.get().asFile.path)
            args(zips.files.map { it.path })
        }
    }
}

androidComponents {
    onVariants { variant ->
        val pack = tasks.register<PackReader>("pack${variant.name.replaceFirstChar(Char::uppercase)}Reader") {
            dependsOn(":serious_python_android:preBuild") // makes the zips
            val made = project(":serious_python_android").file("src/main/assets")
            zips.from(listOf("app", "sitepackages", "stdlib").map { made.resolve("$it.zip") })
            script = file("../../scripts/pack_reader.py")
            build = file("../../build")
        }
        variant.sources.assets?.addGeneratedSourceDirectory(pack, PackReader::out)
    }
}

flutter {
    source = "../.."
}
