// Agora (and its iris helper) compile against android-31 by default, but their
// androidx deps need compileSdk 34+. This root extra is what their
// safeExtGet('compileSdkVersion', 31) reads, so raise it to 36 to match the app.
extra["compileSdkVersion"] = 36

// google-services is applied the old buildscript way (see below): its plugin
// marker is NOT served by the Gradle Plugin Portal (the portal 303-redirects
// it to Maven Central, where it 404s), but the real artifact IS on Google's
// Maven repo, so a buildscript classpath resolves it fine.
buildscript {
    repositories {
        google()
        mavenCentral()
    }
    dependencies {
        classpath("com.google.gms:google-services:4.4.2")
        classpath("com.android.tools.build:gradle:9.3.1")
    }
}

allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
