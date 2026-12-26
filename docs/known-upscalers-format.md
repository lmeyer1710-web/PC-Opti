# known-upscalers.json

The list of upscaler DLLs Lathe may put into a game. It ships inside the app at
`crates/pcopti-win/assets/known-upscalers.json`. The swapper uses a file only if it is on this list.

## An entry

```json
{
  "kind": "dlss-super-resolution",
  "version": "310.2.1.0",
  "sha256": "<64 lower-case hex characters>",
  "source": "https://download.nvidia.com/...",
  "added": "2026-12-22"
}
```

| Field | Rule |
|---|---|
| `kind` | One of the names `kind_of` reads (`dlss-super-resolution`, `dlss-frame-generation`, `dlss-ray-reconstruction`, `fsr`, `xess` and so on). |
| `version` | The file's own version, four numbers. |
| `sha256` | SHA-256 of the exact file, lower case. |
| `source` | An https address on a vendor's own site or repository (NVIDIA, AMD GPUOpen, Intel). Never a game, a mirror or a forum. |
| `added` | `YYYY-MM-DD`. |

The app reads the whole list or none of it: one entry that breaks a rule (a source outside the vendor
prefixes, a bad date, a repeated hash, a repeated kind and version) makes it refuse the list, and then
nothing is swapped. The test `the_list_that_ships_in_the_app_follows_the_schema` fails the build for the same reasons.

## How a file is allowed

A file in a game's upgrade folder is used only when all of these hold: its Authenticode signature is
valid, its signer is one of the allowed publishers, and its kind, version and SHA-256 match one entry
**together**. A hash listed under another version or kind does not unlock it. An empty list refuses
every file. Tests for each case are in `crates/pcopti-core/src/upscalers.rs`.

## Adding one

```
python3 -I scripts/add-known-upscaler.py KIND VERSION SOURCE_URL FILE
```

Take `FILE` from the vendor's official download. The script checks the rules above, prints the entry,
and never overwrites one.
