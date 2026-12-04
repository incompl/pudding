## What is Pudding Mobile?

Pudding Mobile (or just "Pudding") is an iPhone app for playing internet radio. There are some default stations but the whole point is that you add your own stream URLs.

If you want to browse an existing directory of radio stations, this isn't the app for you. If you already know the stations you like and want a minimal interface for playing them, try it out.

## Station List

![The station list with Pudding FM playing: its row highlighted, and a now-playing bar showing the song and a pause button above the search box](../assets/iphone-stations.png)

The main view in Pudding is the station list.
There are some default stations that I like (included with permission from the broadcasters) but you can just delete them if you want.

Tap a station to play it and show it in _Now Playing_.

Tap _Settings_ to change the theme, copy or paste your stations, and access useful links.

Tap _Edit_ to add, edit, delete, or reorder stations. Tap a row to edit it, tap the red minus to delete, and drag to reorder. The search box becomes an _Add Station_ button in edit mode.

Use the search box to filter the station list.

The station list shows the current or last-played station above the search box. You can tap it to go to Now Playing or play/pause the stream.

Stations get saved to the app's settings storage, which is included in your normal iPhone backup.

## Add / Edit Station

![The Add Station sheet filled in with a name and stream URL, over the station list in Edit mode](../assets/iphone-add-station.png)

The station's `Name` is used to identify the station in the _Station List_. This is what the search box will filter on.

Copy the `Stream URL` from the station's website. Sometimes they'll provide several URLs with different formats and audio qualities: pick a supported format (see below) and the quality you'd prefer.

The `Image URL` is a URL to the image you'd like to represent the station in the _Station List_ and _Now Playing_. Square images look best in Pudding but other aspect ratios are supported.

## Now Playing

![Now Playing with the station's artwork, the station name, song, and artist below it, and a pause button](../assets/iphone-now-playing.png)

When you pause, the stream stops. When you play, the station goes live again.

The back button takes you back to the _Station List_. You can also use swipe gestures to go back and forth.

The AirPlay button activates your iPhone's built-in ability to stream audio to other devices. When you do this, the station name, image, and now playing metadata may be shown on the other device if supported.

Press and hold on the track metadata to access a context menu. You can copy the text or ask Siri about it on supported devices, eg "What album is this from?"

If the track metadata is so long that it's truncated, tap it to display the full text.

## Settings

![The Settings sheet: Appearance with Match System off, Dark Theme set to Pistachio and Light Theme to Apple, Import / Export with Copy and Paste M3U Playlist, and About with links to the Documentation and Privacy Policy](../assets/iphone-settings.png)

### Appearance

When _Match System_ is off, you can use either a _Light Theme_ or a _Dark Theme_. Tap either menu to choose a theme.

When _Match System_ is on, Pudding will use both your selected _Dark Theme_ and your selected _Light Theme_ depending on if your iPhone is currently in Light Mode or Dark Mode.

### Import / Export

Tap _Copy M3U Playlist_ to copy your station list to the clipboard as an M3U playlist (an open format that works in other players such as Pudding Desktop).

Tap _Paste M3U Playlist_ to read an M3U playlist from the clipboard. _Replace Station List_ swaps your current list for the pasted one; _Add New Stations_ keeps your list and adds only the stations you don't already have. Only http and https streams are imported.

### About

Tap these links to open Pudding's Documentation or Privacy Policy.

## Supported Formats

### Audio Formats

* MP3
* AAC
* AAC+ (HE-AAC)
* HLS (`.m3u8`)
* Playlist files (`.pls` or `.m3u`)

Ogg streams are not supported currently. If you have stations you want to listen to that need it, let me know and I'll look at adding it if there's enough interest.

### Metadata

Pudding supports ICY metadata (`StreamTitle`), the standard way SHOUTcast and Icecast stations send the current song.

## Siri

You can control Pudding with Siri. Generally, saying "Pudding" will help Siri know which app you mean. For example:

* "Play Pudding"
* "Stop Pudding"
* "Play Station Name on Pudding"
* "Play Station Name"
* "What's playing on Pudding?"

When you don't specify a station, Pudding will pick the most recent station you played.
