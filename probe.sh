set -uo pipefail
export MAESTRO_CLI_NO_ANALYTICS=1 MAESTRO_DRIVER_STARTUP_TIMEOUT=120000
adb shell settings put global hide_error_dialogs 1
adb install -r build/app/outputs/flutter-apk/app-release.apk
bash .maestro/setup.sh
dump() {
  echo "----- $1 -----"
  adb shell dumpsys activity activities | grep -E "topResumedActivity|mFocusedApp" | head -2
  adb shell dumpsys window | grep mCurrentFocus
  adb shell uiautomator dump /sdcard/ui.xml > /dev/null 2>&1 || echo no dump
  adb shell cat /sdcard/ui.xml | sed 's/<node/\n&/g' | grep -E 'text="[^"]|desc="[^"]|Edit|Switch|clickable="true"' |
    sed -E 's/ (index|resource-id|NAF|focusable|scrollable|long-clickable|password|selected|focused|enabled|drawing-order|display-id)="[^"]*"//g' | cut -c1-330
  adb shell rm -f /sdcard/ui.xml
}
sw() { # tap the first switch right of Biometric Lock, from the last dump
  adb shell uiautomator dump /sdcard/ui.xml > /dev/null 2>&1
  adb shell cat /sdcard/ui.xml > ui.xml
  python3 - <<'P'
import re,subprocess
x=open('ui.xml').read(); n=re.findall(r'<node[^>]*>',x)
b=lambda s:list(map(int,re.findall(r'\d+',re.search(r'bounds="([^"]*)"',s)[1])))
l=[b(s) for s in n if 'content-desc="Biometric Lock' in s][0]; y=(l[1]+l[3])//2
print('label',l)
c=[b(s) for s in n if 'clickable="true"' in s and b(s)[1]<=y<=b(s)[3] and b(s)[0]>=l[0]]; print('candidates',c)
t=c[-1] if c else [250,y-5,290,y+5]
subprocess.run(['adb','shell','input','tap',str((t[0]+t[2])//2),str((t[1]+t[3])//2)])
P
}
maestro test p1.yaml; dump "settings, centered"
sw; sleep 4; dump "after tapping the switch"
adb shell input text 1234; adb shell input keyevent 66; sleep 4; dump "after the PIN"
adb shell am force-stop com.shir0o.diary; sleep 1; adb shell monkey -p com.shir0o.diary -c android.intent.category.LAUNCHER 1 > /dev/null; sleep 12; dump "locked start"
adb shell input text 1234; adb shell input keyevent 66; sleep 5; dump "after unlocking"
maestro test p1.yaml; maestro test p2.yaml; sleep 3; dump "after Maestro's rightOf tap"
adb logcat -d | grep -iE "biometric|flutter +:" | tail -40
