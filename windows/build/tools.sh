# Sourced by the Windows packaging scripts on macOS and Git for Windows.
if [[ ${OS:-} == Windows_NT ]]; then
    python_cmd=(python.exe -X utf8)
    sha_cmd=(sha256sum)
else
    python_cmd=(python3)
    sha_cmd=(shasum -a 256)
fi
