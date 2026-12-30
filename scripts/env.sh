# Sourced by the other scripts. The newest SDK needs full Xcode for SwiftUI macros;
# with only the Command Line Tools we use an older installed SDK that does not.
if [ -z "${SDKROOT:-}" ] && ! xcodebuild -version >/dev/null 2>&1; then
  for v in 26.5 26 15.2; do
    s="/Library/Developer/CommandLineTools/SDKs/MacOSX$v.sdk"
    if [ -d "$s" ]; then export SDKROOT="$s"; break; fi
  done
fi
