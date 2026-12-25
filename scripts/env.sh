# What packaging the Python side and `flutter build` must agree on. Source it from the repository's root, and again
# after packaging for iOS, which writes the key below.
export SERIOUS_PYTHON_VERSION=3.14
export SERIOUS_PYTHON_APP="$PWD/build/python-app"
export SERIOUS_PYTHON_SITE_PACKAGES="$PWD/build/python-parts"
export SERIOUS_PYTHON_BUNDLE_ID=com.sanguity.app
# The files scripts/fetch_python.sh got and looked at, so that nothing is fetched unseen: where serious_python keeps what it has, and
# for Android, where it would ask for a newer one all the same, the folder to take them from
export FLET_CACHE_DIR="$PWD/build/python-fetched"
export SERIOUS_PYTHON_BUILD_DIST="$FLET_CACHE_DIR/android"
export SERIOUS_PYTHON_DART_BRIDGE_DIST="$FLET_CACHE_DIR/android"
# The iPhone's come signed, by those who build them (Appveyor Systems): without that signature, or with another's, there's no app
export SERIOUS_PYTHON_VERIFY_PROVIDER_SIGNATURES=require
export SERIOUS_PYTHON_EXPECTED_TEAM_ID=GXXRQJK434
# Changes when the packaged files do; without it Xcode keeps building with the old ones.
if [ -f build/.serious_python_spm_key ]; then
  SP_NATIVE_SET=$(cat build/.serious_python_spm_key)
  export SP_NATIVE_SET
fi
