import os
import subprocess

ks = os.path.abspath("signing/endurance_release.keystore")
if not os.path.exists(ks):
    raise FileNotFoundError(f"Keystore not found: {ks}")

res = subprocess.run(
    ["keytool", "-list", "-keystore", ks, "-storepass", "endurance123"],
    capture_output=True,
    text=True,
    check=True,
)

alias = "endurance"
for line in res.stdout.splitlines():
    if "PrivateKeyEntry" in line:
        alias = line.split(",")[0].strip()
        break

updated = False
if os.path.exists("android/app/build.gradle"):
    with open("android/app/build.gradle", "r", encoding="utf-8") as f:
        s = f.read()
    sig_block = (
        "    signingConfigs {\n"
        "        release {\n"
        f"            storeFile file(\"{ks}\")\n"
        "            storePassword \"endurance123\"\n"
        f"            keyAlias \"{alias}\"\n"
        "            keyPassword \"endurance123\"\n"
        "            storeType \"PKCS12\"\n"
        "        }\n"
        "    }\n"
        "    buildTypes {"
    )
    s = s.replace("    buildTypes {", sig_block, 1)
    s = s.replace("signingConfig signingConfigs.debug", "signingConfig signingConfigs.release")
    s = s.replace("signingConfig = signingConfigs.debug", "signingConfig = signingConfigs.release")
    if "signingConfigs.release" not in s:
        raise RuntimeError("Failed to configure release signing in android/app/build.gradle")
    with open("android/app/build.gradle", "w", encoding="utf-8") as f:
        f.write(s)
    updated = True

if os.path.exists("android/app/build.gradle.kts"):
    with open("android/app/build.gradle.kts", "r", encoding="utf-8") as f:
        s = f.read()
    sig_block = (
        "    signingConfigs {\n"
        "        create(\"release\") {\n"
        f"            storeFile = file(\"{ks}\")\n"
        "            storePassword = \"endurance123\"\n"
        f"            keyAlias = \"{alias}\"\n"
        "            keyPassword = \"endurance123\"\n"
        "            storeType = \"PKCS12\"\n"
        "        }\n"
        "    }\n"
        "    buildTypes {"
    )
    s = s.replace("    buildTypes {", sig_block, 1)
    s = s.replace("signingConfig = signingConfigs.getByName(\"debug\")", "signingConfig = signingConfigs.getByName(\"release\")")
    if "signingConfigs.getByName(\"release\")" not in s:
        raise RuntimeError("Failed to configure release signing in android/app/build.gradle.kts")
    with open("android/app/build.gradle.kts", "w", encoding="utf-8") as f:
        f.write(s)
    updated = True

if not updated:
    raise RuntimeError("Neither android/app/build.gradle nor android/app/build.gradle.kts found")

print(f"Configured release signing successfully with alias: {alias}")