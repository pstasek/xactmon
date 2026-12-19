# Xact Servo Monitor
An Ethos Lua widget showing a summary of potentially critical values across Xact servo telemetry.

<img width="800" height="480" alt="image" src="https://github.com/user-attachments/assets/338ec756-0869-47d3-b125-43d867d62880" />

### Overview
A significant voltage drop on a single servo can indicate a wiring or connection issue; steady excessive current draw can point to a blocked linkage, servos fighting each other, or damaged gearing; and a rising temperature can signal an overload. 

The widget is designed to be zero-config, compact enough to fit even a small 200×86 px widget slot, and automatically scans for available Xact sensors based on their Physical and Application IDs. It is primarily focused on pre-flight checks, allowing the pilot to monitor values for any irregularities while moving the control surfaces on the ground.

The widget displays both immediate and latched (peak) values in three columns, along with the name of the servo where the event occurred:
* **Lowest voltage** across all servos (blue)
* **Highest current** across all servos (green)
* **Highest temperature** across all servos (amber)

Additionally, the widget highlights suspicious values using warnings and alerts. Currently, it relies solely on colour changes and symbols to avoid distracting the pilot during flight. The thresholds are tuned to be practical for ground testing while also being derived from analysing log files recorded during uneventful flights with Xact BLS540xH servos.

Warnings (yellow) and alarms (red) are indicated by a background colour change:
* upper row - an alert is currently active
* lower row – an alert occurred earlier since the widget was loaded (latched)

<img width="284" height="124" alt="image" src="https://github.com/user-attachments/assets/1732debd-24eb-4347-a4ed-608b6406a224" /> <img width="286" height="124" alt="image" src="https://github.com/user-attachments/assets/df605223-7e1e-417a-a5e0-dcd4ae548c0a" />

The latched alerts can be reset through a context menu to display all-time extremes.

Monitored conditions:
* Prolonged voltage gap between servos
* Steady excessive current draw
* Excessive absolute temperature and rapid temperature rise

If necessary, the thresholds can be fine-tuned directly in the settings section of the script. Current thresholds can be adjusted and stored within model file via widget configuration.

### Servo ID Configuration
Servos are detected by their **Application ID**. 

Application IDs must be unique per servo in range of `0x6800` (factory default) to `0x680F` giving us possible `16` values `0-9` and `A-F`. Servos with appID outside of this range are ignored. To configure the IDs and channels, connect each servo to the radio's S.Port and run the Sys/Device Config/Xact script. If the script is not available, install it via FrSky Suite's LUA library.

Remember, each servo as well as any sensor installed in a model also needs a unique **Physical ID**. Check the list of previously discovered telemetry sensors and avoid already assigned Physical IDs.  

A good practice is to give the servos appID according to their channel for easier sensor identification in the telemetry sensors list.

### Sensor discovery and naming
Go to MDL/Telemetry screen and discover sensors. All available Xact servo sensors should appear in the list.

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
