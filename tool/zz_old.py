import sys
sys.path.insert(0, "tool")
import instabox_android_e2e as t
from pathlib import Path
r = t.Runner(); box = sys.argv[1]
r.exec_box(box, f"mkdir -p {t.BOX_STAGE_DIR}", timeout=60)
r.run(["instabox", "cp", "-p", sys.argv[2], f"{box}:{t.BOX_STAGE_DIR}/old.apk"], timeout=120)
print(r.exec_box(box, f"adb install -r -d {t.BOX_STAGE_DIR}/old.apk", check=False, timeout=170).stdout)
print(t.get_installed_package_info(r, box))
t.clean_environment(r, box, suspend=True)
