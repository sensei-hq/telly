# Checkpoint: bundled TMDB key shipped

Slice: free-tv TMDB build key + metadata adapters. Repo: sensei-hq/free-tv.
Done: TMDB key injected at build time (xcconfig + CI secret), BYOK
override in Settings, TMDB attribution in About, README. 50 core, 9 UI
green; live trending verified from bundled key on simulator.
Remains: adapter layer (protocol + router), iTunes first, then TVMaze,
AniList, keyed sources (KMDB/OMDb/Watchmode/Fanart), curator notes.
Next: MetadataProvider protocol + router + iTunes adapter with tests.
Open questions: KMDB/OMDb/Watchmode/Fanart keys need user signup.
Known-broken: none. (/sensei:checkpoint unavailable in this runtime.)
