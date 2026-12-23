# Dorada Android okvira koji napravi `flutter create`: naziv, dozvole, minSdk.
import re, pathlib
root = pathlib.Path(__file__).resolve().parent.parent / 'android'
man = root / 'app/src/main/AndroidManifest.xml'
s = man.read_text()
s = re.sub(r'android:label="[^"]*"', 'android:label="ZG Tram/Bus"', s, count=1)
perms = ''.join('    <uses-permission android:name="android.permission.%s"/>\n' % p for p in ['INTERNET', 'ACCESS_NETWORK_STATE', 'ACCESS_FINE_LOCATION', 'ACCESS_COARSE_LOCATION'] if p not in s)
s = s.replace('<application', perms + '    <application', 1) if perms else s
q = '''        <intent>
            <action android:name="android.intent.action.VIEW" />
            <data android:scheme="https" />
        </intent>
'''
if '<queries>' in s:
    s = s.replace('<queries>', '<queries>\n' + q, 1)
else:
    s = s.replace('</manifest>', '    <queries>\n' + q + '    </queries>\n</manifest>')
man.write_text(s)
for name in ['app/build.gradle.kts', 'app/build.gradle']:
    g = root / name
    if not g.exists():
        continue
    t = g.read_text()
    t = re.sub(r'minSdk(Version)?\s*=?\s*flutter\.minSdkVersion', lambda m: 'minSdk = 24' if name.endswith('.kts') else 'minSdkVersion 24', t)
    g.write_text(t)
    print('patched', name)
print(s)
