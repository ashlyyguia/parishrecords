# POMS promo video

A 75-second promotional video of the Parish Operational Management System. It is made from live recordings of holyparish.web.app, animated title cards, an AI voice-over and burned-in captions.

## Output

| File | Use |
|---|---|
| `out/promo.mp4` | Main video, 1920×1080, with narration (and music if you add some) |
| `out/promo_captioned.mp4` | Same video with subtitles burned in, for Facebook/TikTok where people watch muted |
| `out/promo.srt` | Subtitle file for YouTube upload |

## Script

The narration, on-screen captions and scene order all live in [`script.json`](script.json). Edit the text there, then rebuild.

| # | Scene | Narration |
|---|---|---|
| 1 | Card: blurred old register | For decades, every baptism, wedding, and blessing… lived in handwritten registers. |
| 2 | Card: the problem | Finding one record could take hours. And paper doesn't last forever. |
| 3 | Card: title + logo | Introducing the Parish Operational Management System. |
| 4 | App: public site | Mass schedules, announcements, parish news, any device. |
| 5 | App: OCR register scan | Photo of a register page → OCR → table to check and save. |
| 6 | App: records | Every sacrament record found in seconds. |
| 7 | App: parishioner request | Request certificates online, fee shown before submitting. |
| 8 | App: certificate | Staff print on the parish's own letterhead. |
| 9 | App: chapel president | Verify submissions from their own barangay. |
| 10 | App: finance | Donations and certificate fees tracked, reports ready to print. |
| 11 | Card: benefits | Faster service. Safer records. One parish, connected. |
| 12 | Card: credits | Team, adviser, USTP Oroquieta City, holyparish.web.app |

## Rebuilding

Run from this folder (`promo/`):

```powershell
node login.mjs admin parishioner finance chapel   # sign in by hand; each window saves and closes itself. Redo if recordings show the login page (sessions expire)
node voice.mjs                                    # narration (FORCE=1 to redo after editing script.json)
node cards.mjs                                    # title cards
node record.mjs                                   # app clips (or: node record.mjs ocr finance)
node build.mjs                                    # final edit
```

- **Music:** the video uses an original track composed by `music.py` (`assets/music.wav`). To use your own instead, put it at `assets/music.mp3` and rebuild. Either way it is ducked under the voice automatically.
- **Different voice:** `$env:VOICE="en-PH-JamesNeural"; $env:FORCE=1; node voice.mjs`. Other options: `en-PH-RosaNeural`, `fil-PH-AngeloNeural`, `fil-PH-BlessicaNeural`.
- **Recording safety:** the recorder only views screens and types into forms. It never presses Submit, Approve, Save or Print, so nothing on the live database changes.
