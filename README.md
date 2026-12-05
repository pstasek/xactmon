An Ethos lua widget showing potentially critical values of Xact servos telemetry.

The widget is designed to be zero config, compact to populate even a small-size widget 200x86 px and autoscans available Xact sensors based on Physical and Application ID.

Showing the lowest servo voltage, highest current and highest temperature in three columns. Both immediate and peaks. Furthermore, the widget shows alert on suspicious values. At this moment only colours and symbols.

Warnings (yellow) and alarms (red) replace rows 1-2 of a column:
   "!NAME"  an alert is active right now
   "*NAME"  an alert happened earlier since the widget was loaded (latched)

Servos are found by Physical ID + Application ID:
   servo n  ->  Physical ID = n,  Application ID = 0x6800 + n
   (channel 1: 01 / 6801, channel 2: 02 / 6802, ...)

Installation:

Place the main.lua file in scripts/xactmon directory.
