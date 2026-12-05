import os, subprocess

p12 = os.path.abspath("signing/endurance_release.p12")
out = subprocess.check_output(
    ["keytool", "-list", "-keystore", p12, "-storepass", "endurance123", "-storetype", "PKCS12"],
    text=True
)
alias = "1"
for line in out.splitlines():
    if "PrivateKeyEntry" in line:
        alias = line.split(",")[0].strip()
        break

if os.path.exists("android/app/build.gradle"):
    s = open("android/app/build.gradle").read()
    sig_block = f'''    signingConfigs {{
        release {{
            storeFile file("{p12}")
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

if os.path.exists("android/app/build.gradle.kts"):
    s = open("android/app/build.gradle.kts").read()
    sig_block = f'''    signingConfigs {{
        create("release") {{
            storeFile = file("{p12}")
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
print(f"Configured release signing with alias: {alias}")