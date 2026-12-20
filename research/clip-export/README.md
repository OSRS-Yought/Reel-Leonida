# Clip export: GTA VI animations into Blender

Research tool, not part of the mod. Turns game clip dictionaries (`.#cd`) into
glTF animations on the models openRAGE already exports, so clips can be
watched in Blender and measured (for example: when a hand is inside a cooler).

## Pieces

- `openrage-clips-dump.patch`: adds `--dump <file.json>` to openRAGE's `clips`
  command. Applies to openRAGE (github.com/Two-Play/openRAGE, GPL-3.0) at commit
  `e1a9439`. The dump holds every clip (its layers: animation, start, end,
  rate) and every track (bone hash, kind hash, value at every frame).
- `openrage-clipdump-win64.exe.gz`: that patched openRAGE CLI built for Windows
  (`cargo build --release -p openrage-cli --target x86_64-pc-windows-gnu`).
  Same GPL-3.0 licence as openRAGE; source = upstream commit + the patch.
  SHA-256 of the unpacked exe in `.sha256`.
- `clip2gltf.py` (Python 3, standard library only): puts the dumped clips on a
  skinned `.glb` as glTF animations, and with `--positions` writes bone
  positions over time to CSV.

## Use

    set OPENRAGE_GAME_DIR=D:\Games\Grand Theft Auto VI\game
    openrage clips "anim.rpf/anim/.../carry@iguana@carried@rh.#cd" --dump iguana_rh.json
    openrage model "packs.rpf/packs/base/models/metapeds_c.rpf/<model>_body_00.#dd" -o iguana.glb
    python clip2gltf.py iguana.glb iguana_rh.json -o iguana_rh_anim.glb --report

Bones are matched by joaat of the lower-case bone name. Values are local bone
transforms in game space; the glb keeps game space under its axis root, so
they apply unchanged. Clip layers are merged (body, fingers and helper bones
come in separate layers at different frame rates).
