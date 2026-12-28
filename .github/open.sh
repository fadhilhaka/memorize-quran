# open.sh <folder> <name>: opens the app as a person would and says whether it is still there after a while
A=org.example.AyahLoop; xcrun simctl uninstall $DEVICE $A > /dev/null 2>&1; xcrun simctl install $DEVICE $1/build/Build/Products/Debug-iphonesimulator/AyahLoop.app
rm -f ~/Library/Logs/DiagnosticReports/AyahLoop*; P=$(xcrun simctl launch $DEVICE $A | grep -oE '[0-9]+$'); echo "opened $2 as $P"
for t in 4 8 14; do sleep $((t==4?4:t==8?4:6)); if ps -p $P > /dev/null; then echo "$2: open after $t s"; else echo "$2: CLOSED after $t s"; fi; done
xcrun simctl io $DEVICE screenshot --type=jpeg kit/out/opened-$2.jpg > /dev/null 2>&1; sleep 5
for f in ~/Library/Logs/DiagnosticReports/AyahLoop*; do [ -f "$f" ] && { echo "crash report: $(basename "$f")"; python3 - "$f" <<'P'
import sys,json
s=open(sys.argv[1]).read(); d=json.loads(s[s.index('\n'):]); print(d.get('exception'),d.get('termination',{}).get('indicator')); t=d['threads'][d.get('faultingThread',0)]
im=d['usedImages']
for fr in t['frames'][:14]: print('  ',im[fr['imageIndex']].get('name'),fr.get('symbol'),fr.get('sourceFile'),fr.get('sourceLine'))
P
}; done; xcrun simctl terminate $DEVICE $A > /dev/null 2>&1; true
