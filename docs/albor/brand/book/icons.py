"""Read the app's own icon table (AlborIconSpecs.swift) into JSON for the book.

The book's icon gallery plays each icon's click animation from these values, with the same
curve maths as AlborIcon.swift, so what the book shows is what the app does.
"""
import json, os, re

SPECS = os.path.join(os.path.dirname(__file__), "../../../../Packages/NookUI/Sources/NookUI/AlborIcon/AlborIconSpecs.swift")


def _num(s):
    return float(s)


def _args(s):
    """Split a Swift argument list at top-level commas."""
    out, depth, cur = [], 0, ""
    for ch in s:
        if ch in "([":
            depth += 1
        elif ch in ")]":
            depth -= 1
        if ch == "," and depth == 0:
            out.append(cur.strip()); cur = ""
        else:
            cur += ch
    if cur.strip():
        out.append(cur.strip())
    return out


def _curve(expr):
    m = re.match(r"\.(keys|spring|tween)\((.*)\)$", expr.strip(), re.S)
    kind, body = m.group(1), m.group(2)
    c = {"kind": kind}
    for i, a in enumerate(_args(body)):
        if ":" in a and not a.startswith("["):
            k, v = a.split(":", 1)
            k, v = k.strip(), v.strip()
        else:
            k, v = ("values" if kind == "keys" else "?"), a
        if v.startswith("["):
            c[k] = [_num(x) for x in v.strip("[]").split(",") if x.strip()]
        elif v.startswith(".bezier"):
            c[k] = [_num(x) for x in re.findall(r"-?\d+(?:\.\d+)?", v)]
        elif v.startswith("."):
            c[k] = v[1:]
        elif v in ("true", "false"):
            c[k] = v == "true"
        else:
            c[k] = _num(v)
    return c


def _anim(dict_src):
    """[.x: .keys(...), .y: .spring(...)] -> {"x": {...}, ...}"""
    inner = dict_src.strip()[1:-1].strip()
    if inner == ":":
        return {}
    out = {}
    for entry in _args(inner):
        k, v = entry.split(":", 1)
        out[k.strip().lstrip(".")] = _curve(v.strip())
    return out


def load():
    src = open(SPECS, encoding="utf-8").read()
    icons = []
    for m in re.finditer(r"// ([^\n]+)\n\s*private static let (\w+)Spec = AlborIconSpec\(parts: \[(.*?)\n\s*\], whole: (\[.*?\])(?:,\s*(?:oneWay|hint): [^\n]*?(?:,\s*hint: [^\n]*?)?)?\)(?:[ \t]*//[^\n]*)?\n", src, re.S):
        lucide, name, parts_src, whole_src = m.groups()
        parts = []
        for pm in re.finditer(r"AlborIconPart\((.*?)\),?\s*$", parts_src, re.M):
            args = _args(pm.group(1))
            p = {"d": json.loads(args[0])}
            for a in args[1:]:
                k, v = a.split(":", 1)
                k, v = k.strip(), v.strip()
                if k == "morphTo":
                    p["morphTo"] = json.loads(v)
                elif k == "line":
                    p["line"] = [_num(x) for x in re.findall(r"-?\d+(?:\.\d+)?", v)]
                elif k == "origin":
                    p["origin"] = v.lstrip(".")
                elif k == "role":
                    p["role"] = v.lstrip(".")
                elif k == "anim":
                    p["anim"] = _anim(v)
            parts.append(p)
        icons.append({"name": name, "lucide": lucide, "parts": parts, "whole": _anim(whole_src)})
    return icons


if __name__ == "__main__":
    ic = load()
    print(len(ic), "icons;", sum(len(i["parts"]) for i in ic), "parts")
    print(json.dumps(ic[5], indent=1)[:600])
