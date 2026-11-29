# Checkpoint: metadata adapter layer shipped

Slice: free-tv adapters. Repo: sensei-hq/free-tv.
Done: MetadataProvider protocol + router (fan-out, dedupe, offer
merge), TMDB/TVMaze/AniList/Watchmode adapters, Watchmode key
plumbing, price UI, Movies focus fix. 69 core, 9 UI green (live incl).
Remains: Watchmode free key (user signup) to light up prices; KMDB,
OMDb, Fanart adapters; IMDb datasets + iptv-org EPG via curator.
Next: user adds WATCHMODE_API_KEY, or next slice (YouTube shelves).
Open questions: Tubi/YuppTV schemes still unverified.
Known-broken: none. iTunes Search video is dead (0 results) — parked.
