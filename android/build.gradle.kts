plugins {
    id("com.android.library")
}

group = "com.devsolux.isengine"
version = "1.0.0"

android {
    namespace = "com.devsolux.isengine"
    compileSdk = 36

    defaultConfig {
        minSdk = 27
        consumerProguardFiles("consumer-rules.pro")
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    // A library's targetSdk only affects its own lint checks and tests; the
    // consuming application sets the targetSdk it ships with.
    lint {
        targetSdk = 36
        abortOnError = true
        warningsAsErrors = true
    }

    testOptions {
        targetSdk = 36
    }
}

dependencies {
    implementation("com.google.ar:core:1.54.0")
    implementation("com.microsoft.onnxruntime:onnxruntime-android:1.30.0")
    testImplementation("junit:junit:4.13.2")
}
