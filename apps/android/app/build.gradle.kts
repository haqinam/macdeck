plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
}

android {
    namespace = "com.roamresilient.macdeck"
    compileSdk = 36

    defaultConfig {
        applicationId = "com.roamresilient.macdeck"
        minSdk = 28
        targetSdk = 36
        versionCode = 1
        versionName = "1.0"
    }

    buildTypes {
        debug {
            // The person's own builds come with everything, so a test build never costs anyone their way into their Mac.
            buildConfigField("boolean", "INCLUDES_EVERYTHING", "true")
        }
        release {
            // `./gradlew assembleRelease -PincludesEverything=true` makes an optimized copy for testers.
            val includesEverything = providers.gradleProperty("includesEverything").getOrElse("false").toBoolean()
            buildConfigField("boolean", "INCLUDES_EVERYTHING", includesEverything.toString())
            if (includesEverything) signingConfig = signingConfigs.getByName("debug")
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"))
        }
    }

    buildFeatures {
        compose = true
        buildConfig = true
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    testOptions { unitTests.isReturnDefaultValues = true }
}

dependencies {
    implementation(platform("androidx.compose:compose-bom:2026.04.01"))
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-extended:1.7.8")
    implementation("androidx.activity:activity-compose:1.11.0")
    implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.9.4")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.9.4")
    implementation("androidx.window:window:1.5.1")
    implementation("com.squareup.okhttp3:okhttp:5.3.2")
    implementation("com.google.android.gms:play-services-code-scanner:16.1.0")
    implementation("com.android.billingclient:billing:8.0.0")
    constraints {
        implementation("androidx.fragment:fragment:1.8.9") {
            because("Google's libraries ask for one that is too old for registerForActivityResult")
        }
    }

    testImplementation("junit:junit:4.13.2")
    // Android's own org.json is only a stub in local tests.
    testImplementation("org.json:json:20250517")
}
