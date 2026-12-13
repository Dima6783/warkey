"""Готовит модели для WARKEY: бойцов (один меш, 15 костей, без анимаций), оружие, предметы и руки. Анимацию считает сама игра.

  python tools/bake_models.py папка_с_исходниками

В папке лежат файлы авторов (все под CC0):
  swat.glb, adventurer.glb, hooded.glb   Quaternius, https://poly.pizza/u/Quaternius
  kenney.zip                             Kenney Blocky Characters 2.0, https://kenney.nl/assets/blocky-characters

  guns/*.glb, props/*.glb                оружие и предметы, адреса записаны в GUNS и PROPS ниже

Результат: warkey/models/*.glb и warkey/models/skins/*.png. Нужны numpy и pillow.

Каждая кость стоит в верхнем суставе части тела: Y смотрит вверх вдоль неё, вперёд это -Z.
Длины подогнаны под константы THIGH, SHIN, ARM в models.gd, поэтому подойдёт персонаж любых пропорций.
"""
import io
import json
import pathlib
import struct
import sys
import zipfile

import numpy as np

OUT = pathlib.Path(__file__).resolve().parent.parent / "warkey" / "models"
BONES = ["pelvis", "torso", "head", "arm0", "fore0", "hand0", "arm1", "fore1", "hand1", "thigh0", "shin0", "foot0", "thigh1", "shin1", "foot1"]
THIGH, SHIN, ARM = .42, .42, .31
HIP, SHOULDER_Y, SHOULDER_X, HEAD, ANKLE = .86, .48, .21, .76, .085
TYPES = {5121: "u1", 5123: "<u2", 5125: "<u4", 5126: "<f4"}
SIZE = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}


class Glb:
    def __init__(self, data):
        n = struct.unpack("<I", data[12:16])[0]
        self.j = json.loads(data[20:20 + n])
        self.bin = data[28 + n:]
        self.nodes = self.j["nodes"]
        self.parent = {c: i for i, x in enumerate(self.nodes) for c in x.get("children", [])}
        self.name = {x.get("name"): i for i, x in enumerate(self.nodes)}

    def read(self, i):
        a = self.j["accessors"][i]
        v = self.j["bufferViews"][a["bufferView"]]
        t, k = np.dtype(TYPES[a["componentType"]]), SIZE[a["type"]]
        at = v.get("byteOffset", 0) + a.get("byteOffset", 0)
        step = v.get("byteStride", t.itemsize * k)
        o = np.ndarray((a["count"], k), t, self.bin, at, (step, t.itemsize))
        return o / 255.0 if a.get("normalized") and t == "u1" else np.array(o)

    def local(self, i, over={}):
        x = {**self.nodes[i], **over}
        if "matrix" in x:
            return np.array(x["matrix"], float).reshape(4, 4).T
        m = np.eye(4)
        m[:3, :3] = turn(x.get("rotation", (0, 0, 0, 1))) * np.array(x.get("scale", (1, 1, 1)))
        m[:3, 3] = x.get("translation", (0, 0, 0))
        return m

    def world(self, i):
        m = self.local(i)
        return self.world(self.parent[i]) @ m if i in self.parent else m


def turn(q):
    x, y, z, w = np.array(q, float) / np.linalg.norm(q)
    return np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)], [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)], [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])


def frame(a, b=None):
    """Система кости: из сустава a к суставу b. Без b просто сдвиг."""
    m = np.eye(4)
    if b is not None:  # кратчайший поворот от «вниз» к направлению части тела
        d = (b - a) / np.linalg.norm(b - a)
        down = np.array([0, -1.0, 0])
        axis, c = np.cross(down, d), float(down @ d)
        m[:3, :3] = turn((*axis, 1 + c)) if c > -.999 else np.diag([1, -1, -1])
    m[:3, 3] = a
    return m


def bind(f, s):
    return np.diag([*s, 1.0]) @ np.linalg.inv(f)


def rest():
    """Поза стоя: в ней модель видна в редакторе"""
    o = {"pelvis": (0, HIP, 0), "torso": (0, HIP, 0), "head": (0, HIP + HEAD, 0)}
    for i, x in ((0, SHOULDER_X), (1, -SHOULDER_X)):
        for n, y in (("arm", 0), ("fore", ARM), ("hand", 2 * ARM)):
            o[f"{n}{i}"] = (x, HIP + SHOULDER_Y - y, 0)
    for i, x in ((0, -.1), (1, .1)):
        for n, y in (("thigh", THIGH + SHIN + ANKLE), ("shin", SHIN + ANKLE), ("foot", ANKLE)):
            o[f"{n}{i}"] = (x, y, 0)
    return o


def write(path, pos, nrm, idx, weights, binds, color=None, uv=None):
    order = np.argsort(-weights, axis=1)[:, :4]
    w = np.take_along_axis(weights, order, 1)
    w = w / w.sum(1, keepdims=True)
    order[w == 0] = 0
    chunks, views, acc = [], [], []

    def put(a, kind, comp, target=None, norm=False, bounds=False):
        data = a.tobytes()
        v = {"buffer": 0, "byteOffset": sum(map(len, chunks)), "byteLength": len(data)}
        if target:
            v["target"] = target
        views.append(v)
        chunks.append(data + b"\0" * (-len(data) % 4))
        x = {"bufferView": len(views) - 1, "componentType": comp, "count": a.size // SIZE[kind], "type": kind}
        if norm:
            x["normalized"] = True
        if bounds:
            x["min"], x["max"] = [a.min(0).tolist(), a.max(0).tolist()]
        acc.append(x)
        return len(acc) - 1

    at = {"POSITION": put(pos.astype("<f4"), "VEC3", 5126, 34962, bounds=True), "NORMAL": put(nrm.astype("<f4"), "VEC3", 5126, 34962),
          "JOINTS_0": put(order.astype("u1"), "VEC4", 5121, 34962), "WEIGHTS_0": put(w.astype("<f4"), "VEC4", 5126, 34962)}
    if color is not None:
        at["COLOR_0"] = put(np.round(color * 65535).astype("<u2"), "VEC4", 5123, 34962, True)
    if uv is not None:
        at["TEXCOORD_0"] = put(uv.astype("<f4"), "VEC2", 5126, 34962)
    ix = put(idx.astype("<u2" if len(pos) < 65536 else "<u4"), "SCALAR", 5123 if len(pos) < 65536 else 5125, 34963)
    ibm = put(np.array([binds[b].T for b in BONES]).astype("<f4"), "MAT4", 5126)
    stand = rest()
    nodes = [{"name": b, "translation": list(stand[b])} for b in BONES]
    n = len(BONES)
    nodes += [{"name": "body", "mesh": 0, "skin": 0}, {"name": path.stem, "children": list(range(n + 1))}]
    body = b"".join(chunks)
    j = {"asset": {"version": "2.0", "generator": "WARKEY bake_models.py"}, "scene": 0, "scenes": [{"nodes": [n + 1]}], "nodes": nodes,
         "skins": [{"joints": list(range(n)), "inverseBindMatrices": ibm}], "materials": [{"name": "body", "pbrMetallicRoughness": {"metallicFactor": 0, "roughnessFactor": .8}}],
         "meshes": [{"name": "body", "primitives": [{"attributes": at, "indices": ix, "material": 0}]}], "accessors": acc, "bufferViews": views, "buffers": [{"byteLength": len(body)}]}
    t = json.dumps(j, separators=(",", ":")).encode()
    t += b" " * (-len(t) % 4)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(struct.pack("<4sII", b"glTF", 2, 28 + len(t) + len(body)) + struct.pack("<I4s", len(t), b"JSON") + t + struct.pack("<I4s", len(body), b"BIN\0") + body)
    print(f"{path.name}: вершин {len(pos)}, треугольников {idx.size // 3}, {path.stat().st_size // 1024} КБ")


# ---------- Quaternius ----------
FLIP = np.diag([-1.0, 1, -1, 1])  # исходники смотрят на +Z, игра на -Z


def part_of(bone):
    """Кость автора -> {кость игры: доля}"""
    side = "0" if bone.endswith(".R") else "1"  # руки: 0 правая
    leg = "1" if bone.endswith(".R") else "0"   # ноги: 0 левая
    b = bone.split(".")[0]
    if b == "Abdomen":
        return {"pelvis": .5, "torso": .5}
    if b in ("Torso", "Chest", "Neck", "Shoulder"):
        return {"torso": 1}
    table = {"Head": "head", "UpperArm": "arm" + side, "LowerArm": "fore" + side, "UpperLeg": "thigh" + leg, "LowerLeg": "shin" + leg, "Foot": "foot" + leg}
    if b in table:
        return {table[b]: 1}
    return {"hand" + side: 1} if b == "Wrist" or b[:-1] in ("Index", "Middle", "Ring", "Pinky", "Thumb") else {"pelvis": 1}


def human(src, name, colors, skip=(), grip=("Idle_Gun", "Punch_Left")):
    g = Glb(src)
    joint = {}
    for i, x in enumerate(g.nodes):  # где кости стоят в исходной позе
        if "skin" in x:
            s = g.j["skins"][x["skin"]]
            for b, m in zip(s["joints"], g.read(s["inverseBindMatrices"])):
                joint.setdefault(g.nodes[b]["name"], FLIP @ g.world(i) @ np.linalg.inv(m.reshape(4, 4).T))
    # пальцы сжаты, как в анимации автора с оружием
    pose = dict(joint)
    over = {}
    for side, name_ in zip((".R", ".L"), grip):
        clip = next(a for a in g.j["animations"] if a["name"].endswith("|" + name_))
        for c in clip["channels"]:
            if side in g.nodes[c["target"]["node"]]["name"]:
                over.setdefault(c["target"]["node"], {})[c["target"]["path"]] = g.read(clip["samplers"][c["sampler"]]["output"])[0]
    for i in sorted(g.name.values()):
        b = g.nodes[i].get("name", "")
        if b in joint and b.split(".")[0][:-1] in ("Index", "Middle", "Ring", "Pinky", "Thumb"):
            pose[b] = pose[g.nodes[g.parent[i]]["name"]] @ g.local(i, over.get(i, {}))
    at = lambda b: joint[b][:3, 3]
    hip = (at("UpperLeg.L") + at("UpperLeg.R")) / 2
    P, N, C, W, I = [], [], [], [], []  # цвета в sRGB: так 8 бит хватает и на тёмные
    n = 0
    for i, x in enumerate(g.nodes):
        if "mesh" not in x or x.get("name") in skip:
            continue
        w = FLIP @ g.world(i)
        for p in g.j["meshes"][x["mesh"]]["primitives"]:
            a = p["attributes"]
            v = np.c_[g.read(a["POSITION"]), np.ones(g.j["accessors"][a["POSITION"]]["count"])] @ w.T
            nn = g.read(a["NORMAL"]) @ np.linalg.inv(w[:3, :3])
            ww = np.zeros((len(v), len(BONES)))
            if "skin" in x:
                s = g.j["skins"][x["skin"]]
                jn, jw = g.read(a["JOINTS_0"]), g.read(a["WEIGHTS_0"]).astype(float)
                jw /= jw.sum(1, keepdims=True)
                out, on = np.zeros_like(v), np.zeros_like(nn)
                for k, b in enumerate(s["joints"]):
                    b = g.nodes[b]["name"]
                    amount = np.where(jn == k, jw, 0).sum(1)
                    if not amount.any():
                        continue
                    m = pose[b] @ np.linalg.inv(joint[b])
                    out += amount[:, None] * (v @ m.T)
                    on += amount[:, None] * (nn @ np.linalg.inv(m[:3, :3]))
                    for t, share in part_of(b).items():
                        ww[:, BONES.index(t)] += amount * share
                v, nn = out, on
            else:
                ww[:, BONES.index("torso")] = 1
            mat = g.j["materials"][p["material"]]["name"]
            rgb = [int(colors.get(mat, "888888")[q:q + 2], 16) / 255 for q in (0, 2, 4)]
            P.append(v[:, :3]); N.append(nn / np.linalg.norm(nn, axis=1, keepdims=True)); W.append(ww)
            C.append(np.tile([*rgb, 1], (len(v), 1)))
            I.append(g.read(p["indices"]).ravel() + n)
            n += len(v)
    P, W = np.concatenate(P), np.concatenate(W)
    top = P[W[:, 2] > .9]
    skull = np.array([0, (top[:, 1].min() + top[:, 1].max()) / 2, (top[:, 2].min() + top[:, 2].max()) / 2])
    k = (HIP + HEAD) / skull[1]
    B = {"pelvis": bind(frame(hip), (k, k, k)), "head": bind(frame(skull), (k, k, k))}
    sh = at("UpperArm.R")
    B["torso"] = bind(frame(hip), (np.clip(SHOULDER_X / abs(sh[0]), .85 * k, 1.15 * k), SHOULDER_Y / (sh[1] - hip[1]), k))
    for i, s in ((0, ".R"), (1, ".L")):
        a, b, c = at("UpperArm" + s), at("LowerArm" + s), at("Wrist" + s)
        palm = c + (c - b) / np.linalg.norm(c - b) * .085  # середина кулака: сюда ложится рукоять
        B[f"arm{i}"] = bind(frame(a, b), (k, ARM / np.linalg.norm(b - a), k))
        B[f"fore{i}"] = bind(frame(b, palm), (k, ARM / np.linalg.norm(palm - b), k))
        B[f"hand{i}"] = bind(frame(palm, palm + (palm - b)), (k, k, k))
    for i, s in ((0, ".L"), (1, ".R")):
        a, b = at("UpperLeg" + s), at("LowerLeg" + s)
        e = (joint["LowerLeg" + s] @ g.local(g.name["LowerLeg" + s + "_end"]))[:3, 3]
        sole = P[W[:, BONES.index(f"foot{i}")] > .5][:, 1].min()
        e = b + (e - b) * min(1.0, (b[1] - sole - .1) / (b[1] - e[1]))  # щиколотка на высоте 10 см
        B[f"thigh{i}"] = bind(frame(a, b), (k, THIGH / np.linalg.norm(b - a), k))
        B[f"shin{i}"] = bind(frame(b, e), (k, SHIN / np.linalg.norm(e - b), k))
        B[f"foot{i}"] = bind(frame(e), (k, np.clip(ANKLE / (e[1] - sole), .6 * k, 1.5 * k), k))
        print(f"  {name}{s}: рост x{k:.2f}, бедро {np.linalg.norm(b - a):.2f}, голень {np.linalg.norm(e - b):.2f}, щиколотка {e.round(2)}, подошва {sole:.3f}, плечо {at('UpperArm' + s).round(2)}")
    N, C, I = np.concatenate(N), np.concatenate(C), np.concatenate(I)
    write(OUT / (name + ".glb"), P, N, I, W, B, color=C)
    arm(name, P, N, I, W, B, C)


ARMS = {}  # руки для вида от первого лица


def arm(name, P, N, I, W, B, C, thin=1.0):
    """Предплечье с кистью отдельно от тела. Локоть в нуле, кисть внизу на расстоянии ARM"""
    for i in (0, 1):
        f, h = W[:, BONES.index(f"fore{i}")], W[:, BONES.index(f"hand{i}")]
        keep = (f + h > .49)[I.reshape(-1, 3)].all(1)
        ix = I.reshape(-1, 3)[keep].ravel()
        used, ix = np.unique(ix, return_inverse=True)
        down = np.eye(4)
        down[1, 3] = -ARM
        a = (h / np.maximum(f + h, 1e-6))[used, None]
        mf, mh = B[f"fore{i}"], down @ B[f"hand{i}"]
        v = np.c_[P[used], np.ones(len(used))]
        p = (v @ mf.T * (1 - a) + v @ mh.T * a)[:, :3]
        p[:, [0, 2]] *= thin
        n = N[used] @ np.linalg.inv(mf[:3, :3]) * (1 - a) + N[used] @ np.linalg.inv(mh[:3, :3]) * a
        ARMS[f"{name}{i}"] = {"body": (p, n, ix.ravel(), C[used])}


# ---------- Оружие и предметы ----------
# модель: адрес на poly.pizza, рукоять в исходнике (x, y), масштаб, части магазина, место левой руки (x, y), цвета
WOOD = {"Wood": "b0683a", "DarkWood": "8a4b28"}
GUNS = {
    "chizh": ("J3i9KDQ3kt", (-.13, -.1), .125, (), None, {}),
    "filin": ("Jyn9qex4ba", (-.1, -.05), .14, (), None, WOOD),
    "osa": ("7ehatxr7FY", (-.06, -.01), .165, (12,), (1.35, .3), {}),
    "bobr": ("DcNE0HVdW8", (.11, -.25), .165, (), (1.9, .0), WOOD),
    "vyp": ("Bgvuu4CUMV", (-.06, .01), .165, (10,), (1.75, .45), {}),
    "kryazh": ("K2lXTYFSLC", (0, .06), .165, (7,), (2.0, .3), WOOD),
    "tsaplya": ("ASOMZIErq3", (-.16, -.13), .15, (), (2.2, -.1), {"Green": "6d8a5b"}),
    "nozh": ("D81P2smzCy", (-.18, -.18), .25, (), None, {}),
    "he": ("xnuUzBTsUg", (.25, -.33), .18, (), None, {}),
    "smoke": ("XUmfh7lPiP", (.28, -.46), .165, (), None, {"Red": "8fa5aa", "DarkRed": "5f767c", "Grey": "dfe6e4"}),
}
PROPS = {"crate": ("NlXe0ZJGUd", {}), "box": ("B79i6fHgVU", {"Blue": "eeeeee", "Grey": "b4b4b4"}), "chest": ("vXaxy7ortM", {}), "container": ("vzzCNUB6Zn", {}), "container2": ("h5RUr3vlcS", {}),
         "barrel": ("1orHe0kCc1", {}), "window": ("n88WAcjzTv", {"Glass": "23454d", "White": "f3ecde"}), "door": ("NjrIKzZLYv", {"wood": "f0f0f0"}), "lamp": ("74FEuNrLJ5", {"lamp": "ffe6a0", "metal": "23454d"}), "bomb": ("PtqkseZo9O", {"Grey": "5b666b"})}
TURN = np.array([[0, 0, 1, 0], [0, 1, 0, 0], [-1, 0, 0, 0], [0, 0, 0, 1.0]])  # ствол с +X на -Z


def srgb(c):
    c = np.clip(np.array(c, float), 0, 1)
    return np.where(c < .0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - .055)


def flat(src, colors, m=None, lift=1.0):
    """Вся модель одним куском с цветами в вершинах. Цвет с картинки берётся из середины треугольника"""
    g = Glb(src)
    out = []
    for i, x in enumerate(g.nodes):
        if "mesh" not in x:
            continue
        w = (np.eye(4) if m is None else m) @ g.world(i)
        for p in g.j["meshes"][x["mesh"]]["primitives"]:
            a = p["attributes"]
            ix = g.read(p["indices"]).ravel()
            v = (np.c_[g.read(a["POSITION"]), np.ones(g.j["accessors"][a["POSITION"]]["count"])] @ w.T)[:, :3][ix]
            n = (g.read(a["NORMAL"]) @ np.linalg.inv(w[:3, :3]))[ix]
            if np.linalg.det(w[:3, :3]) < 0:
                q = np.arange(len(ix)).reshape(-1, 3)[:, ::-1].ravel()
                v, n = v[q], n[q]
            mat = g.j["materials"][p["material"]]
            pbr = mat.get("pbrMetallicRoughness", {})
            if mat["name"] in colors:
                c = np.tile([int(colors[mat["name"]][q:q + 2], 16) / 255 for q in (0, 2, 4)], (len(ix), 1))
            elif "baseColorTexture" in pbr:
                from PIL import Image
                im = g.j["images"][g.j["textures"][pbr["baseColorTexture"]["index"]]["source"]]
                b = g.j["bufferViews"][im["bufferView"]]
                pic = np.array(Image.open(io.BytesIO(g.bin[b.get("byteOffset", 0):][:b["byteLength"]])).convert("RGB")) / 255
                uv = g.read(a["TEXCOORD_0"])[ix].reshape(-1, 3, 2).mean(1) % 1
                c = np.repeat(pic[(uv[:, 1] * (pic.shape[0] - 1)).astype(int), (uv[:, 0] * (pic.shape[1] - 1)).astype(int)], 3, 0)
            else:
                c = np.tile(srgb(pbr.get("baseColorFactor", (1, 1, 1, 1))[:3]) ** lift, (len(ix), 1))
            out.append(np.c_[v, n / np.linalg.norm(n, axis=1, keepdims=True), c, np.ones(len(ix))])
    return np.concatenate(out)


def weld(t):
    u, ix = np.unique(np.round(t, 5), axis=0, return_inverse=True)
    return u[:, :3], u[:, 3:6], ix.ravel(), u[:, 6:]


def pieces(t):
    """Номер цельной детали для каждого треугольника"""
    v = t[:, :3]
    _, ix = np.unique(np.round(v / np.ptp(v, axis=0).max(), 4), axis=0, return_inverse=True)
    ix = ix.reshape(-1, 3)
    up = np.arange(ix.max() + 1)

    def root(a):
        while up[a] != a:
            up[a] = up[up[a]]
            a = up[a]
        return a
    for a, b, c in ix:
        up[root(a)] = root(b)
        up[root(b)] = root(c)
    return np.unique([root(a) for a in ix[:, 0]], return_inverse=True)[1].ravel()


def scene(path, items):
    """items: имя -> {часть: (точки, нормали, индексы, цвета) или точка-метка}"""
    chunks, views, acc, meshes, nodes, roots = [], [], [], [], [], []

    def put(a, kind, comp, target, norm=False, bounds=False):
        data = a.tobytes()
        views.append({"buffer": 0, "byteOffset": sum(map(len, chunks)), "byteLength": len(data), "target": target})
        chunks.append(data + b"\0" * (-len(data) % 4))
        x = {"bufferView": len(views) - 1, "componentType": comp, "count": a.size // SIZE[kind], "type": kind}
        if norm:
            x["normalized"] = True
        if bounds:
            x["min"], x["max"] = a.min(0).tolist(), a.max(0).tolist()
        acc.append(x)
        return len(acc) - 1
    tris = 0
    for name, parts in items.items():
        kids = []
        for part, x in parts.items():
            node = {"name": f"{name}_{part}"}
            if isinstance(x, tuple):
                p, n, ix, c = x
                tris += len(ix) // 3
                at = {"POSITION": put(p.astype("<f4"), "VEC3", 5126, 34962, bounds=True), "NORMAL": put(n.astype("<f4"), "VEC3", 5126, 34962),
                      "COLOR_0": put(np.round(c * 65535).astype("<u2"), "VEC4", 5123, 34962, True)}
                meshes.append({"name": f"{name}_{part}", "primitives": [{"attributes": at, "indices": put(ix.astype("<u2"), "SCALAR", 5123, 34963), "material": 0}]})
                node["mesh"] = len(meshes) - 1
            else:
                node["translation"] = [float(q) for q in x]
            nodes.append(node)
            kids.append(len(nodes) - 1)
        nodes.append({"name": name, "children": kids})
        roots.append(len(nodes) - 1)
    nodes.append({"name": path.stem, "children": roots})
    body = b"".join(chunks)
    j = {"asset": {"version": "2.0", "generator": "WARKEY bake_models.py"}, "scene": 0, "scenes": [{"nodes": [len(nodes) - 1]}], "nodes": nodes, "materials": [{"name": "body", "pbrMetallicRoughness": {"metallicFactor": 0, "roughnessFactor": .7}}],
         "meshes": meshes, "accessors": acc, "bufferViews": views, "buffers": [{"byteLength": len(body)}]}
    t = json.dumps(j, separators=(",", ":")).encode()
    t += b" " * (-len(t) % 4)
    path.write_bytes(struct.pack("<4sII", b"glTF", 2, 28 + len(t) + len(body)) + struct.pack("<I4s", len(t), b"JSON") + t + struct.pack("<I4s", len(body), b"BIN\0") + body)
    print(f"{path.name}: моделей {len(items)}, треугольников {tris}, {path.stat().st_size // 1024} КБ")


def guns(src):
    """Рукоять каждого ствола оказывается в точке (0, -.07, .02), ствол смотрит на -Z"""
    items = {}
    for name, (_, grip, k, mag, fore, colors) in GUNS.items():
        m = np.diag([k, k, k, 1.0]) @ TURN
        shift = np.array([0, -.07, .02]) - (m @ np.array([*grip, 0, 1]))[:3]
        m[:3, 3] = shift
        t = flat((src / (name + ".glb")).read_bytes(), colors, m, .7)  # светлее: в тени чёрное оружие сливалось с картинкой
        of = np.repeat(np.isin(pieces(t), mag), 3)
        o = {"body": weld(t[~of])}
        if mag:
            o["mag"] = weld(t[of])
        v = t[:, :3]
        front = v[v[:, 2] < v[:, 2].min() + .004]
        o["tip"] = np.array([0, (front[:, 1].min() + front[:, 1].max()) / 2, v[:, 2].min()])
        o["sight"] = np.array([0, v[:, 1].max(), 0])
        if fore:
            o["fore"] = (m @ np.array([*fore, 0, 1]))[:3]
        items[name] = o
        print(f"  {name}: длина {np.ptp(v[:, 2]):.2f}, дуло {o['tip'].round(3)}, верх {v[:, 1].max():.3f}")
    scene(OUT / "guns.glb", items)


def props(src):
    """Предметы стоят на полу в середине клетки размером 1 x 1 x 1. Окна, двери и лампы висят на стене: она сзади, в z = 0"""
    items = {}
    for name, (_, colors) in PROPS.items():
        t = flat((src / (name + ".glb")).read_bytes(), colors)
        lo, hi = t[:, :3].min(0), t[:, :3].max(0)
        if name == "lamp":
            t[:, :3] *= [1, 1, -1]
            t[:, 5] *= -1
            t = t.reshape(-1, 3, 10)[:, ::-1].reshape(-1, 10)
            t[:, :3] *= 2.4
        elif name == "bomb":  # .36 в поперечнике, лежит на полу
            t[:, :3] = (t[:, :3] - [(lo[0] + hi[0]) / 2, lo[1], (lo[2] + hi[2]) / 2]) * .36 / (hi[0] - lo[0])
        elif name in ("window", "door"):
            t[:, :3] = (t[:, :3] - [(lo[0] + hi[0]) / 2, lo[1], lo[2]]) / (hi[1] - lo[1])
        elif name == "barrel":
            t[:, :3] = (t[:, :3] - [0, lo[1], 0]) / (hi[1] - lo[1])
        else:  # коробки занимают клетку целиком
            s = hi - lo
            t[:, :3] = (t[:, :3] - [(lo[0] + hi[0]) / 2, lo[1], (lo[2] + hi[2]) / 2]) / s
            n = t[:, 3:6] * s
            t[:, 3:6] = n / np.linalg.norm(n, axis=1, keepdims=True)
        items[name] = {"body": weld(t)}
    scene(OUT / "props.glb", items)


# ---------- Kenney ----------
def cut(tris, y):
    """Режет треугольники плоскостью: в этом месте нога или рука сгибается"""
    out = []
    for t in tris:
        up = [v for v in t if v[1] > y + 1e-6]
        if len(up) in (0, 3) or all(v[1] >= y - 1e-6 for v in t):
            out.append(t)
            continue
        hi, lo = [], []
        for q in range(3):
            a, b = t[q], t[(q + 1) % 3]
            (hi if a[1] >= y else lo).append(a)
            if (a[1] - y) * (b[1] - y) < 0:
                m = a + (b - a) * ((y - a[1]) / (b[1] - a[1]))
                hi.append(m)
                lo.append(m)
        for poly in (hi, lo):
            out += [np.array([poly[0], poly[q], poly[q + 1]]) for q in range(1, len(poly) - 1)]
    return np.array(out)


def blocky(z, skins):
    raw = lambda c: Glb(z.read(f"Models/GLB format/character-{c}.glb"))
    g = raw("a")
    P, W, n = [], [], 0
    knee, ankle, elbow = .545, .09, 1.375
    for part, joints in (("torso", [("torso", -9)]), ("head", [("head", -9)]), ("arm-right", [("arm0", elbow), ("fore0", -9)]), ("arm-left", [("arm1", elbow), ("fore1", -9)]),
                         ("leg-left", [("thigh0", knee), ("shin0", ankle), ("foot0", -9)]), ("leg-right", [("thigh1", knee), ("shin1", ankle), ("foot1", -9)])):
        i = g.name[part]
        p = g.j["meshes"][g.nodes[i]["mesh"]]["primitives"][0]
        w = FLIP @ g.world(i)
        a = p["attributes"]
        v = (np.c_[g.read(a["POSITION"]), np.ones(g.j["accessors"][a["POSITION"]]["count"])] @ w.T)[:, :3]
        nn = g.read(a["NORMAL"]) @ np.linalg.inv(w[:3, :3])
        full = np.c_[v, nn / np.linalg.norm(nn, axis=1, keepdims=True), g.read(a["TEXCOORD_0"])]
        t = full[g.read(p["indices"]).ravel()].reshape(-1, 3, 8)
        for _, y in joints[:-1]:
            t = cut(t, y)
        t = t.reshape(-1, 8)
        ww = np.zeros((len(t), len(BONES)))
        for q, (b, y) in enumerate(joints):
            above = joints[q - 1][1] if q else 9
            ww[(t[:, 1] > y + 1e-5) & (t[:, 1] < above - 1e-5), BONES.index(b)] = 1
            if q:
                ring = abs(t[:, 1] - above) < 1e-5
                ww[ring, BONES.index(b)] = ww[ring, BONES.index(joints[q - 1][0])] = .5
        P.append(t)
        W.append(ww)
    full, ix = np.unique(np.round(np.concatenate([np.concatenate(P), np.concatenate(W)], 1), 6), axis=0, return_inverse=True)
    v = lambda x, y: np.array([x, y, 0.0])
    B = {"pelvis": bind(frame(v(0, 1)), (.52, .64, .45)), "torso": bind(frame(v(0, 1)), (.52, .64, .45)), "head": bind(frame(v(0, 2.3)), (.45, .45, .45))}
    for i, x in ((0, .6), (1, -.6)):
        B[f"arm{i}"] = bind(frame(np.array([x, 1.8, .1])), (.45, ARM / .425, .45))
        B[f"fore{i}"] = bind(frame(np.array([x, elbow, .1])), (.45, ARM / .425, .45))
        B[f"hand{i}"] = bind(frame(np.array([x, .95, .1])), (.45, .7, .45))
    for i, x in ((0, -.2), (1, .2)):
        B[f"thigh{i}"] = bind(frame(v(x, 1)), (.52, THIGH / .455, .5))
        B[f"shin{i}"] = bind(frame(v(x, knee)), (.52, SHIN / .455, .5))
        B[f"foot{i}"] = bind(frame(v(x, ankle)), (.52, ANKLE / ankle, .5))
    write(OUT / "cube.glb", full[:, :3], full[:, 3:6], ix.ravel(), full[:, 8:], B, uv=full[:, 6:8])
    uv, w = full[:, 6:8], full[:, 8:]
    for c in skins:  # руки каждого облика: цвет с картинки
        from PIL import Image
        pic = np.array(Image.open(io.BytesIO(z.read(f"Models/GLB format/Textures/texture-{c}.png"))).convert("RGB")) / 255
        tri = ix.ravel().reshape(-1, 3)
        mid = uv[tri].mean(1) % 1
        col = np.repeat(pic[(mid[:, 1] * pic.shape[0]).astype(int), (mid[:, 0] * pic.shape[1]).astype(int)], 3, 0)
        one = tri.ravel()
        arm(c, full[one, :3], full[one, 3:6], np.arange(len(one)), w[one], B, np.c_[col, np.ones(len(col))], .48)
    (OUT / "skins").mkdir(exist_ok=True)
    for c in skins:
        same = all(np.allclose(raw(c).read(p["attributes"]["TEXCOORD_0"]), g.read(q["attributes"]["TEXCOORD_0"])) for m, o in zip(raw(c).j["meshes"], g.j["meshes"]) for p, q in zip(m["primitives"], o["primitives"]))
        (OUT / "skins" / f"{c}.png").write_bytes(z.read(f"Models/GLB format/Textures/texture-{c}.png"))
        print(f"  облик {c}, развёртка та же: {same}")


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    src = pathlib.Path(sys.argv[1])
    skin = {"Skin": "d9a37c", "Eyebrows": "3a2a20", "Eye": "1c1a18", "Hair": "4a3022", "Visor": "0e1d24"}
    human((src / "swat.glb").read_bytes(), "swat", {**skin, "Swat": "2f7f8d", "Swat_Black": "22353d"})
    human((src / "adventurer.glb").read_bytes(), "adventurer", {**skin, "Green": "7d3f2b", "LightGreen": "c25f3c", "Brown": "d9a441", "Brown2": "5b4638", "Grey": "5c5652", "Black": "2b2624", "Gold": "e8c468"})
    human((src / "hooded.glb").read_bytes(), "hooded", {**skin, "Brown": "c25f3c", "Brown2": "7d3f2b", "LightBrown": "d9a441", "DarkBrown": "4a3a35", "Black": "3a302d", "White": "e9ddc8", "Gold": "e8c468", "Metal": "9aa3a5", "Metal_Dark": "5c6467"}, skip=("Sword",))
    blocky(zipfile.ZipFile(src / "kenney.zip"), "dhjk")
    scene(OUT / "arms.glb", ARMS)
    guns(src / "guns")
    props(src / "props")
