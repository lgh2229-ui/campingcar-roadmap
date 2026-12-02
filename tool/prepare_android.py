from pathlib import Path
p = Path('android/app/src/main/AndroidManifest.xml')
s = p.read_text(encoding='utf-8')

# Release builds need explicit network access. Android 13+ advertising ID
# permission is also required because this app keeps Google Mobile Ads enabled.
required_permissions = [
    'android.permission.INTERNET',
    'android.permission.ACCESS_NETWORK_STATE',
    'android.permission.ACCESS_FINE_LOCATION',
    'android.permission.ACCESS_COARSE_LOCATION',
    'android.permission.CAMERA',
    'com.google.android.gms.permission.AD_ID',
    'android.permission.POST_NOTIFICATIONS',
]
manifest_tag = '<manifest xmlns:android="http://schemas.android.com/apk/res/android">'
if manifest_tag in s:
    lines = []
    for permission in required_permissions:
        if permission not in s:
            lines.append(f'    <uses-permission android:name="{permission}" />')
    if lines:
        s = s.replace(manifest_tag, manifest_tag + '\n' + '\n'.join(lines), 1)

# Android 11+ package visibility for the TMAP, Kakao Map and Naver Map
# URL schemes. Flutter's default manifest may ALREADY have a <queries> block
# for PROCESS_TEXT, so append our entries to it instead of skipping them.
navigation_queries = """        <intent><action android:name="android.intent.action.VIEW" /><data android:scheme="tmap" /></intent>
        <intent><action android:name="android.intent.action.VIEW" /><data android:scheme="kakaomap" /></intent>
        <intent><action android:name="android.intent.action.VIEW" /><data android:scheme="nmap" /></intent>
"""
if 'android:scheme="tmap"' not in s or 'android:scheme="nmap"' not in s:
    if '</queries>' in s:
        s = s.replace('</queries>', navigation_queries + '    </queries>', 1)
    else:
        s = s.replace('<application', '    <queries>\\n' + navigation_queries + '    </queries>\\n    <application', 1)

s = s.replace('android:label="campingcar_roadmap"', 'android:label="캠핑카족 로드맵"')

# Google Mobile Ads metadata is added only when the plugin is enabled.
if 'google_mobile_ads:' in Path('pubspec.yaml').read_text(encoding='utf-8') and 'com.google.android.gms.ads.APPLICATION_ID' not in s:
    marker = '<application'
    start = s.find(marker)
    end = s.find('>', start)
    if start >= 0 and end >= 0:
        metadata = '''\n        <meta-data\n            android:name="com.google.android.gms.ads.APPLICATION_ID"\n            android:value="ca-app-pub-4393751265116181~3875944017" />'''
        s = s[:end + 1] + metadata + s[end + 1:]
# This app only reads location while the UI is in use; it does not run continuous
# background location tracking. geolocator may contribute an FGS location service
# through manifest merging, so explicitly remove that service and its FGS permissions.
if 'xmlns:tools=' not in s:
    s = s.replace('<manifest xmlns:android="http://schemas.android.com/apk/res/android">', '<manifest xmlns:android="http://schemas.android.com/apk/res/android" xmlns:tools="http://schemas.android.com/tools">', 1)
# Google Play Photos and Videos policy: image_picker uses the Android system
# Photo Picker for user-selected images. No broad media-library permission is
# needed. Remove permissions possibly contributed by transitive plugins too.
# 'tools:node=remove' acts during Gradle manifest merging, not at runtime.
for permission in [
    'android.permission.READ_MEDIA_IMAGES',
    'android.permission.READ_MEDIA_VIDEO',
    'android.permission.READ_MEDIA_VISUAL_USER_SELECTED',
    'android.permission.READ_EXTERNAL_STORAGE',
    'android.permission.WRITE_EXTERNAL_STORAGE',
]:
    remove_permission = f'    <uses-permission android:name="{permission}" tools:node="remove" />'
    if remove_permission not in s:
        s = s.replace('<application', remove_permission + '\n    <application', 1)

for permission in ['android.permission.FOREGROUND_SERVICE_LOCATION', 'android.permission.FOREGROUND_SERVICE']:
    remove_permission = f'    <uses-permission android:name="{permission}" tools:node="remove" />'
    if remove_permission not in s:
        s = s.replace('<application', remove_permission + '\n    <application', 1)
remove_service = '''        <service\n            android:name="com.baseflow.geolocator.GeolocatorLocationService"\n            tools:node="remove" />\n'''
if 'android:name="com.baseflow.geolocator.GeolocatorLocationService"' not in s:
    s = s.replace('<application', '<application', 1)
    app_end = s.find('>', s.find('<application'))
    s = s[:app_end + 1] + '\n' + remove_service + s[app_end + 1:]

p.write_text(s, encoding='utf-8')

# Google Play 2026 target requirement: ensure API 36 where Flutter template allows it.
# Also use a permanent applicationId. Keep generated namespace unchanged so
# MainActivity continues to resolve normally.
for gradle_name in ['android/app/build.gradle.kts', 'android/app/build.gradle']:
    gp = Path(gradle_name)
    if not gp.exists():
        continue
    g = gp.read_text(encoding='utf-8')
    # Naver's native Maps SDK requires Android API level 23 or newer.
    g = g.replace('minSdk = flutter.minSdkVersion', 'minSdk = 23')
    g = g.replace('minSdkVersion flutter.minSdkVersion', 'minSdkVersion 23')
    g = g.replace('compileSdk = flutter.compileSdkVersion', 'compileSdk = 36')
    g = g.replace('targetSdk = flutter.targetSdkVersion', 'targetSdk = 36')
    g = g.replace('compileSdkVersion flutter.compileSdkVersion', 'compileSdkVersion 36')
    g = g.replace('targetSdkVersion flutter.targetSdkVersion', 'targetSdkVersion 36')
    # flutter_local_notifications requires Java 8+ core library desugaring.
    if gradle_name.endswith('.kts'):
        compile_marker = '    compileOptions {\n'
        if compile_marker in g and 'isCoreLibraryDesugaringEnabled = true' not in g:
            g = g.replace(compile_marker, compile_marker + '        isCoreLibraryDesugaringEnabled = true\n', 1)
        if 'coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:' not in g:
            g += '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")\n}\n'
    else:
        compile_marker = '    compileOptions {\n'
        if compile_marker in g and 'coreLibraryDesugaringEnabled true' not in g:
            g = g.replace(compile_marker, compile_marker + '        coreLibraryDesugaringEnabled true\n', 1)
        if "coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:" not in g:
            g += "\ndependencies {\n    coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.1.5'\n}\n"
    g = g.replace('applicationId = "kr.co.campingcarroadmap.campingcar_roadmap"', 'applicationId = "kr.co.campingcarroadmap.app"')
    g = g.replace("applicationId 'kr.co.campingcarroadmap.campingcar_roadmap'", "applicationId 'kr.co.campingcarroadmap.app'")
    g = g.replace('applicationId "kr.co.campingcarroadmap.campingcar_roadmap"', 'applicationId "kr.co.campingcarroadmap.app"')
    if gradle_name.endswith('.kts'):
        marker = '    buildTypes {\n'
        if marker in g and 'storeFile = file(System.getProperty("user.home") + "/.android/debug.keystore")' not in g:
            signing = '''    signingConfigs {\n        getByName("debug") {\n            storeFile = file(System.getProperty("user.home") + "/.android/debug.keystore")\n            storePassword = "android"\n            keyAlias = "androiddebugkey"\n            keyPassword = "android"\n        }\n    }\n\n'''
            g = g.replace(marker, signing + marker, 1)
    else:
        marker = '    buildTypes {\n'
        if marker in g and "storeFile file(System.getProperty('user.home') + '/.android/debug.keystore')" not in g:
            signing = '''    signingConfigs {\n        debug {\n            storeFile file(System.getProperty('user.home') + '/.android/debug.keystore')\n            storePassword 'android'\n            keyAlias 'androiddebugkey'\n            keyPassword 'android'\n        }\n    }\n\n'''
            g = g.replace(marker, signing + marker, 1)
    # ML Kit Flutter plugin references all five script implementations.
    # Include each native dependency to resolve R8 missing classes without
    # disabling shrinking or suppressing missing-class diagnostics.
    if 'google_mlkit_text_recognition:' in Path('pubspec.yaml').read_text(encoding='utf-8'):
        for script in ['korean', 'chinese', 'devanagari', 'japanese']:
            artifact = f'com.google.mlkit:text-recognition-{script}:16.0.1'
            if artifact not in g:
                if gradle_name.endswith('.kts'):
                    g += f'\ndependencies {{\n    implementation("{artifact}")\n}}\n'
                else:
                    g += f"\ndependencies {{\n    implementation '{artifact}'\n}}\n"
    gp.write_text(g, encoding='utf-8')
