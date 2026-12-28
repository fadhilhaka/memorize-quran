A=org.example.AyahLoop; APP=build/Build/Products/Debug-iphonesimulator/AyahLoop.app
shot() { xcrun simctl io $DEVICE screenshot --type=jpeg "out/$1.jpg" > /dev/null 2>&1; }
open_app() { xcrun simctl terminate $DEVICE $A > /dev/null 2>&1; xcrun simctl launch $DEVICE $A "$@" > /dev/null; }
xcrun simctl install $DEVICE $APP; xcrun simctl status_bar $DEVICE override --time 9:41 --batteryState discharging --batteryLevel 100 --cellularBars 4 --wifiBars 3
open_app -choice 112:1; sleep 9; shot 1-page
open_app -choice 112:1 -go YES -wait 2; sleep 6; shot 2-open
open_app -choice 2:255; sleep 6; shot 3-baqarah
open_app -choice 112:2 -sheet surahs; sleep 8; shot 4-surahs
open_app -choice 1:7 -sheet reading; sleep 7; shot 5-reading
xcrun simctl ui $DEVICE appearance dark
open_app -choice 113:1; sleep 6; shot 6-dark-page
open_app -choice 113:2 -sheet surahs; sleep 8; shot 7-dark-surahs
open_app -choice 113:4 -word 2; sleep 6; shot 8-dark-open; ls out
