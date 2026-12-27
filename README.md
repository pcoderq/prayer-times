# Prayer Times (`digordi.prayer-times`)

An Omarchy shell bar widget & interactive panel displaying the next Islamic prayer time, live countdown, daily schedule, and per-prayer desktop notifications.

## Features

- **Bar indicator**: Shows the mosque icon, next prayer name, and time (e.g. `󱠧  Asr 15:18`), highlighting in your theme's accent color 10 minutes before prayer time.
- **Live tooltip**: Displays the next prayer, time, countdown, and active city.
- **Native Omarchy panel**:
  - Hero header with next prayer, countdown, and clickable city/country selector.
  - Progress bar between the previous and next prayer.
  - Full daily schedule (`Fajr`, `Sunrise`, `Dhuhr`, `Asr`, `Maghrib`, `Isha`) with Hijri date.
  - **Per-prayer notification toggles**: Click any prayer row (or press `Enter`) to toggle its desktop notification (`omarchy-notification-send`). Choices persist in `shell.json`.
  - **City & country search**: Click the city chip or press `L` to search any city/country via Open-Meteo geocoding. Aladhan automatically selects the regional calculation method (e.g. Morocco / Habous for Marrakech, ISNA for US, MWL for UK, etc.).
  - **Keyboard navigation**: `↑`/`↓` to navigate, `Enter` to toggle reminder, `L` to change city/country, `R` to refresh, `Tab` to switch panels, `Esc` to close.
- **Translations**: English (`en`), Arabic (`ar`, with RTL support), and French (`fr`).

## Install

```bash
omarchy plugin add https://github.com/pcoderq/prayer-times.git --enable
omarchy bar put digordi.prayer-times --section right
```

## Development & Tests

```bash
node tests/model.test.js
omarchy plugin validate .
```
