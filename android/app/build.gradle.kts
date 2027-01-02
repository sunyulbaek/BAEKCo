plugins { id("com.android.application"); id("org.jetbrains.kotlin.android") }
val code = rootProject.file("version.txt").readText().trim().toInt()
android {
    namespace = "com.baekcode.baekco"
    compileSdk = 35
    defaultConfig { applicationId = "com.baekcode.baekco"; minSdk = 29; targetSdk = 35; versionCode = code; versionName = "1.$code" }
    signingConfigs {
        create("own") {
            val f = System.getenv("KEYSTORE")
            if (f != null) { storeFile = file(f); storeType = "PKCS12"; storePassword = System.getenv("KEYSTORE_PASSWORD"); keyAlias = "baekco"; keyPassword = storePassword }
        }
    }
    sourceSets["main"].assets.srcDir("../../shared")      // 맥과 함께 쓰는 서버 화면
    buildTypes { release { isMinifyEnabled = true; proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard.pro"); signingConfig = signingConfigs.getByName("own") } }
    compileOptions { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }
    kotlinOptions { jvmTarget = "17" }
    lint { checkReleaseBuilds = false }
}
dependencies { implementation("com.github.mwiede:jsch:0.2.21") }      // SSH (BSD)
