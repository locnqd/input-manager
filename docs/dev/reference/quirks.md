# Quirks

The gestures behave as in MacGesture 4.5.3, also where that may surprise. This page lists those places, as candidates for a later change. The first four matter most: they happen in normal use, and can run a wrong action or a right one at the wrong time. Each has a test under the same number in `core/tests/quirks.rs`, except quirks 12 and 13, which are on the macOS side. The test for 12 is in `mac/Tests/ActionsTests/`. Quirk 13 has none: it needs the real windows of a Mac.

The examples use a window of 300 ms and these actions: four fingers, one tap: copy; two taps: refresh; three taps: nothing. Three fingers, one tap: search. A tap "ends" when its last finger is up. All times are in ms.

## 1. A pinch can close or open a tab
A swipe is judged by the middle of all fingers. In a pinch the thumb often moves less than the others, so the middle moves too. How the fingers move towards each other is not looked at.

- **The hand:** pinches four fingers together, or spreads them.
- **The app:** close tab for pinching, new tab for spreading.
- **The threshold:** a swipe needs only 8 % of the trackpad up or down.

*Example:* The thumb rests and the other three move 15 % towards it. The middle moves 11 % down: close tab. If they move 10 %, the middle moves 7.5 %, and nothing happens.

## 2. A tap that slides can close a tab
Swipes are looked at before taps, and a swipe may be as short as a tap.

- **The hand:** taps twice, quickly, and slides while the fingers are down. The trackpad may even see only one touch.
- **The app:** close tab, and neither copy nor refresh.
- **The threshold:** again the 8 %. A movement only has to take 10 ms to be a swipe. A tap would have to move less than 3 % and last at most 120 ms.

*Example:* Four fingers are down for 104 ms and slide 13 % down and 4 % to the side: close tab. A tap that waited is swallowed (quirk 11).

## 3. Three taps can do four different things
- **The hand:** taps three times with four fingers, sometimes faster, sometimes slower.
- **The app:** copy, copy twice, refresh or nothing.
- **The threshold:** the window, counted from the end of one tap to the end of the next. A finger that stays down a little longer makes the tap end later.

*Examples:*

| The taps end at | Between the ends | Result | Why |
|---|---|---|---|
| 88, 268, 448 | 180, 180 | Nothing | Three taps in a row, and three have no action (quirk 8) |
| 88, 418, 658 | 330, 240 | Refresh | The second came too late and swallowed the first (quirk 6). The third makes two |
| 88, 428, 768 | 340, 340 | One copy | Each came too late and swallowed the one before |
| 88, 428, 868 | 340, 440 | Two copies | The third even landed after the window, so the second had already acted |
| 88, 268, then all fingers lift within one report | 180 | Nothing for now | The third is lost and holds up the two before it (quirk 4) |

## 4. A tap can act minutes later, in another window
The core judges a touch when some fingers have lifted and others have not. If four fingers are there in one report and none in the next, it never comes to that. Nothing happens, for a tap or a swipe. And if a tap was waiting whether a second one follows, it goes on waiting until the next touch with three or more fingers.

- **The hand:** taps twice with four fingers, and lifts them all at the same moment the second time.
- **The app:** nothing at first. Copy comes with the next touch of three or more fingers that is no tap or swipe, such as resting fingers. That can be minutes later, and it acts in whatever window is in front then. If it is set to paste, the text lands there.
- **The threshold:** all fingers lift within one report, about 8 ms.

*Example:* One tap ends at 88. The next touch lands at 150 and is lost this way. The copy of the first tap does not come at 388. It comes when the next touch turns out not to be a tap. If the next touch is a tap or a swipe, it never comes.

## 5. The edge of the window is sharp
A second tap counts if it ends up to 300 after the first one, the edge included.

*Example:* The first tap ends at 88. A second one that ends at 388 makes it a double tap: refresh. If it ends at 389, see quirk 6.

## 6. A second tap that ends too late swallows the first
A new touch stops the window from finishing. If it then turns out to be a tap that came too late, the first tap is dropped.

*Example:* The first tap ends at 88, so the window closes at 388. The next one lands at 350 and ends at 438. The result is one copy, not two.

## 7. Fingers that lift one by one still make a tap
Only the first lift is judged. How long the others stay does not matter.

*Example:* Four fingers land at 8. One lifts at 72, the others at 112, 152 and 192. It is a tap that ends at 192, so the copy comes at 492.

## 8. Three taps do nothing if only one and two are set
The third tap completes the row at once, and the row has no action.

*Example:* Three taps that end at 88, 268 and 448: no copy and no refresh.

## 9. What needs no waiting acts at the first lift
This holds for swipes, and for taps if two and three taps have no action.

*Example:* Two taps with three fingers search twice, at 72 and 252. Each time two fingers are still down.

## 10. A touch that is no tap lets the waiting tap through
The waiting tap acts when that touch is judged, or when its window closes, whichever is later.

*Example:* One tap ends at 88. Four fingers land at 238 and rest until 646. The copy comes at 646, not at 388.

## 11. A swipe or a tap with other fingers swallows the waiting tap
*Example:* One tap with four fingers ends at 88, one with three fingers follows at 188. The result is one search and no copy.

## 12. A search for "C++" looks for "C"
In the address of a search, a plus sign stands for a space. It is sent as it is.

*Example:* "C++" is selected. The app opens `https://www.google.com/search?q=C++`, and Google reads "C" and two spaces.

## 13. An invisible window keeps a tap from opening a link
Which app a link belongs to is decided by the topmost window under the pointer. Some apps lay a window over the whole screen that nobody can see, and then it is always that one.

- **The hand:** taps a link in the browser with three fingers.
- **The app:** opens nothing, and does not say why. This lasts as long as the invisible window is there.

*Example:* The Screenshot tool of macOS (`screencaptureui`) left such a window at layer 24 for hours. Quitting the app that the window belongs to helps.

# Where the app differs on purpose

| Situation | MacGesture 4.5.3 | Input Manager |
|---|---|---|
| The next touch lands just after the window closed, up to about 10 ms late | Its timer usually fires about 10 ms late, so the first tap is often lost | Decides by the times of the touches: both taps count |
| A touch lasts exactly 120 ms, which is common, since trackpads report every 8 ms | Rounding decides, so it depends on how long the Mac has been running. More often than not it is a tap | Always a tap |
| A second tap ends exactly on the edge of the window, or a swipe takes exactly 3 seconds | The time of its own timer and rounding decide | The edge always counts |
| Two trackpads are touched at once | Mixes the fingers of both, which can look like a gesture nobody made | Follows the one touched first, and ignores the other until it is released |
| A trackpad falls silent while it is touched | Scrolling can stay blocked | After 1 second the touch is forgotten and scrolling is free |
| A report cannot be true | Leaves out positions outside the trackpad and uses the rest | Drops the whole touch, and says so if it happens three times. Each good touch in between makes up for one. A position just beyond the edge is still only left out |
| Search, when a double tap is set too | Copies the selected text while it still waits for a second tap | Copies when the search is certain, so it can come up to 180 ms later. A double tap no longer touches the clipboard |
| "Natural scrolling" was never changed, so macOS has not written it down | Takes it as off, and does not turn the mouse wheel | Takes it as on, which is what macOS does |
| Something holds up an action for more than a second, or until you are in another app | The action comes late, in whatever window is in front then | The action is dropped |
| Something on the clipboard cannot be read when a search begins | Searches, and gives the rest back | Does not search, leaves the clipboard alone, and says why |
| 4-finger gestures only in browsers | Fixed when the app is built, not a setting | Not offered: they work in every app |
