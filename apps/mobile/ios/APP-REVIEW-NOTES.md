# App Review notes

Copy the text below into App Store Connect and adjust the version/build numbers
for the submitted binary.

---

Pudding is a standalone iPhone app for listening to internet radio. It comes
with a short default station list, included with the operators’ permission, and
plays any stream URL the user adds. It has no account, login, purchases,
subscriptions, advertising, analytics, or cloud service. The app bundles no
audio: every station is streamed live, straight from its provider.

### Test radio playback

1. Launch Pudding with a fresh install. The station list is seeded with a few
   default stations (SomaFM and Vintage Obscura Radio).
2. Tap a station. Pudding connects directly to that provider and opens Now
   Playing, which shows the station art and name, plus the current song and
   artist when the station sends ICY now-playing metadata. While it connects
   it shows **Connecting…**.
3. Tap the pause button. Live radio has no real pause, so this disconnects the
   stream. Tap play to reconnect at the live edge.
4. Tap **Back**, or swipe right, to return to the station list. The now-playing
   bar at the bottom of the list shows what’s on and has its own play/pause
   button. Tap the bar, or swipe left on the list, to reopen Now Playing.

### Test background audio and system controls

1. Start a station, then lock the phone or switch to another app. Playback
   continues; this is the only use of the `audio` background mode.
2. The lock screen and Control Center show the station and song, with play and
   pause controls.
3. The AirPlay button on Now Playing opens the system route picker.
4. A phone call or Siri interrupts playback, and the station resumes afterward.

### Test adding, editing, and searching stations

1. Type in the **Search** field at the bottom of the station list to filter
   stations by name.
2. Tap **Edit** in the top-right corner, then **Add Station**. Enter a name and
   a direct HTTP or HTTPS Icecast/SHOUTcast audio stream URL (or a `.pls`/`.m3u`
   playlist or HLS stream) that the reviewer is authorized to use. The image
   URL is optional. Tap **Add**.
3. While still in Edit mode, tap a station to change its name, URL, or image.
   Use the red minus buttons to delete stations and the drag handles to reorder
   them. Tap **Done** to leave Edit mode.
4. Quit and relaunch Pudding. Changes to the list are kept on the device.

Some stations only stream over plain HTTP, so App Transport Security allows
arbitrary loads. When a user enters an `http://` URL, the Add Station form says
that it isn’t secure.

### Test appearance settings

1. Tap **Settings** in the top-left corner.
2. Turn **Match System** off or on, and choose an accent color for the dark and
   light themes. The change applies right away and is kept across launches.

### Test importing and exporting stations

The station list can be copied out and pasted in as an M3U playlist, an open
text format that other radio players also read. Both actions use the clipboard
and run only when the user taps them; Pudding never reads the clipboard on its
own.

1. In **Settings**, tap **Copy M3U Playlist**. The row shows **Copied**, and
   the clipboard now holds the station list as plain text.
2. Tap **Paste M3U Playlist**, and allow the iOS paste prompt. Pudding asks
   whether to **Replace Station List** or add the stations the list doesn’t
   already have. Right after a copy, every station is already in the list, so
   only Replace is offered.
3. With text on the clipboard that isn’t an M3U playlist, Paste shows **No
   Stations Found**.

### Test Siri

1. Say "Hey Siri, play SomaFM Lush on Pudding". Siri hands Pudding the station
   name (a SiriKit play-media request, handled in the app) and the station
   starts playing without the app opening. The first time, Siri itself asks
   to access Pudding's data; the app never prompts for Siri on its own.
2. "Hey Siri, stop Pudding" stops it. The same actions are in the Shortcuts
   app as **Play Station** and **Stop Radio**.

### Privacy and support

Pudding collects no data and contains no telemetry or automatic crash reporting.
The station list and settings stay on the device. Network requests are made only
to play the stations the user chooses and to load their artwork, which is
cached on the device.

- **Settings > Privacy Policy:** https://puddingisgood.com/privacy/
- **Settings > Documentation:** https://puddingisgood.com/documentation/iphone/
- Support: https://puddingisgood.com/support/
- Support email: pudding@incompl.com

No special review account, hardware, or credentials are required.
