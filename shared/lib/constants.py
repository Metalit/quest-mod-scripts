from lib.util import log

from json import loads
from os import getenv
from pathlib import Path

PROJECT_PATH = Path.cwd()
MOD_JSON_PATH = PROJECT_PATH / "mod.json"
MOD_TEMPLATE_PATH = PROJECT_PATH / "mod.template.json"
QPM_JSON_PATH = PROJECT_PATH / "qpm2.json"
QPM_SHARED_PATH = PROJECT_PATH / "qpm2.shared.json"

DEFAULT_APP = "com.beatgames.beatsaber"


def find_ndk() -> Path:
    try:
        if (txt_ndk := PROJECT_PATH / "ndkpath.txt").exists():
            return Path(txt_ndk.read_text().strip())
        elif env_ndk := getenv("ANDROID_NDK_HOME"):
            return Path(env_ndk)
        elif env_ndk := getenv("ANDROID_NDK_LATEST_HOME"):
            return Path(env_ndk)
    except:
        pass
    log("Error: Android NDK not found")
    log("Set ndkpath.txt or ANDROID_NDK_HOME")
    exit(1)


def find_llvm_prebuilts() -> Path:
    base_path = find_ndk() / "toolchains" / "llvm" / "prebuilt"
    for child in base_path.iterdir():
        return child / "bin"
    log("Error: Android NDK toolchains/llvm/prebuilt directory was empty")
    exit(1)


def get_mod_data(app_id: str = DEFAULT_APP, folder: str = "") -> str:
    return f"/sdcard/ModData/{app_id}/{folder}"


def get_mod_id() -> str:
    if not QPM_JSON_PATH.exists():
        log("Error: qpm.json not found")
        exit(1)
    qpm_json = loads(QPM_JSON_PATH.read_text())
    mod_id = qpm_json.get("id")
    if mod_id is None:
        log("Error: mod id not found")
        exit(1)
    return mod_id


def get_binary_name() -> str:
    if not QPM_JSON_PATH.exists():
        log("Error: qpm2.json not found")
        exit(1)
    qpm_json = loads(QPM_JSON_PATH.read_text())
    binaries = qpm_json.get("workspace", {}).get("outBinaries", [])
    if len(binaries) == 1:
        return Path(binaries[0]).name
    mod_id = qpm_json.get("id")
    if mod_id is None:
        log("Error: mod id not found")
        exit(1)
    # QPM has no specific handling for spaces anymore
    if " " in mod_id:
        log("Error: binary name cannot be inferred")
        exit(1)
    # Other things could also make this invalid, but that's a massive pain to check
    return f"lib{mod_id}.so"


__all__ = [
    "PROJECT_PATH",
    "MOD_JSON_PATH",
    "MOD_TEMPLATE_PATH",
    "QPM_JSON_PATH",
    "QPM_SHARED_PATH",
    "DEFAULT_APP",
    "find_ndk",
    "find_llvm_prebuilts",
    "get_mod_data",
    "get_mod_id",
    "get_binary_name",
]
