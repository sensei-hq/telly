# Checkpoint: EPG lift, Watchmode prices, Trakt client

Slice: free-tv epg+prices+trakt. Repo: sensei-hq/free-tv.
Done: broadcastatlas EPG (+97 ch verified), Watchmode key live
(local + CI secret, priced cards in live UI test), TraktClient
(device auth, history, ratings, scrobble, id bridge) with 10 tests.
79 core, 50 curator, 9 UI green.
Remains: Trakt app registration (client id/secret) + sign-in UI +
player scrobble; KMDB/OMDb/Fanart; curator IMDb/EPG notes.
Next: user registers Trakt app, then sign-in UI slice.
Open questions: Tubi/YuppTV schemes still unverified.
Known-broken: none.
