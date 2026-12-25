#!/usr/bin/env bash
# Runs the CI steps on a Mac in the local network; the GitHub CI does not build on macOS.
#
#   scripts/mac-build.sh
#
# Copies the working tree (without git-ignored files) to ~/ci/easy-erechnung on the Mac
# and runs the same Gradle steps as .github/workflows/build.yml.
#
# The target is the SSH host "macbuild" (configure it in ~/.ssh/config) or $MAC_BUILD_HOST.
# The Mac needs the Homebrew formulae openjdk@17 and openjdk@25.
set -euo pipefail

host="${MAC_BUILD_HOST:-macbuild}"
cd "$(dirname "$0")/.."

echo "== copying the working tree to $host"
# Deleted but not yet committed files are still listed by git, so skip what does not exist.
git ls-files -z --cached --others --exclude-standard |
  while IFS= read -r -d '' file; do
    if [[ -e "$file" ]]; then printf '%s\0' "$file"; fi
  done |
  tar --null -czf - -T - |
  ssh -o BatchMode=yes "$host" 'rm -rf ci/easy-erechnung && mkdir -p ci/easy-erechnung && tar -xzf - -C ci/easy-erechnung'

ssh -o BatchMode=yes "$host" 'bash -s' <<'REMOTE'
set -euo pipefail
cd "$HOME/ci/easy-erechnung"
export JAVA_TOOL_OPTIONS=-Djava.awt.headless=true

gradle() { ./gradlew --no-daemon --console=plain "$@"; }
use_java() {
  export JAVA_HOME="/opt/homebrew/opt/openjdk@$1/libexec/openjdk.jdk/Contents/Home"
  [[ -x "$JAVA_HOME/bin/java" ]] || { echo "openjdk@$1 is not installed" >&2; exit 1; }
}

for java in 17 25; do
  echo "== build, Java $java"
  use_java "$java"
  gradle clean test installDist
  gradle excelVorlage -PoutFile=build/ci/vorlage.xlsx
  gradle excelRechnungen -Pexcel=build/ci/vorlage.xlsx -PoutDir=build/ci/out
done

echo "== validators (Mustang, KoSIT, veraPDF)"
use_java 17
gradle pruefprogrammeLaden -Ptools=kosit,verapdf
gradle excelRechnungen -Pexcel=build/ci/vorlage.xlsx -PoutDir=build/ci/out -Pxrechnung -Pkosit -Pverapdf
echo "== OK"
REMOTE
