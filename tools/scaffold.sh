#!/usr/bin/env bash
# Generates the native platform folders and applies app-specific patches.
# Usage: tools/scaffold.sh android,ios,windows,web
set -euo pipefail
PLATFORMS="${1:-android}"

flutter create --project-name calculator --org com.solarplanner --platforms="$PLATFORMS" --no-pub .
rm -f test/widget_test.dart

if [[ "$PLATFORMS" == *android* ]]; then
python3 - <<'PY'
import re, os

# ---- manifest: internet access, link opening, app name ----
p = 'android/app/src/main/AndroidManifest.xml'
s = open(p, encoding='utf-8').read()
s = re.sub(r'android:label="[^"]*"', 'android:label="Solar Planner"', s, count=1)
extra = '''
    <uses-permission android:name="android.permission.INTERNET"/>
    <uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES"/>
    <uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION"/>
    <uses-permission android:name="android.permission.ACCESS_FINE_LOCATION"/>
    <uses-permission android:name="android.permission.CAMERA"/>
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
    <uses-permission android:name="android.permission.READ_MEDIA_IMAGES"/>
    <uses-permission android:name="android.permission.READ_MEDIA_VIDEO"/>
    <uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE" android:maxSdkVersion="32"/>
    <uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE" android:maxSdkVersion="28"/>
    <queries>
        <intent>
            <action android:name="android.intent.action.VIEW"/>
            <data android:scheme="https"/>
        </intent>
    </queries>'''
if 'android.permission.ACCESS_COARSE_LOCATION' not in s:
    s = re.sub(r'(<manifest[^>]*>)', lambda m: m.group(1) + extra, s, count=1)
open(p, 'w', encoding='utf-8').write(s)

# ---- signing: one fixed key for every build so updates install over old versions ----
kts = 'android/app/build.gradle.kts'
groovy = 'android/app/build.gradle'
if os.path.exists(kts):
    with open(kts, 'a', encoding='utf-8') as f:
        f.write('''

android {
    signingConfigs {
        getByName("debug") {
            storeFile = rootProject.file("../signing/debug.keystore")
            storePassword = "android"
            keyAlias = "androiddebugkey"
            keyPassword = "android"
        }
    }
}
''')
elif os.path.exists(groovy):
    s = open(groovy, encoding='utf-8').read()
    s = s.replace('android {\n', """android {
    signingConfigs {
        debug {
            storeFile rootProject.file('../signing/debug.keystore')
            storePassword 'android'
            keyAlias 'androiddebugkey'
            keyPassword 'android'
        }
    }
""", 1)
    open(groovy, 'w', encoding='utf-8').write(s)
else:
    raise SystemExit('No android/app/build.gradle(.kts) found')

# Lint's vital check crashes on the image_picker plugin's Java (a lint tool bug); skip that one task.
LINT_OFF_KTS = '''

allprojects {
    tasks.matching { it.name.startsWith("lintVital") }.configureEach { enabled = false }
}
'''
LINT_OFF_GROOVY = """

allprojects {
    tasks.matching { it.name.startsWith('lintVital') }.configureEach { enabled = false }
}
"""
if os.path.exists('android/build.gradle.kts'):
    with open('android/build.gradle.kts', 'a', encoding='utf-8') as f:
        f.write(LINT_OFF_KTS)
elif os.path.exists('android/build.gradle'):
    with open('android/build.gradle', 'a', encoding='utf-8') as f:
        f.write(LINT_OFF_GROOVY)
print('android patched')
PY
fi

if [[ "$PLATFORMS" == *windows* ]]; then
python3 - <<'PYWIN'
p = 'windows/runner/main.cpp'
s = open(p, encoding='utf-8').read()
anchor = '  window.SetQuitOnClose(true);'
if 'SW_MAXIMIZE' not in s and anchor in s:
    s = s.replace(anchor, anchor + '\n  // Open full screen: the app fills the whole desktop window.\n  ::ShowWindow(window.GetHandle(), SW_MAXIMIZE);', 1)
    open(p, 'w', encoding='utf-8').write(s)
    print('windows: maximised on launch')
else:
    print('windows: anchor not found, template window size kept')
PYWIN
fi

if [[ "$PLATFORMS" == *web* ]]; then
  sed -i.bak 's#<title>calculator</title>#<title>Solar Planner \& Calculator</title>#' web/index.html || true
fi

if [[ "$PLATFORMS" == *ios* ]]; then
python3 - <<'PY'
p = 'ios/Runner/Info.plist'
s = open(p, encoding='utf-8').read()
keys = {
    'NSLocationWhenInUseUsageDescription': 'Your location is used to show local sunlight, tariffs and the right grid.',
    'NSCameraUsageDescription': 'The camera is used to photograph the roof and meter for the site survey.',
    'NSPhotoLibraryUsageDescription': 'Photos are used to attach roof pictures, bills and reports.',
    'NSPhotoLibraryAddUsageDescription': 'Reports and photos are saved to your photo library.',
}
add = ''.join('\t<key>%s</key>\n\t<string>%s</string>\n' % (k, v) for k, v in keys.items() if k not in s)
if add:
    s = s.replace('</dict>\n</plist>', add + '</dict>\n</plist>')
    open(p, 'w', encoding='utf-8').write(s)

# permission_handler on iOS only works for permissions compiled in with these macros.
pod = 'ios/Podfile'
import os
ps = open(pod, encoding='utf-8').read() if os.path.exists(pod) else ''
hook = 'flutter_additional_ios_build_settings(target)'
if not os.path.exists(pod):
    print('ios: no Podfile yet, permission macros not applied')
elif 'PERMISSION_CAMERA=1' not in ps and hook in ps:
    block = (hook + "\n"
        "      target.build_configurations.each do |config|\n"
        "        config.build_settings['GCC_PREPROCESSOR_DEFINITIONS'] ||= [\n"
        "          '$(inherited)',\n"
        "          'PERMISSION_CAMERA=1',\n"
        "          'PERMISSION_PHOTOS=1',\n"
        "          'PERMISSION_LOCATION=1',\n"
        "          'PERMISSION_NOTIFICATIONS=1',\n"
        "        ]\n"
        "      end")
    ps = ps.replace(hook, block, 1)
    open(pod, 'w', encoding='utf-8').write(ps)
PY
fi
