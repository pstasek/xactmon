# Xact Servo Monitor
An Ethos Lua widget showing a summary of potentially critical values across Xact servo telemetry.

<img width="2688" height="1512" alt="xactmon_screenshot" src="https://github.com/user-attachments/assets/fb25ea13-076f-4a66-abb1-d4046a966ade" />


## The premise:
A significant voltage drop on a single servo can indicate a connection issue; steady current can indicate a blocked linkage, servos fighting each other, or gearing issues; rising temperature could signal overload. The widget is designed to be zero config, compact enough to populate even a small-size widget 200x86 px and autoscans available Xact sensors based on Physical and Application ID. It's focused on a *pre-flight check*, when a user can observe the values for any irregularities when moving the surfaces on the ground. 

This widget displays the immediate and latched (peak) values in three columns along with the servo name where the event occurred:
- Lowest servo voltage of all servos (blue)
- Highest servo current of all servos (green)
- Highest servo temperature of all servos (amber)

Furthermore, the widget shows warnings and alerts on suspicious values. At this moment only colours and symbols, no distractions in flight. The thresholds are tweaked to be useful during ground tests but are also based on analysis of several log files recorded during unevetful flights with Xact BLS540xH servos.

Warnings (yellow) and alarms (red) are indicated by background colour change:  
- "!NAME"  an alert is active right now
- "*NAME"  an alert happened earlier since the widget was loaded (latched)

- prolonged voltage gap between servos
- steady excessive current draw
- excessive absolute temperature and rise

If necessary, thresholds can be fine-tuned in the code's settings area; it's up to discussion whether they should be configurable for each model.

Servos are found by Physical ID + Application ID, ensure the servos are configured according to the guidelines below:  
servo n  ->  Physical ID = n,  Application ID = 0x6800 + n  
| Channel | physId | appId |
| --- | --- | --- |
| 1  | 01 | 6801 |
| 2  | 02 | 6802 |
| 3  | 03 | 6803 |
| etc... |||

It's advised to give the discovered sensors reasonable names, the widget shows the sensor name where the maximum/minimum occured above each value.
For example: 
- Left Aileron servo voltage named "AL Volt" will display as "AL" in first column
- Servo number 1 current named "SRV1 Curr" will diplay as "SRV1" in second column
- Throttle servo temperature named "T temp" will display as "T" in third column

## Installation:
- Download the [release](https://github.com/pstasek/xactmon/releases) zip and install using FrSky Suite
- Insert the Xact Servo Monitor widget on the screen
- Set the Xact Servo Physical and Application IDs according to the above
- Discover the telemetry sensors
- Name the sensors as required; the widget shows only the text before first space
