#!/usr/bin/env python3
"""Inline dial-3d.html + ./vendor into the single standalone dial-3d-standalone.html.

three.js ships as an ES module with one `export { ... }` block of plain
identifiers, which is also valid object-literal shorthand -- so it becomes
`const THREE = { ... }` with a one-line substitution. The addons are each
wrapped in their own IIFE: they reference three's top-level declarations
through the closure, while their private helpers (several of which collide
with three's internals, e.g. `_ray`) stay out of the shared scope.

    python3 bundle.py
"""
import io, re, sys, pathlib

ROOT = pathlib.Path(__file__).resolve().parent
rd = lambda p: io.open(ROOT / p, encoding="utf-8").read()

ADDONS = ["vendor/OrbitControls.js", "vendor/FontLoader.js", "vendor/TextGeometry.js"]


def scoped(path):
    """Strip a three.js addon's import/export syntax and seal it in an IIFE."""
    t, names = rd(path), []
    for m in re.finditer(r"^export\s*\{([^}]*)\};", t, flags=re.M | re.S):
        names += [x.strip().split()[-1] for x in m.group(1).split(",") if x.strip()]
    for m in re.finditer(r"^export\s+(?:class|function|const)\s+(\w+)", t, flags=re.M):
        names.append(m.group(1))
    t = re.sub(r"^import\s*\{[^}]*\}\s*from\s*['\"][^'\"]*['\"];\s*$", "", t, flags=re.M | re.S)
    t = re.sub(r"^import[^\n]*\n", "", t, flags=re.M)
    t = re.sub(r"^export\s*\{[^}]*\};\s*$", "", t, flags=re.M | re.S)
    t = re.sub(r"^export\s+(class|function|const)\s", r"\1 ", t, flags=re.M)
    names = sorted(set(names))
    if not names:
        sys.exit(f"no exports found in {path}")
    joined = ", ".join(names)
    return f"const {{ {joined} }} = (function(){{\n{t}\nreturn {{ {joined} }};\n}})();", names


def main():
    if not (ROOT / "vendor" / "three.module.js").exists():
        sys.exit("vendor/ is missing -- run fetch-vendor.sh first")

    three = re.sub(r"^export \{", "const THREE = {", rd("vendor/three.module.js"),
                   count=1, flags=re.M)

    page = rd("dial-3d.html")
    head, rest = page.split('<script type="importmap">', 1)
    app = rest.split('<script type="module">', 1)[1].rsplit("</script>", 1)[0]
    app = re.sub(r"^import[^\n]*\n", "", app, flags=re.M)

    parts = [three]
    for p in ADDONS:
        src, names = scoped(p)
        parts.append(src)
        print(f"  {p} -> {', '.join(names)}")
    # top-level await is illegal in a classic script, so wrap the app
    parts.append("(async()=>{\n" + app + "\n})();")

    out = (head + "<script>\nconst __FONT__ = " + rd("vendor/helvetiker.json") + ";\n"
           + "\n".join(parts) + "\n</script>\n")
    out = out.replace("await new FontLoader().loadAsync('./vendor/helvetiker.json')",
                      "new FontLoader().parse(__FONT__)")

    io.open(ROOT / "dial-3d-standalone.html", "w", encoding="utf-8").write(out)
    print(f"  dial-3d-standalone.html  {len(out):,} bytes")


if __name__ == "__main__":
    main()
