import os, shutil, subprocess

ks = os.path.abspath("signing/endurance_release.keystore")
if not os.path.exists(ks):
    raise FileNotFoundError(f"Keystore not found: {ks}")

res = subprocess.run(
    ["keytool", "-list", "-keystore", ks, "-storepass", "endurance123"],
    capture_output=True, text=True
)
if res.returncode != 0:
    print("Converting legacy PKCS12 keystore via OpenSSL for Java 17 compatibility...")
    pem_tmp = ks + ".pem"
    ks_fixed = ks + ".fixed"
    conv = subprocess.run(
        ["openssl", "pkcs12", "-in", ks, "-legacy", "-passin", "pass:endurance123", "-nodes", "-out", pem_tmp],
        capture_output=True, text=True
    )
    if conv.returncode != 0:
        subprocess.run(
            ["openssl", "pkcs12", "-in", ks, "-provider", "legacy", "-provider", "default", "-passin", "pass:endurance123", "-nodes", "-out", pem_tmp],
            check=True
        )
    subprocess.run(
        ["openssl", "pkcs12", "-export", "-in", pem_tmp, "-out", ks_fixed, "-name", "endurance", "-passout", "pass:endurance123"],
        check=True
    )
    os.remove(pem_tmp)
    shutil.move(ks_fixed, ks)
    res = subprocess.run(
        ["keytool", "-list", "-keystore", ks, "-storepass", "endurance123"],
        capture_output=True, text=True, check=True
    )

alias = "endurance"
for line in res.stdout.splitlines():
    if "PrivateKeyEntry" in line:
        alias = line.split(",")[0].strip()
        break

updated = False
if os.path.exists("android/app/build.gradle"):
    s = open("android/app/build.gradle").read()
    sig_block = f'''    signingConfigs {{
        release {{
            storeFile file("{ks}")
            storePassword "endurance123"
            keyAlias "{alias}"
            keyPassword "endurance123"
            storeType "PKCS12"
        }}
    }}
    buildTypes {{'''
    s = s.replace("    buildTypes {", sig_block, 1)
    s = s.replace("signingConfig signingConfigs.debug", "signingConfig signingConfigs.release")
    s = s.replace("signingConfig = signingConfigs.debug", "signingConfig = signingConfigs.release")
    open("android/app/build.gradle", "w").write(s)
    updated = True

if os.path.exists("android/app/build.gradle.kts"):
    s = open("android/app/build.gradle.kts").read()
    sig_block = f'''    signingConfigs {{
        create("release") {{
            storeFile = file("{ks}")
            storePassword = "endurance123"
            keyAlias = "{alias}"
            keyPassword = "endurance123"
            storeType = "PKCS12"
        }}
    }}
    buildTypes {{'''
    s = s.replace("    buildTypes {", sig_block, 1)
    s = s.replace('signingConfig = signingConfigs.getByName("debug")', 'signingConfig = signingConfigs.getByName("release")')
    open("android/app/build.gradle.kts", "w").write(s)
    updated = True

if not updated:
    raise RuntimeError("Could not find android/app/build.gradle or build.gradle.kts")
print(f"Configured release signing successfully with alias: {alias}")