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
    afterEvaluate {
        if (project.plugins.hasPlugin("com.android.library") || project.plugins.hasPlugin("com.android.application")) {
            val android = project.extensions.getByType(com.android.build.gradle.BaseExtension::class.java)
            
            // Fix dla namespace w starych paczkach
            if (android.namespace == null) {
                android.namespace = "com.fijkplayer.fixed"
            }
            
            // Fix dla usuwania package="..." z Manifestu w locie
            android.sourceSets.forEach { sourceSet ->
                val manifestFile = sourceSet.manifest.srcFile
                if (manifestFile.exists()) {
                    val content = manifestFile.readText()
                    if (content.contains("package=\"com.befovy.fijkplayer\"")) {
                        manifestFile.writeText(content.replace("package=\"com.befovy.fijkplayer\"", ""))
                    }
                }
            }
        }
    }
}

subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
