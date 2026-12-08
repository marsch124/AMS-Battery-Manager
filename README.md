# AMS Battery Manager

A small Mac menu bar app that shows everything about the MacBook's battery, live, and keeps it healthy.

- **Menu bar:** one battery mark. It takes colour only when it matters — green while it holds your level, amber when the battery is low or hot.
- **Panel:** a power river (what the charger gives, what the Mac uses, what goes into or out of the battery), the level with an honest time left, your level (hold at 80–95 %, fill up once, full by a set time), health, temperature, the three cells, a charger check, the hungriest app, other batteries, and a small graph.
- **Graphs and week:** level, power and temperature over an hour, a day or a week; the week in figures; the health history with a forecast.
- **Keeps the battery healthy:** holds your level through the Mac's own charge limit (so it also holds while the Mac sleeps), a heat guard for fill-ups, notices, and Low Power Mode by itself.

Every detail is in [Docs/SPEC.md](Docs/SPEC.md).

## Building

Needs Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```
xcodegen generate
xcodebuild -project AMSBatteryManager.xcodeproj -scheme "AMS Battery Manager" -configuration Release -derivedDataPath build build
Tools/install.sh
```

The rules live in the `Core` package and have their own tests: `swift test --package-path Core`.
