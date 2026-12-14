allprojects {
    // 与 settings.gradle.kts 同一套规则：本机用阿里云镜像加速，
    // CI 的 runner 在境外，走镜像常超时（报 "error while downloading artifacts from the network"），
    // 所以 CI 上直连官方源。
    val onCi = !System.getenv("CI").isNullOrEmpty()
    repositories {
        if (!onCi) {
            maven("https://maven.aliyun.com/repository/google")
            maven("https://maven.aliyun.com/repository/public")
            maven("https://maven.aliyun.com/repository/gradle-plugin")
        }
        google()
        // 同 settings.gradle.kts：CI 上 Central 429 时先用 Google 的官方镜像。
        if (onCi) maven("https://maven-central.storage-download.googleapis.com/maven2/")
        mavenCentral()
        // 与 settings.gradle.kts 同理：官方源被限流（429）时用镜像兜底。
        if (onCi) {
            maven("https://maven.aliyun.com/repository/google")
            maven("https://maven.aliyun.com/repository/public")
        }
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
