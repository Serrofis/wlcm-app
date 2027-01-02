# wlcm for iPhone and iPad (test version)

A native app beside the current web app. It reads the same box (`https://wlcm.eserris.com`) with its own pairing and sends
the same button commands. Nothing on the box or in the extension was changed for it.

- `App`: pairing, the checks during a shift, alerts, the test log. `Transfers.swift` has the screens in the current app's layout,
  `Plan.swift` reads the automations, the activity and the PC's state, `Demo.swift` makes up transfers for the pictures.
- `People.swift`: Suggested and Companies, and the messages this device sends through WhatsApp. `Overview.swift`: the cities, from the PC's Overview page. `World/`: the globe in the Overview, with the news and weather of each city; its data comes from the Overview site, over Tailscale only. `land.json` is from Natural Earth (public domain, through world-atlas, ISC), `night.jpg` is NASA's night photo (from three-globe, MIT).
- `Shared` and `Card`: the shift card on the Lock Screen (Live Activity). `Card/Home.swift`: the widgets. Without app groups they read the box
  by themselves, with the pairing key that is copied in the app's settings and pasted in the widget's.
- `Alert`: the held-open new transfer alert, where "BC & Group" asks "Sure?" in place.
- `project.yml`: XcodeGen makes the Xcode project from it. GitHub builds `wlcm.ipa` on every push to `main` or `claude/project-thread-dzvb4z`; put `[pictures]`
  in the commit message to also get pictures from a simulated iPhone and iPad, with made-up transfers. GitHub's Intel Macs are used: they are free for a public repository, and the newer ones had long queues.

The .ipa is only ad-hoc signed: Sideloadly signs it with the free Apple account (7 days). So no push, no app groups, no
Time Sensitive or Critical Alerts. The app stays awake in a shift by using the location in the background, and does not read it.
A shift starts and ends with the calendar, which the PC reads (`status.sh`). iOS opens no app by itself: the next shift's Live Activity is planned ahead, and one press on it starts the checks.

Rules that must stay: BC & Group, BC, Final BC, A/C off and Stop always ask "Sure?" first. Cancel (NAD) is only on a transfer's own page, and asks too.
One press never sends twice within a minute. Skip is for one step of the automation; your own actions ask first, because they have no Undo. Removing a note works with Apply only, and the question shows the note's text. A request without an answer never says that it failed.
No keys, tokens or real transfers in this repository.
