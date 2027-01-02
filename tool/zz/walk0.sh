adb shell cmd package resolve-activity -c android.intent.category.LEANBACK_LAUNCHER $pkg 2>/dev/null | head -3
start --mock; sleep 45; alive start; shot start
down; shot d1; down; shot d2; right; shot r1; ok; sleep 3; shot ok; alive end
