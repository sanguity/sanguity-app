# What packaging the Python side and `flutter build` must agree on. Source it from the repository's root, and again
# after packaging for iOS, which writes the key below.
export SERIOUS_PYTHON_VERSION=3.14
export SERIOUS_PYTHON_APP="$PWD/build/python-app"
export SERIOUS_PYTHON_SITE_PACKAGES="$PWD/build/python-parts"
export SERIOUS_PYTHON_BUNDLE_ID=com.sanguity.app
# Changes when the packaged files do; without it Xcode keeps building with the old ones.
if [ -f build/.serious_python_spm_key ]; then
  SP_NATIVE_SET=$(cat build/.serious_python_spm_key)
  export SP_NATIVE_SET
fi
