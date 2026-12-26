#!/usr/bin/env python3
"""Turns the APK that Godot exports without Gradle into one a Quest starts in VR.

    python3 tools/patch_apk.py in.apk out.apk path/to/libopenxr_loader.so

It adds the Khronos OpenXR loader (the export template does not carry one) and the lines of the
Android manifest that the loader and the headset need. The result is unsigned: run zipalign and
apksigner on it afterwards (tools/build_apk.sh does both)."""
import struct
import sys
import zipfile

ANDROID = "http://schemas.android.com/apk/res/android"
RES_ID = {"name": 0x01010003, "authorities": 0x01010018, "value": 0x01010024, "required": 0x0101028E}
STRING, BOOL = 0x03, 0x12
NONE = 0xFFFFFFFF


class Node:
    def __init__(self, name, attrs=None, children=None, ns=None, line=1):
        self.name, self.ns, self.line = name, ns, line
        self.attrs = attrs or []          # [ns, name, resource id or None, type, value]
        self.children = children or []

    def get(self, name):
        return next((a[4] for a in self.attrs if a[1] == name), None)

    def find(self, name):
        return [c for c in self.children if c.name == name]


def attr(name, value):
    kind = BOOL if isinstance(value, bool) else STRING
    return [ANDROID, name, RES_ID[name], kind, value]


def element(tag, children=None, **attrs):
    return Node(tag, sorted((attr(k, v) for k, v in attrs.items()), key=lambda a: a[2]), children)


# ---------------------------------------------------------------- reading binary XML

def read_pool(chunk):
    count, _styles, flags, start, _ = struct.unpack_from("<5I", chunk, 8)
    utf8 = flags & 0x100
    out = []
    for i in range(count):
        at = start + struct.unpack_from("<I", chunk, 28 + 4 * i)[0]
        if utf8:
            at += 2 if chunk[at] & 0x80 else 1                # length in characters, not needed
            n = chunk[at]
            at += 1
            if n & 0x80:
                n = ((n & 0x7F) << 8) | chunk[at]
                at += 1
            out.append(chunk[at:at + n].decode("utf-8", "replace"))
        else:
            n = struct.unpack_from("<H", chunk, at)[0]
            at += 2
            if n & 0x8000:
                n = ((n & 0x7FFF) << 16) | struct.unpack_from("<H", chunk, at)[0]
                at += 2
            out.append(chunk[at:at + 2 * n].decode("utf-16-le"))
    return out


def parse(data):
    kind, header, size = struct.unpack_from("<HHI", data, 0)
    assert kind == 0x0003 and size == len(data), "not a binary XML file"
    strings, ids, namespaces, stack, root = [], [], [], [], None
    s = lambda i: None if i == NONE else strings[i]
    at = header
    while at < len(data):
        kind, header, size = struct.unpack_from("<HHI", data, at)
        chunk = data[at:at + size]
        if kind == 0x0001:
            strings = read_pool(chunk)
        elif kind == 0x0180:
            ids = list(struct.unpack_from("<%dI" % ((size - header) // 4), chunk, header))
        elif kind == 0x0100:
            prefix, uri = struct.unpack_from("<II", chunk, 16)
            namespaces.append((s(prefix), s(uri)))
        elif kind == 0x0102:
            line = struct.unpack_from("<I", chunk, 8)[0]
            ns, name, start, each, count = struct.unpack_from("<IIHHH", chunk, 16)
            node = Node(s(name), ns=s(ns), line=line)
            for k in range(count):
                base = 16 + start + each * k
                a_ns, a_name, raw, _sz, _res, a_type, value = struct.unpack_from("<IIIHBBI", chunk, base)
                res = ids[a_name] if a_name < len(ids) else None
                if a_type == STRING:
                    value = s(value)
                elif a_type == BOOL:
                    value = value != 0
                node.attrs.append([s(a_ns), s(a_name), res, a_type, value])
            if stack:
                stack[-1].children.append(node)
            else:
                root = node
            stack.append(node)
        elif kind == 0x0103:
            stack.pop()
        at += size
    return root, namespaces


# ---------------------------------------------------------------- writing binary XML

def build(root, namespaces):
    with_id, plain = {}, []

    def walk(n):
        for a in n.attrs:
            if a[2] is not None:
                with_id[a[1]] = a[2]
        for c in n.children:
            walk(c)

    walk(root)
    strings = sorted(with_id, key=with_id.get)           # these first: the resource map follows their order
    index = {name: i for i, name in enumerate(strings)}

    def ref(text):
        if text is None:
            return NONE
        if text not in index:
            index[text] = len(strings)
            strings.append(text)
        return index[text]

    body = bytearray()

    def emit(n):
        attrs = bytearray()
        for a_ns, a_name, _res, a_type, value in n.attrs:
            raw = NONE
            if a_type == STRING:
                raw = data = ref(value)
            elif a_type == BOOL:
                data = NONE if value else 0
            else:
                data = value
            attrs.extend(struct.pack("<IIIHBBI", ref(a_ns), ref(a_name), raw, 8, 0, a_type, data))
        head = struct.pack("<IIIIHHHHHH", n.line, NONE, ref(n.ns), ref(n.name), 20, 20, len(n.attrs), 0, 0, 0)
        body.extend(struct.pack("<HHI", 0x0102, 16, 8 + len(head) + len(attrs)) + head + attrs)
        for c in n.children:
            emit(c)
        body.extend(struct.pack("<HHIIIII", 0x0103, 16, 24, n.line, NONE, ref(n.ns), ref(n.name)))

    opening = bytearray()
    for prefix, uri in namespaces:
        opening.extend(struct.pack("<HHIIIII", 0x0100, 16, 24, 1, NONE, ref(prefix), ref(uri)))
    emit(root)
    for prefix, uri in reversed(namespaces):
        body.extend(struct.pack("<HHIIIII", 0x0101, 16, 24, 1, NONE, ref(prefix), ref(uri)))

    offsets, text = [], bytearray()
    for string in strings:
        offsets.append(len(text))
        raw = string.encode("utf-16-le")
        text.extend(struct.pack("<H", len(raw) // 2) + raw + b"\0\0")
    text.extend(b"\0" * (-len(text) % 4))
    start = 28 + 4 * len(strings)
    pool = struct.pack("<HHIIIIII", 0x0001, 28, start + len(text), len(strings), 0, 0, start, 0)
    pool += struct.pack("<%dI" % len(offsets), *offsets) + text
    ids = [with_id[n] for n in strings[:len(with_id)]]
    resmap = struct.pack("<HHI%dI" % len(ids), 0x0180, 8, 8 + 4 * len(ids), *ids)
    whole = pool + resmap + bytes(opening) + bytes(body)
    return struct.pack("<HHI", 0x0003, 8, 8 + len(whole)) + whole


# ---------------------------------------------------------------- what the headset needs

def patch_manifest(data):
    root, namespaces = parse(data)
    app = root.find("application")[0]
    launchers = 0
    for owner in app.find("activity") + app.find("activity-alias"):
        for flt in owner.find("intent-filter"):
            if any(c.get("name") == "android.intent.action.MAIN" for c in flt.find("action")):
                for category in ("org.khronos.openxr.intent.category.IMMERSIVE_HMD", "com.oculus.intent.category.VR"):
                    if not any(c.get("name") == category for c in flt.find("category")):
                        flt.children.append(element("category", name=category))
                launchers += 1
    assert launchers, "no launcher activity found"
    app.children.append(element("meta-data", name="com.oculus.supportedDevices", value="quest2|quest3|quest3s|questpro"))

    before = [element("uses-permission", name="org.khronos.openxr.permission.OPENXR"),
              element("uses-permission", name="org.khronos.openxr.permission.OPENXR_SYSTEM"),
              element("uses-feature", name="android.hardware.vr.headtracking", required=True),
              element("queries", [
                  element("provider", authorities="org.khronos.openxr.runtime_broker;org.khronos.openxr.system_runtime_broker"),
                  element("intent", [element("action", name="org.khronos.openxr.OpenXRRuntimeService")]),
                  element("intent", [element("action", name="org.khronos.openxr.OpenXRApiLayerService")])])]
    at = root.children.index(app)
    root.children[at:at] = before
    return build(root, namespaces)


def main(src, dst, loader):
    with zipfile.ZipFile(src) as old, zipfile.ZipFile(dst, "w") as new:
        for info in old.infolist():
            name = info.filename
            if name.startswith("META-INF/") and name.endswith((".SF", ".RSA", ".DSA", ".EC", "MANIFEST.MF")):
                continue
            data = old.read(name)
            if name == "AndroidManifest.xml":
                data = patch_manifest(data)
            new.writestr(info, data, compress_type=info.compress_type)
        new.write(loader, "lib/arm64-v8a/libopenxr_loader.so", compress_type=zipfile.ZIP_DEFLATED)


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    main(*sys.argv[1:])
