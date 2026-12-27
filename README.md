# Prayer Times (`digordi.prayer-times`)

An Omarchy shell bar widget & interactive panel displaying the next Islamic prayer time, live countdown, daily schedule, and per-prayer desktop notifications.

![Prayer Times preview](preview.png)

## Features

- **Bar indicator**: Shows the mosque icon, next prayer name, and time (e.g. `󱠧  Asr 15:18`), highlighting in your theme's accent color 10 minutes before prayer time.
- **Live tooltip**: Displays the next prayer, time, countdown, and active city.
- **Native Omarchy panel** (inspired by World Clock):
  - Hero header with next prayer, tabular time pill, live countdown, and clickable city/method banner.
  - Progress bar between the previous and next prayer.
  - **Today / Tomorrow** schedule switcher (`T`) with Hijri date.
  - **Per-prayer notification toggles**: Click any prayer row (or press `Enter`) to toggle its desktop notification (`omarchy-notification-send`). Choices persist in `shell.json`.
  - **City & country search + saved cities**: Click the location banner or press `C` to search any city/country via Open-Meteo geocoding, or one-click switch between recently visited cities.
  - **Options (`O`)**: Calculation method (`Auto`, `Morocco / Habous`, `Umm al-Qura`, `MWL`, `ISNA`, `Egypt`, `Karachi`, `UOIF France`, `Diyanet`), Asr juristic school (`Standard` / `Hanafi`), `24h` / `12h` time format, bar display style (`Time`, `Name + ETA`, `ETA`, `Icon`), and pre-prayer alert window (`Off`, `5m`, `10m`, `15m`) with optional early notification.
  - **Keyboard navigation**: `↑`/`↓` to navigate, `Enter` to toggle reminder, `C` to change city/country, `T` for tomorrow's schedule, `O` for options, `R` to refresh, `Tab` to switch panels, `Esc` to close.
- **Translations**: English (`en`), Arabic (`ar`, with RTL support), and French (`fr`).

## Install

```bash
omarchy plugin add https://github.com/pcoderq/prayer-times.git --enable
omarchy bar put digordi.prayer-times --section right
```

## Remove

```bash
omarchy plugin remove digordi.prayer-times --yes
```

## External Dependencies

- **System tools**: `curl` (HTTPS requests) and `omarchy-notification-send` (desktop prayer notifications).
- **Network APIs**:
  - `https://api.aladhan.com/v1/timings/` — daily prayer times and Hijri date (fetched once per day, on city change, or manual refresh).
  - `https://geocoding-api.open-meteo.com/v1/search` — city/country search when the user opens the location picker.

## Development & Tests

```bash
node tests/model.test.js
omarchy plugin validate .
```

## License

[MIT](LICENSE)
