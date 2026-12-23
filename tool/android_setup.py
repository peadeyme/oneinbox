"""Prepares the Android project that `flutter create` generated:
permissions, the services some plugins need, the activity type, Java desugaring,
release signing with the debug key (so the APK installs), and the app name."""
import pathlib, re

root = pathlib.Path('android/app')
manifest = root / 'src/main/AndroidManifest.xml'
m = manifest.read_text()

perms = [
    'android.permission.INTERNET',
    'android.permission.RECORD_AUDIO',
    'android.permission.CAMERA',
    'android.permission.READ_MEDIA_IMAGES',
    'android.permission.READ_MEDIA_VIDEO',
    'android.permission.READ_MEDIA_AUDIO',
    'android.permission.READ_EXTERNAL_STORAGE',
    'android.permission.POST_NOTIFICATIONS',
    'android.permission.FOREGROUND_SERVICE',
    'android.permission.FOREGROUND_SERVICE_DATA_SYNC',
    'android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK',
    'android.permission.WAKE_LOCK',
    'android.permission.USE_BIOMETRIC',
    'android.permission.VIBRATE',
]
lines = ''.join(f'    <uses-permission android:name="{p}"/>\n' for p in perms if p not in m)
m = m.replace('<application', lines + '    <application', 1)

services = '''
        <service android:name="com.pravera.flutter_foreground_task.service.ForegroundService"
            android:foregroundServiceType="dataSync" android:exported="false" />
        <service android:name="com.ryanheise.audioservice.AudioService"
            android:foregroundServiceType="mediaPlayback" android:exported="true">
            <intent-filter><action android:name="android.media.browse.MediaBrowserService" /></intent-filter>
        </service>
        <receiver android:name="com.ryanheise.audioservice.MediaButtonReceiver" android:exported="true">
            <intent-filter><action android:name="android.intent.action.MEDIA_BUTTON" /></intent-filter>
        </receiver>
        <service android:label="Inzo" android:name="notification.listener.service.NotificationListener"
            android:permission="android.permission.BIND_NOTIFICATION_LISTENER_SERVICE" android:exported="true">
            <intent-filter><action android:name="android.service.notification.NotificationListenerService" /></intent-filter>
        </service>
'''
if 'flutter_foreground_task' not in m:
    m = m.replace('</application>', services + '    </application>', 1)

# Payment return link (inzo://paid?...) opens the app; handled by app_links, so
# Flutter's own deep-link routing is turned off.
deeplink = '''
            <meta-data android:name="flutter_deeplinking_enabled" android:value="false" />
            <intent-filter>
                <action android:name="android.intent.action.VIEW" />
                <category android:name="android.intent.category.DEFAULT" />
                <category android:name="android.intent.category.BROWSABLE" />
                <data android:scheme="inzo" />
            </intent-filter>
'''
if 'android:scheme="inzo"' not in m:
    m = m.replace('</activity>', deeplink + '        </activity>', 1)
# url_launcher on Android 11+: allow opening web pages and email
links = '''    <queries>
        <intent><action android:name="android.intent.action.VIEW" /><data android:scheme="https" /></intent>
        <intent><action android:name="android.intent.action.SENDTO" /><data android:scheme="mailto" /></intent>
        <intent><action android:name="android.speech.RecognitionService" /></intent>
    </queries>
'''
if 'android:scheme="https"' not in m:
    m = m.replace('<application', links + '    <application', 1)
# 0.83: the app's data (chats, the shop, keys) never goes into Google's cloud backup or a phone-to-phone copy
if 'inzo_no_backup' not in m:
    m = re.sub(r'\s*android:(allowBackup|fullBackupContent|dataExtractionRules)="[^"]*"', '', m)
    m = m.replace('<application', '<application android:allowBackup="false" android:fullBackupContent="false" android:dataExtractionRules="@xml/inzo_no_backup"'
                  ' tools:replace="android:allowBackup,android:fullBackupContent,android:dataExtractionRules"', 1)
    if 'xmlns:tools' not in m:
        m = m.replace('<manifest ', '<manifest xmlns:tools="http://schemas.android.com/tools" ', 1)
xml = root / 'src/main/res/xml'
xml.mkdir(parents=True, exist_ok=True)
(xml / 'inzo_no_backup.xml').write_text('''<?xml version="1.0" encoding="utf-8"?>
<data-extraction-rules>
    <cloud-backup><exclude domain="root" path="." /><exclude domain="file" path="." /><exclude domain="database" path="." /><exclude domain="sharedpref" path="." /><exclude domain="external" path="." /></cloud-backup>
    <device-transfer><exclude domain="root" path="." /><exclude domain="file" path="." /><exclude domain="database" path="." /><exclude domain="sharedpref" path="." /><exclude domain="external" path="." /></device-transfer>
</data-extraction-rules>
''')
m = re.sub(r'android:label="[^"]*"', 'android:label="Inzo"', m, count=1)
# videos can keep playing in a small floating window (picture-in-picture)
if 'supportsPictureInPicture' not in m:
    m = re.sub(r'(<activity\b)', r'\1 android:supportsPictureInPicture="true" android:resizeableActivity="true"', m, count=1)
# K2: home-screen widgets (tool/android/widgets): providers, layouts, and their receivers
import shutil
wsrc = pathlib.Path('tool/android/widgets')
widgets = [('InzoWaitingWidget', 'inzo_waiting_info'), ('InzoListWidget', 'inzo_list_info'),
           ('InzoAssistantWidget', 'inzo_assistant_info'), ('InzoTodayWidget', 'inzo_today_info')]
if wsrc.exists() and 'InzoWaitingWidget' not in m:
    rec = ''
    for name, info in widgets:
        extra = '<action android:name="com.peadey.inzo.CONFIRM_RECEIPT" />' if name == 'InzoTodayWidget' else ''
        rec += f'''
        <receiver android:name="com.peadey.inzo.{name}" android:exported="false" android:label="Inzo">
            <intent-filter><action android:name="android.appwidget.action.APPWIDGET_UPDATE" />{extra}</intent-filter>
            <meta-data android:name="android.appwidget.provider" android:resource="@xml/{info}" />
        </receiver>
'''
    m = m.replace('</application>', rec + '    </application>', 1)
    for sub in ('layout', 'xml', 'drawable'):
        dst = root / 'src/main/res' / sub
        dst.mkdir(parents=True, exist_ok=True)
        for f in (wsrc / 'res' / sub).glob('*.xml'):
            shutil.copy(f, dst / f.name)
    kt_dir = next(root.rglob('MainActivity.kt')).parent
    shutil.copy(wsrc / 'InzoWidgets.kt', kt_dir / 'InzoWidgets.kt')
manifest.write_text(m)

# local_auth needs a FragmentActivity; just_audio_background needs an AudioService activity -> both:
for kt in root.rglob('MainActivity.kt'):
    s = kt.read_text()
    s = s.replace('import io.flutter.embedding.android.FlutterActivity', 'import com.ryanheise.audioservice.AudioServiceFragmentActivity')
    s = re.sub(r':\s*FlutterActivity\s*\(\s*\)', ': AudioServiceFragmentActivity()', s)
    kt.write_text(s)

gradle = root / 'build.gradle.kts'
if gradle.exists():
    g = gradle.read_text()
    if 'isCoreLibraryDesugaringEnabled' not in g:
        g = g.replace('compileOptions {', 'compileOptions {\n        isCoreLibraryDesugaringEnabled = true', 1)
    if 'desugar_jdk_libs' not in g:
        g += '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n'
    g = re.sub(r'minSdk\s*=\s*flutter\.minSdkVersion', 'minSdk = 24', g)
    gradle.write_text(g)
else:
    g = (root / 'build.gradle').read_text()
    if 'coreLibraryDesugaringEnabled' not in g:
        g = g.replace('compileOptions {', 'compileOptions {\n        coreLibraryDesugaringEnabled true', 1)
        g += '\ndependencies {\n    coreLibraryDesugaring "com.android.tools:desugar_jdk_libs:2.1.4"\n}\n'
    g = re.sub(r'minSdkVersion\s+flutter\.minSdkVersion', 'minSdkVersion 24', g)
    (root / 'build.gradle').write_text(g)

# 0.82.1: the release build shrinks the code (R8) and dropped constructors that Android's own
# libraries call by name. WorkManager (home-screen widgets) then crashed before the app opened:
# «Failed to create an instance of androidx.work.impl.WorkDatabase». Flutter reads this file itself.
rules = root / 'proguard-rules.pro'
old = rules.read_text() if rules.exists() else ''
if 'androidx.room.RoomDatabase' not in old:
    rules.write_text(old + '''
-keep class * extends androidx.room.RoomDatabase { <init>(); }
-keep class * extends androidx.work.InputMerger { <init>(); }
-keep class * extends androidx.work.ListenableWorker { <init>(...); }
-keep class * implements androidx.startup.Initializer { <init>(); }
''')
print('android setup done')
