A=org.example.AyahLoop; APP=build/Build/Products/Debug-iphonesimulator/AyahLoop.app
shot() { xcrun simctl io $DEVICE screenshot --type=jpeg "out/$1.jpg" > /dev/null 2>&1; }
open_app() { xcrun simctl terminate $DEVICE $A > /dev/null 2>&1; xcrun simctl launch $DEVICE $A "$@" > /dev/null; }
xcrun simctl status_bar $DEVICE override --time 9:41 --batteryState discharging --batteryLevel 100 --cellularBars 4 --wifiBars 3
open_app -choice 112:1; sleep 7; shot 01-page
open_app -choice 112:1 -go YES -wait 2; sleep 4; shot 02-open; sleep 4; shot 03-turn; sleep 6; shot 04-again
open_app -choice 1:7 -word 5; sleep 3; shot 05-fatihah
open_app -choice 2:255; sleep 4; shot 06-baqarah
open_app -choice 2:255 -read YES; sleep 4; shot 07-kursi
open_app -choice 112:2 -sheet surahs; sleep 3; shot 08-surahs
open_app -choice 1:7 -sheet reading; sleep 3; shot 09-reading
open_app -choice 113:2 -sheet ayahs; sleep 3; shot 10-ayahs
xcrun simctl ui $DEVICE appearance dark
open_app -choice 113:1; sleep 3; shot 11-dark-page
open_app -choice 114:6 -listen YES -go YES; sleep 13; shot 20-dark-finished
open_app -choice 113:4 -word 2; sleep 3; shot 12-dark-open
open_app -choice 113:2 -sheet surahs; sleep 3; shot 13-dark-surahs
open_app -choice 2:255 -sheet reading; sleep 3; shot 14-dark-reading
xcrun simctl ui $DEVICE appearance light
xcrun simctl ui $DEVICE content_size accessibility-large
open_app -choice 113:1; sleep 3; shot 15-large-page
open_app -choice 113:4 -read YES; sleep 3; shot 16-large-open
xcrun simctl ui $DEVICE content_size large
open_app -choice 112:1; sleep 3; xcrun simctl terminate $DEVICE $A
xcrun simctl launch $DEVICE com.apple.springboard > /dev/null 2>&1; sleep 1; shot 17-home
(xcrun simctl io $DEVICE recordVideo --codec=h264 --force out/film.mp4 > /dev/null 2>&1 & echo $! > rec.pid); sleep 2
open_app -choice 112:1 -go YES -wait 2; sleep 19; kill -INT $(cat rec.pid); sleep 3
# The smallest phone on this Mac
SMALL=$(xcrun simctl list devices available | grep -oE '(iPhone SE \(3rd generation\)|iPhone 16e|iPhone 17e|iPhone Air) \([0-9A-F-]{36}\)' | head -1); echo "small: $SMALL"
xcrun simctl shutdown $DEVICE; DEVICE=$(echo "$SMALL" | grep -oE '[0-9A-F-]{36}')
xcrun simctl boot $DEVICE && xcrun simctl bootstatus $DEVICE -b > /dev/null && xcrun simctl install $DEVICE $APP
open_app -choice 112:1; sleep 8; shot 18-small-page
open_app -choice 113:4 -word 2; sleep 4; shot 19-small-open
ls out
