plugins {
    id("com.android.application") version "9.2.0"
    id("org.jetbrains.kotlin.plugin.compose") version "2.3.10"
}
android {
    namespace = "dev.obsidianx.play"
    compileSdk = 37
    defaultConfig {
        applicationId = "dev.obsidianx.play"
        minSdk = 26
        targetSdk = 37
        testInstrumentationRunner = "dev.obsidianx.play.BridgeTest"
        versionCode = 1504
        versionName = "1.1504-pre"
    }
    buildFeatures { compose = true; buildConfig = true }
    sourceSets.named("main") {
        assets.srcDir("build/generated/pojav/assets")
        jniLibs.srcDir("build/generated/pojav/jni")
    }
    packaging.jniLibs { useLegacyPackaging = true; keepDebugSymbols += "**/*.so" }
    androidResources.noCompress += "oxjre"
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}
dependencies {
    implementation(platform("androidx.compose:compose-bom:2025.10.01"))
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-core")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.activity:activity-compose:1.11.0")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.9.4")
    implementation("androidx.lifecycle:lifecycle-viewmodel-ktx:2.9.4")
    implementation("androidx.datastore:datastore-preferences:1.1.7")
    implementation("androidx.core:core-ktx:1.17.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.2")
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
    implementation("dnsjava:dnsjava:3.6.3")
    implementation("com.google.zxing:core:3.5.3")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20250517")
}

val prepareRuntime by tasks.registering(Exec::class) {
    workingDir(rootDir)
    inputs.files(rootProject.files("prepare_runtime.py","RUNTIME.md","Pojav-LICENSE"))
    outputs.dir(layout.buildDirectory.dir("generated/pojav"))
    commandLine(if (System.getProperty("os.name").startsWith("Windows")) "python" else "python3", "prepare_runtime.py")
}
tasks.named("preBuild") { dependsOn(prepareRuntime) }
