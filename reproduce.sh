#!/usr/bin/env bash
# Builds ReproducerApp's Android debug app twice: once as it stands, then with a Gradle init script that sets
# the library's Gradle project build directory (layout.buildDirectory) to a folder outside the package, as a
# build may do to keep its outputs elsewhere.
# Exit 1 while the first build passes and the second fails because the library's CMake build does not find the
# codegen output Gradle generated in the build directory it was given; 0 once both pass; 2 when another step fails.
set -u

library=react-native-svg  # the npm package, which names its Gradle project
build_minutes="${BUILD_MINUTES:-40}"

fail_step() {
  echo "step failed: $1"
  exit 2
}

native_path() {
  if command -v cygpath > /dev/null; then cygpath -m "$1"; else printf '%s\n' "$1"; fi
}

# $1: the log file, $2..: gradlew arguments. Prints nothing; returns gradlew's status, 124 when the bound ends it.
build() {
  local log=$1
  shift
  (cd "${app}/android" && timeout --kill-after=60 "$((build_minutes * 60))" ./gradlew --no-daemon "$@" > "${log}" 2>&1)
}

here="$(cd "$(dirname "$0")" && pwd)" || fail_step "locating the reproducer"
app="${here}/ReproducerApp"

system="$(uname -sm)"
node_version="$(node --version 2>&1)" || fail_step "node --version: ${node_version}"
java_version="$(java -version 2>&1)" || fail_step "java -version: ${java_version}"
echo "${system}, node ${node_version}, ${java_version%%$'\n'*}"

install_output="$(cd "${app}" && yarn install --frozen-lockfile --non-interactive 2>&1)" ||
  { printf '%s\n' "${install_output}" | tail -n 20; fail_step "yarn install"; }
versions="$(cd "${app}" && node -p "require('react-native/package.json').version + ', ${library} ' + require('${library}/package.json').version" 2>&1)" ||
  fail_step "reading versions: ${versions}"
echo "react-native ${versions}"
lock_entry="$(grep -A2 "${library}@" "${app}/yarn.lock")" || fail_step "${library} is not in yarn.lock"
echo "${library} from: ${lock_entry##*resolved }"

relocated="${here}/relocated-build"
init="${here}/relocate-build-directory.gradle"
relocated_native="$(native_path "${relocated}")" || fail_step "naming the relocated folder"
init_native="$(native_path "${init}")" || fail_step "naming the init script"
cat > "${init}" << GRADLE
// Sets ${library}'s Gradle build directory outside its package.
gradle.beforeProject { project ->
  if (project.name == "${library}") {
    project.layout.buildDirectory.set(new File("${relocated_native}/${library}"))
  }
}
GRADLE

arguments=(:app:assembleDebug -PreactNativeArchitectures=arm64-v8a)
plain_log="${here}/build-as-it-stands.log"
relocated_log="${here}/build-relocated.log"

echo "== ./gradlew ${arguments[*]}"
build "${plain_log}" "${arguments[@]}"
plain=$?
tail -n 3 "${plain_log}"

echo "== ./gradlew ${arguments[*]} -I relocate-build-directory.gradle (${library}'s build directory: relocated-build/${library})"
build "${relocated_log}" clean > /dev/null 2>&1 || true
build "${relocated_log}" -I "${init_native}" "${arguments[@]}"
moved=$?
failures="$(grep -E "Task .*FAILED|fatal error: .* file not found|Cannot find source file" "${relocated_log}")"
# Paths print relative to the reproducer's folder, in either separator.
here_native="$(native_path "${here}")" || fail_step "naming the reproducer's folder"
failures="${failures//"${here_native}/"/}"
failures="${failures//"${here_native//\//\\}\\"/}"
[[ -z "${failures}" ]] || awk '!seen[$0]++ && shown++ < 8' <<< "${failures}"
tail -n 3 "${relocated_log}"
generated=""
if [[ -d "${relocated}/${library}/generated/source/codegen/jni" ]]; then
  generated="relocated-build/${library}/generated/source/codegen/jni"
fi
echo "codegen output in the relocated build directory: ${generated:-none}"

if ((plain == 124 || moved == 124)); then
  echo "SUMMARY: a build ran past ${build_minutes} minutes, so the run cannot tell"; exit 2
fi
if ((plain != 0)); then
  tail -n 30 "${plain_log}"
  echo "SUMMARY: the build as it stands fails, so the run cannot tell"; exit 2
fi
if ((moved == 0)); then
  echo "SUMMARY: both builds pass; exit 0"; exit 0
fi
if [[ -n "${generated}" ]] && grep -qE "fatal error: .* file not found|Cannot find source file" "${relocated_log}"; then
  echo "SUMMARY: with ${library}'s build directory moved, Gradle generates its codegen there and its CMake build does not find it; exit 1"; exit 1
fi
echo "SUMMARY: the relocated build fails another way, so the run cannot tell"; exit 2
