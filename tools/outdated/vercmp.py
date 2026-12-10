"""Nix's builtins.compareVersions, ported: components split on '.' and '-', digit runs against letter runs."""


def _components(v: str) -> list[str]:
    out: list[str] = []
    i = 0
    while i < len(v):
        if v[i] in ".-":
            i += 1
            continue
        j = i
        digit = v[i].isdecimal()
        while j < len(v) and v[j] not in ".-" and v[j].isdecimal() == digit:
            j += 1
        out.append(v[i:j])
        i = j
    return out


def _less(c1: str, c2: str) -> bool:
    n1 = int(c1) if c1.isdecimal() else None
    n2 = int(c2) if c2.isdecimal() else None
    if n1 is not None and n2 is not None:
        return n1 < n2
    if c1 == "" and n2 is not None:
        return True
    if c1 == "pre" and c2 != "pre":
        return True
    if c2 == "pre":
        return False
    # `2.3a' < `2.3.1': a letter run sorts before a number.
    if n2 is not None:
        return True
    if n1 is not None:
        return False
    return c1 < c2


def compare(a: str, b: str) -> int:
    ca, cb = _components(a), _components(b)
    for i in range(max(len(ca), len(cb))):
        x = ca[i] if i < len(ca) else ""
        y = cb[i] if i < len(cb) else ""
        if _less(x, y):
            return -1
        if _less(y, x):
            return 1
    return 0
