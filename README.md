# Xact Servo Monitor
An Ethos Lua widget showing a summary of potentially critical values across Xact servo telemetry.

<img width="2688" height="1512" alt="xactmon_screenshot" src="https://github.com/user-attachments/assets/fb25ea13-076f-4a66-abb1-d4046a966ade" />


### Overview
A significant voltage drop on a single servo can indicate a wiring or connection issue; steady excessive current draw can point to a blocked linkage, servos fighting each other, or damaged gearing; and a rising temperature can signal an overload. 

The widget is designed to be zero-config, compact enough to fit even a small 200×86 px widget slot, and automatically scans for available Xact sensors based on their Physical and Application IDs. It is primarily focused on pre-flight checks, allowing the pilot to monitor values for any irregularities while moving the control surfaces on the ground.

The widget displays both immediate and latched (peak) values in three columns, along with the name of the servo where the event occurred:
* **Lowest voltage** across all servos (blue)
* **Highest current** across all servos (green)
* **Highest temperature** across all servos (amber)

Additionally, the widget highlights suspicious values using warnings and alerts. Currently, it relies solely on colour changes and symbols to avoid distracting the pilot during flight. The thresholds are tuned to be practical for ground testing while also being derived from analysing log files recorded during uneventful flights with Xact BLS540xH servos.

Warnings (yellow) and alarms (red) are indicated by a background colour change:
* **`!NAME`** – an alert is currently active
* **`*NAME`** – an alert occurred earlier since the widget was loaded (latched)

<img width="256" height="114" alt="image" src="https://github.com/user-attachments/assets/8124eed4-f44c-40e8-889d-58da5df714f4" />

Monitored conditions:
* Prolonged voltage gap between servos
* Steady excessive current draw
* Excessive absolute temperature and rapid temperature rise

If necessary, the thresholds can be fine-tuned directly in the settings section of the script (whether they should be configurable per model remains open for discussion).

### Servo ID Configuration
Servos are detected by their **Physical ID + Application ID** pair. Ensure your servos are configured according to the following rule:

**servo `n` → Physical ID = `n`, Application ID = `0x6800 + n`**

| Channel | physId | appId |
| :--- | :--- | :--- |
| 1 | 01 | 6801 |
| 2 | 02 | 6802 |
| 3 | 03 | 6803 |
| etc. | ... | ... |

### Sensor Naming
It is recommended to give the discovered sensors meaningful names, as the widget displays the sensor name where the minimum/maximum occurred above each value (only the text before the first space is shown). For example:
* Left aileron servo voltage named `AL Volt` will display as **`AL`** in the first column
* Servo number 1 current named `SRV1 Curr` will display as **`SRV1`** in the second column
* Throttle servo temperature named `T temp` will display as **`T`** in the third column

### Installation
1. Download the [release](https://github.com/pstasek/xactmon/releases) `.zip` archive and install it using **FrSky Suite**.
2. Add the **Xact Servo Monitor** widget to your screen.
3. Configure the Xact Servo Physical and Application IDs as shown in the table above.
4. Run telemetry sensor discovery (*Discover new sensors*).
5. Rename the sensors as required (the widget only displays the text before the first space).
