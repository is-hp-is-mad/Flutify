start() { adb shell am start -W -n $pkg/.MainActivity --ez enable-software-rendering true --es flutify_args "'$*'"; }
. tool/zz/walk7.sh
