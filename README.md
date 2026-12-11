# rn-svg-relocated-build-directory

`bash reproduce.sh` builds `ReproducerApp`'s Android debug app (`./gradlew :app:assembleDebug -PreactNativeArchitectures=arm64-v8a`) twice: as it stands, then with a Gradle init script that sets react-native-svg's Gradle project build directory (`layout.buildDirectory`) to `relocated-build/react-native-svg`.

It needs `bash`, Node, Yarn 1, a JDK and the Android SDK. It exits 1 while the first build passes and the second fails because react-native-svg's CMake build does not find the codegen output Gradle generated in the build directory it was given, 0 once both pass, and 2 when another step fails.
