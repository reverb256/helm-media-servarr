# Vault — non-arr content lane

Content that is NOT a movie and NOT a TV show lives here:

- `Documentaries/` — docs that have no (or no correct) TMDb entry / came from non-scene sources
- `Web/` — YouTube rips, news clips, talks, activist/stream content
- `Extras/` — featurettes, shorts, deleted scenes, making-ofs

## Rules

- Movies and shows NEVER go here — those go through Radarr/Sonarr (the `krash2-import` fleet job or manual add).
- The vault is mounted into Jellyfin as `/vault` and served by the **Other Videos** library (homevideos type).
- Ownership: `1000:1000`, files `644`, dirs `755` (the arr + jellyfin users must be able to read).

## Filing

Use the tool (from anywhere on nexus):

    file-to-vault.sh <path> <Documentaries|Web|Extras> ["Optional New Name"]

It moves the item, fixes ownership, and prints how to trigger a Jellyfin scan
(the nightly scan also picks it up automatically).

## History

Created 2026-09-15 to give the krash2-import leftovers (obfuscated files, non-scene
docs, featurettes) a managed home instead of leaving them stranded in the download
staging dir or deleting them.
