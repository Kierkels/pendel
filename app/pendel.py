#!/usr/bin/env python3
"""RET Metro E menu bar app — shows next departures at your chosen stop."""

import rumps
from datetime import datetime, time

# ---------------------------------------------------------------------------
# Dummy timetable data (Rotterdam Centraal, richting Den Haag Centraal)
# ---------------------------------------------------------------------------
STOPS = [
    "Slinge",
    "Zuidplein",
    "Maashaven",
    "Rijnhaven",
    "Wilhelminaplein",
    "Leuvehaven",
    "Beurs",
    "Stadhuis",
    "Rotterdam Centraal",
    "Blijdorp",
    "Melanchthonweg",
    "Meijersplein / Airport",
    "Rodenrijs",
    "Berkel Westpolder",
    "Pijnacker Zuid",
    "Pijnacker Centrum",
    "Nootdorp",
    "Leidschenveen",
    "Forepark",
    "Leidschendam-Voorburg",
    "Voorburg 't Loo",
    "Laan van NOI",
    "Den Haag Centraal",
]

# Dummy departures at each stop — in a real version these come from ret.nl.
# Format: list of "HH:MM" strings (sorted, 24h).
DUMMY_TIMETABLE = {
    "Slinge": [
        "05:10", "05:18", "05:33", "05:44", "05:54",
        "06:04", "06:14", "06:24", "06:34", "06:44",
        "07:04", "07:08", "07:14", "07:17", "07:24",
        "07:34", "07:44", "07:54", "08:04", "08:14",
        "08:34", "08:54", "09:14", "09:34", "09:54",
        "10:14", "10:34", "10:54", "11:14", "11:34",
        "12:04", "12:24", "12:44", "13:04", "13:24",
        "13:44", "14:04", "14:24", "14:44", "15:04",
        "15:24", "15:44", "16:04", "16:24", "16:44",
        "17:04", "17:24", "17:44", "18:04", "18:24",
        "19:04", "19:34", "20:04", "20:34", "21:04",
        "21:34", "22:04", "22:34", "23:04", "23:34",
        "00:04", "00:34", "01:04",
    ],
    "Rotterdam Centraal": [
        "05:22", "05:30", "05:45", "05:56", "06:06",
        "06:16", "06:26", "06:36", "06:46", "06:56",
        "07:16", "07:20", "07:26", "07:29", "07:36",
        "07:46", "07:56", "08:06", "08:16", "08:26",
        "08:46", "09:06", "09:26", "09:46", "10:06",
        "10:26", "10:46", "11:06", "11:26", "11:46",
        "12:16", "12:36", "12:56", "13:16", "13:36",
        "13:56", "14:16", "14:36", "14:56", "15:16",
        "15:36", "15:56", "16:16", "16:36", "16:56",
        "17:16", "17:36", "17:56", "18:16", "18:36",
        "19:16", "19:46", "20:16", "20:46", "21:16",
        "21:46", "22:16", "22:46", "23:16", "23:46",
        "00:16", "00:46", "01:16",
    ],
    "Den Haag Centraal": [
        "06:04", "06:12", "06:27", "06:38", "06:48",
        "06:58", "07:08", "07:18", "07:28", "07:38",
        "07:58", "08:02", "08:08", "08:11", "08:18",
        "08:28", "08:38", "08:48", "08:58", "09:08",
        "09:28", "09:48", "10:08", "10:28", "10:48",
        "11:08", "11:28", "11:48", "12:08", "12:28",
        "12:58", "13:18", "13:38", "13:58", "14:18",
        "14:38", "14:58", "15:18", "15:38", "15:58",
        "16:18", "16:38", "16:58", "17:18", "17:38",
        "17:58", "18:18", "18:38", "18:58", "19:18",
        "19:58", "20:28", "20:58", "21:28", "21:58",
        "22:28", "22:58", "23:28", "23:58",
    ],
}

# Fill missing stops with offset times based on Slinge (+2 min per stop)
def _build_full_timetable():
    timetable = {}
    for i, stop in enumerate(STOPS):
        if stop in DUMMY_TIMETABLE:
            timetable[stop] = DUMMY_TIMETABLE[stop]
        else:
            offset = i * 2  # rough offset in minutes
            times = []
            for t in DUMMY_TIMETABLE["Slinge"]:
                h, m = map(int, t.split(":"))
                total = h * 60 + m + offset
                times.append(f"{(total // 60) % 24:02d}:{total % 60:02d}")
            timetable[stop] = times
    return timetable

TIMETABLE = _build_full_timetable()

DEFAULT_STOP = "Rotterdam Centraal"
N_UPCOMING = 4  # how many upcoming departures to show in the menu


def next_departures(stop: str, n: int = N_UPCOMING) -> list[str]:
    """Return the next n departure times from now at the given stop."""
    now = datetime.now()
    now_minutes = now.hour * 60 + now.minute

    upcoming = []
    for t in TIMETABLE.get(stop, []):
        h, m = map(int, t.split(":"))
        dep_minutes = h * 60 + m
        if dep_minutes >= now_minutes:
            upcoming.append(t)
        if len(upcoming) == n:
            break
    return upcoming


class RetMetroApp(rumps.App):
    def __init__(self):
        super().__init__("E ···")
        self.current_stop = DEFAULT_STOP
        self._build_menu()
        self.refresh(None)

    def _build_menu(self):
        self.menu.clear()

        # Stop selector submenu
        stop_menu = rumps.MenuItem("Halte")
        for stop in STOPS:
            item = rumps.MenuItem(
                stop,
                callback=self._select_stop,
            )
            if stop == self.current_stop:
                item.state = 1
            stop_menu.add(item)
        self.menu.add(stop_menu)
        self.menu.add(rumps.separator)

        # Placeholder items for upcoming departures (filled by refresh)
        for i in range(N_UPCOMING):
            self.menu.add(rumps.MenuItem(f"dep_{i}", title="···"))
        self.menu.add(rumps.separator)
        self.menu.add(rumps.MenuItem("Ververs", callback=self.refresh))
        self.menu.add(rumps.MenuItem("Stop", callback=rumps.quit_application))

    def _select_stop(self, sender):
        # Uncheck old stop
        old_item = self.menu["Halte"][self.current_stop]
        if old_item:
            old_item.state = 0
        self.current_stop = sender.title
        sender.state = 1
        self.refresh(None)

    @rumps.timer(60)
    def tick(self, _):
        self.refresh(None)

    def refresh(self, _):
        deps = next_departures(self.current_stop)
        if deps:
            self.title = f"E {deps[0]}"
        else:
            self.title = "E —"

        for i in range(N_UPCOMING):
            item = self.menu[f"dep_{i}"]
            if i < len(deps):
                marker = " ←" if i == 0 else ""
                item.title = f"{deps[i]}{marker}"
            else:
                item.title = "·"


if __name__ == "__main__":
    RetMetroApp().run()
