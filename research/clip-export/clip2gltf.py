#!/usr/bin/env python3
"""Put GTA VI clips (from `openrage clips <.#cd> --dump x.json`) on a skinned
glb (from `openrage model <.#dd> -o x.glb`) as glTF animations, so they play
in Blender. Standard library only.

  python clip2gltf.py model.glb dump.json [dump2.json ...] -o out.glb
         [--clip NAME ...] [--fps 30] [--positions BONE,BONE --csv out.csv]
         [--report]

Every clip whose tracks hit at least one bone of the model becomes one glTF
animation named after the clip (filter with --clip). Bones are matched by the
joaat hash of their lower-case name, as the game does. Track values are the
bone's local translation / rotation (x, y, z, w) / scale in game space; the glb
keeps game space under its axis-converting root node, so they go in unchanged.
A clip's layers (parts) play at once and animate different tracks; all are
merged. --positions writes each named bone's position at every sample (model
space, metres, game axes: x right, y forward, z up) for timing questions.
"""
import argparse
import csv
import json
import math
import struct
import sys


def joaat(s):
    h = 0
    for c in s.lower().encode():
        h = (h + c) & 0xFFFFFFFF
        h = (h + (h << 10)) & 0xFFFFFFFF
        h ^= h >> 6
    h = (h + (h << 3)) & 0xFFFFFFFF
    h ^= h >> 11
    h = (h + (h << 15)) & 0xFFFFFFFF
    return h


def read_glb(path):
    data = open(path, "rb").read()
    magic, _ver, _len = struct.unpack_from("<III", data, 0)
    if magic != 0x46546C67:
        sys.exit(f"{path}: not a glb")
    off, doc, binc = 12, None, b""
    while off < len(data):
        clen, ctype = struct.unpack_from("<II", data, off)
        chunk = data[off + 8: off + 8 + clen]
        if ctype == 0x4E4F534A:
            doc = json.loads(chunk.decode())
        elif ctype == 0x004E4942:
            binc = bytes(chunk)
        off += 8 + clen
    return doc, bytearray(binc)


def write_glb(path, doc, binc):
    while len(binc) % 4:
        binc.append(0)
    doc["buffers"] = [{"byteLength": len(binc)}]
    js = json.dumps(doc, separators=(",", ":")).encode()
    js += b" " * ((4 - len(js) % 4) % 4)
    total = 12 + 8 + len(js) + 8 + len(binc)
    with open(path, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, total))
        f.write(struct.pack("<II", len(js), 0x4E4F534A) + js)
        f.write(struct.pack("<II", len(binc), 0x004E4942) + bytes(binc))


# --- small matrix / quaternion helpers (column-major 4x4 as in glTF) ---

def mat_trs(m):
    sx = math.sqrt(m[0] ** 2 + m[1] ** 2 + m[2] ** 2) or 1.0
    sy = math.sqrt(m[4] ** 2 + m[5] ** 2 + m[6] ** 2) or 1.0
    sz = math.sqrt(m[8] ** 2 + m[9] ** 2 + m[10] ** 2) or 1.0
    r = [[m[0] / sx, m[4] / sy, m[8] / sz],
         [m[1] / sx, m[5] / sy, m[9] / sz],
         [m[2] / sx, m[6] / sy, m[10] / sz]]
    tr = r[0][0] + r[1][1] + r[2][2]
    if tr > 0:
        s = math.sqrt(tr + 1.0) * 2
        q = [(r[2][1] - r[1][2]) / s, (r[0][2] - r[2][0]) / s, (r[1][0] - r[0][1]) / s, 0.25 * s]
    elif r[0][0] > r[1][1] and r[0][0] > r[2][2]:
        s = math.sqrt(1.0 + r[0][0] - r[1][1] - r[2][2]) * 2
        q = [0.25 * s, (r[0][1] + r[1][0]) / s, (r[0][2] + r[2][0]) / s, (r[2][1] - r[1][2]) / s]
    elif r[1][1] > r[2][2]:
        s = math.sqrt(1.0 + r[1][1] - r[0][0] - r[2][2]) * 2
        q = [(r[0][1] + r[1][0]) / s, 0.25 * s, (r[1][2] + r[2][1]) / s, (r[0][2] - r[2][0]) / s]
    else:
        s = math.sqrt(1.0 + r[2][2] - r[0][0] - r[1][1]) * 2
        q = [(r[0][2] + r[2][0]) / s, (r[1][2] + r[2][1]) / s, 0.25 * s, (r[1][0] - r[0][1]) / s]
    return [m[12], m[13], m[14]], q, [sx, sy, sz]


def qnorm(q):
    n = math.sqrt(sum(c * c for c in q)) or 1.0
    return [c / n for c in q]


def qmul(a, b):
    ax, ay, az, aw = a
    bx, by, bz, bw = b
    return [aw * bx + ax * bw + ay * bz - az * by,
            aw * by - ax * bz + ay * bw + az * bx,
            aw * bz + ax * by - ay * bx + az * bw,
            aw * bw - ax * bx - ay * by - az * bz]


def qrot(q, v):
    x, y, z, w = q
    vx, vy, vz = v
    tx = 2 * (y * vz - z * vy)
    ty = 2 * (z * vx - x * vz)
    tz = 2 * (x * vy - y * vx)
    return [vx + w * tx + y * tz - z * ty, vy + w * ty + z * tx - x * tz, vz + w * tz + x * ty - y * tx]


def sample(track, frame):
    vals = track["values"]
    if not vals:
        return None
    f = min(max(frame, 0.0), len(vals) - 1)
    i0 = int(math.floor(f))
    i1 = min(i0 + 1, len(vals) - 1)
    a, b, t = vals[i0], vals[i1], f - i0
    if not a:
        return None
    if not b:
        b = a
    if track["format"] == 1:
        if sum(x * y for x, y in zip(a, b)) < 0:
            b = [-c for c in b]
        return qnorm([x + (y - x) * t for x, y in zip(a, b)])
    return [x + (y - x) * t for x, y in zip(a[:3], b[:3])]


SLOT = {0: "translation", 1: "rotation", 2: "scale"}


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("glb")
    ap.add_argument("dumps", nargs="+")
    ap.add_argument("-o", "--out")
    ap.add_argument("--clip", action="append", help="only these clips (repeatable)")
    ap.add_argument("--fps", type=float, default=30.0)
    ap.add_argument("--positions", help="comma-separated bone names for --csv")
    ap.add_argument("--csv")
    ap.add_argument("--report", action="store_true", help="print which tracks matched and which did not")
    ap.add_argument("--min-match", type=float, default=0.5,
                    help="skip a clip unless this share of its bones is in the model (default 0.5; ignored for --clip)")
    a = ap.parse_args()

    doc, binc = read_glb(a.glb)
    nodes = doc["nodes"]
    joints = set()
    for sk in doc.get("skins", []):
        joints.update(sk["joints"])
    by_hash = {}
    for i, n in enumerate(nodes):
        if "name" in n:
            by_hash.setdefault(joaat(n["name"]), i)
    parent = {}
    for i, n in enumerate(nodes):
        for c in n.get("children", []):
            parent[c] = i
    rest = {}
    for i, n in enumerate(nodes):
        if "matrix" in n:
            t, r, s = mat_trs(n.pop("matrix"))
            n["translation"], n["rotation"], n["scale"] = t, qnorm(r), s
        rest[i] = (n.get("translation", [0, 0, 0]), n.get("rotation", [0, 0, 0, 1]), n.get("scale", [1, 1, 1]))

    want_pos = [p.strip() for p in a.positions.split(",")] if a.positions else []
    pos_nodes = {}
    for name in want_pos:
        idx = by_hash.get(joaat(name))
        if idx is None:
            print(f"--positions: no bone {name} in the model", file=sys.stderr)
        else:
            pos_nodes[name] = idx
    root_joints = {j for j in joints if parent.get(j) not in joints}

    anims = doc.setdefault("animations", [])
    accessors = doc.setdefault("accessors", [])
    views = doc.setdefault("bufferViews", [])

    def add_floats(values, comps, minmax=False):
        while len(binc) % 4:
            binc.append(0)
        off = len(binc)
        flat = [x for v in values for x in (v if isinstance(v, list) else [v])]
        binc.extend(struct.pack(f"<{len(flat)}f", *flat))
        views.append({"buffer": 0, "byteOffset": off, "byteLength": len(flat) * 4})
        acc = {"bufferView": len(views) - 1, "componentType": 5126, "count": len(values),
               "type": {1: "SCALAR", 3: "VEC3", 4: "VEC4"}[comps]}
        if minmax:
            acc["min"], acc["max"] = [min(values)], [max(values)]
        accessors.append(acc)
        return len(accessors) - 1

    rows = []
    made = 0
    for dump_path in a.dumps:
        d = json.load(open(dump_path))
        for clip in d["clips"]:
            if a.clip and clip["name"].lower() not in {c.lower() for c in a.clip}:
                continue
            dur = max(clip["duration"], 1e-3)
            n = max(2, int(round(dur * a.fps)) + 1)
            times = [dur * k / (n - 1) for k in range(n)]
            chosen, unmatched, other = {}, set(), set()
            for part in clip["parts"]:
                an = d["animations"][part["animation"]]
                for tr in an["tracks"]:
                    if tr["track"] not in SLOT:
                        other.add(tr["kind_hash"] + "@" + tr["bone_hash"])
                        continue
                    node = by_hash.get(int(tr["bone_hash"], 16))
                    if node is None:
                        unmatched.add(tr["bone_hash"])
                        continue
                    chosen.setdefault((node, SLOT[tr["track"]]), (part, an, tr))
            if not chosen:
                print(f"{dump_path}: {clip['name']}: no track matches this model, skipped")
                continue
            hit = len({k[0] for k in chosen})
            share = hit / max(1, hit + len(unmatched))
            if not a.clip and share < a.min_match:
                print(f"{dump_path}: {clip['name']}: only {hit} of {hit + len(unmatched)} bones in this model, skipped (written for another model)")
                continue
            channels, samplers = [], []
            tin = add_floats(times, 1, minmax=True)
            keyed = {}
            for (node, path), (part, an, tr) in chosen.items():
                vals = []
                for t in times:
                    at = part["start"] + t * part["rate"]
                    frame = (min(max(at / an["duration"], 0), 1) * (an["frames"] - 1)) if an["duration"] > 0 and an["frames"] > 1 else 0
                    v = sample(tr, frame)
                    vals.append(v if v is not None else list(rest[node][{"translation": 0, "rotation": 1, "scale": 2}[path]]))
                keyed[(node, path)] = vals
                samplers.append({"input": tin, "output": add_floats(vals, 4 if path == "rotation" else 3), "interpolation": "LINEAR"})
                channels.append({"sampler": len(samplers) - 1, "target": {"node": node, "path": path}})
            anims.append({"name": clip["name"], "channels": channels, "samplers": samplers})
            made += 1
            bones_hit = len({k[0] for k in chosen})
            print(f"{clip['name']}: {dur:.2f} s, {bones_hit} bones animated, {len(unmatched)} bone tracks not in the model, {len(other)} other tracks")
            if a.report:
                print("  not in the model:", " ".join(sorted(unmatched)))
                print("  other tracks (kind@bone):", " ".join(sorted(other)))
            if pos_nodes:
                for k, t in enumerate(times):
                    world = {}

                    def fk(i):
                        if i in world:
                            return world[i]
                        tr_ = keyed.get((i, "translation"), [None] * n)[k] or rest[i][0]
                        rq = keyed.get((i, "rotation"), [None] * n)[k] or rest[i][1]
                        if i in root_joints or i not in parent or parent[i] not in joints:
                            world[i] = (list(tr_), list(rq))
                        else:
                            pt, pr = fk(parent[i])
                            off = qrot(pr, tr_)
                            world[i] = ([pt[0] + off[0], pt[1] + off[1], pt[2] + off[2]], qmul(pr, rq))
                        return world[i]
                    for name, idx in pos_nodes.items():
                        p, _ = fk(idx)
                        rows.append([clip["name"], f"{t:.3f}", name, f"{p[0]:.4f}", f"{p[1]:.4f}", f"{p[2]:.4f}"])
    if a.csv and rows:
        with open(a.csv, "w", newline="") as f:
            w = csv.writer(f)
            w.writerow(["clip", "time_s", "bone", "x", "y", "z"])
            w.writerows(rows)
        print(f"wrote {a.csv} ({len(rows)} rows)")
    if a.out:
        if not made:
            sys.exit("no clip matched the model; nothing written")
        write_glb(a.out, doc, binc)
        print(f"wrote {a.out} with {made} animations")


if __name__ == "__main__":
    main()
