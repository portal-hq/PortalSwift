#!/usr/bin/env python3
# Created by Ahmed Ragab
"""Lists the public methods of the SDK in this repository that no use case calls:

    python3 ExampleSpec/runner/coverage.py

It reads the SDK's source code: everything that an app can reach from a `Portal` and from the object
that signs users in. Overloads count once. It only reports, so it always ends with 0.
"""

import re
from collections import defaultdict
from dataclasses import dataclass, field

from devices import OWN_PLATFORM, REPO
from spec import Spec

SOURCES = {
    "ios": (REPO / "Sources" / "PortalSwift", "*.swift"),
    "android": (REPO / "portal-android" / "src" / "main" / "java", "*.kt"),
}
# How an app calls the object that is not a property of `Portal`.
ROOTS = {"portal": "Portal", "auth": "PortalAuth"}
# What the other methods are built on. An app rarely calls these itself, so they are only counted.
LOWER = ("portal.api.", "portal.provider.")

# Comments and texts would look like code.
NOT_CODE = re.compile(r'"""[\s\S]*?"""|"(?:\\.|[^"\\\n])*"|//[^\n]*|/\*[\s\S]*?\*/')
TOKEN = re.compile(
    r"(?P<open>[{(])|(?P<close>[)}])"
    r"|\b(?:class|struct|protocol|interface|object|extension|actor|enum)\s+(?P<type>[A-Z]\w*)"
    r"|\bfunc?\s+(?:<[^>]*>\s*)?(?P<method>\w+)(?=\s*[(<])"
    r"|\b(?:let|var|val)\s+(?P<property>\w+)\s*(?::\s*(?P<of>\w+)|=\s*(?P<made>[A-Z]\w*)(?=\())"
)
HIDDEN = {"ios": re.compile(r"^(?!.*\b(public|open)\b)"), "android": re.compile(r"\b(private|internal|protected)\b")}
DEPRECATED = re.compile(r"@available\([^)]*deprecated|@Deprecated")


@dataclass
class Type:
    # The name of each public method, and True if every overload of it is deprecated.
    methods: dict = field(default_factory=dict)
    properties: dict = field(default_factory=dict)
    # What it inherits from. iOS declares its integrations as protocols that extend each other.
    parents: set = field(default_factory=set)


@dataclass
class Scope:
    bracket: str
    type: str = None
    # In a protocol and in a `public extension`, everything is as public as the type is.
    shows_all: bool = False


def read_types(texts, platform):
    """The types of the SDK by name, with what other code can use of them."""
    types = defaultdict(Type)
    for text in texts:
        code, scopes, waiting = NOT_CODE.sub('""', text), [Scope("{")], None
        for token in TOKEN.finditer(code):
            before = code[code.rfind("\n", 0, token.start()) + 1 : token.start()]
            if token["open"]:
                opens = token["open"] == "{" and waiting and waiting[1] == len(scopes)
                scopes.append(Scope(token["open"], *waiting[0]) if opens else Scope(token["open"]))
                if opens:
                    types[waiting[0][0]].parents |= parents_in(code[waiting[2] : token.start()])
                    waiting = None
            elif token["close"]:
                if len(scopes) > 1:
                    scopes.pop()
            elif token["type"]:
                is_open = bool(re.search(r"\bprotocol\b|\bpublic\s+extension\b", code[token.start() - len(before) : token.end()]))
                waiting = ((token["type"], is_open), len(scopes), token.end())
            else:
                scope = scopes[-1]
                if scope.bracket == "{":
                    waiting = None
                if not scope.type or "static" in before or (HIDDEN[platform].search(before) and not (scope.shows_all and platform == "ios")):
                    continue
                if token["property"]:
                    types[scope.type].properties[token["property"]] = token["of"] or token["made"]
                    continue
                notes = code[max(code.rfind(end, 0, token.start()) for end in ("}", "{", "\n\n")) : token.start()]
                methods, is_deprecated = types[scope.type].methods, bool(DEPRECATED.search(notes))
                methods[token["method"]] = methods.get(token["method"], True) and is_deprecated
    return types


def parents_in(header):
    """The types after the colon in what is between a type's name and its body. A Kotlin class can have
    its constructor before them."""
    while (shorter := re.sub(r"\([^()]*\)", "", header)) != header:
        header = shorter
    return set(re.findall(r"\b[A-Z]\w*", header.partition(":")[2]))


def methods_of(types, name, path):
    """Every method that can be reached, like `portal.yield.yieldxyz.deposit`, and if it is deprecated."""
    found = {}
    for parent in types[name].parents & types.keys():
        found |= methods_of(types, parent, path)
    found |= {f"{path}.{method}": is_deprecated for method, is_deprecated in types[name].methods.items()}
    for child, of in types[name].properties.items():
        # Some have a way back to `portal`.
        if of in types and child not in ROOTS:
            found |= methods_of(types, of, f"{path}.{child}")
    return found


def all_methods(texts, platform):
    types = read_types(texts, platform)
    return {method: is_deprecated for path, name in ROOTS.items() for method, is_deprecated in methods_of(types, name, path).items()}


def called(spec, platform):
    """The SDK calls that the catalog names."""
    lists = [u["sdkCalls"] for u in spec.use_cases.values() if u["platforms"][platform] == "available"]
    return {call for calls in lists for call in (calls[platform] if isinstance(calls, dict) else calls)}


def report(methods, calls):
    lower = {name for name in methods.keys() - calls if name.startswith(LOWER)}
    missing = sorted(methods.keys() - calls - lower)
    unknown = sorted(call for call in calls - methods.keys() if call.split(".")[0] in ROOTS)
    lines = [f"{len(methods) - len(lower) - len(missing)} of {len(methods) - len(lower)} public methods have a use case"]
    for title, names in (
        ("Without a use case", [name for name in missing if not methods[name]]),
        ("Without a use case, but deprecated", [name for name in missing if methods[name]]),
        ("In the catalog, but not in the SDK", unknown),
    ):
        if names:
            lines += ["", f"{title} ({len(names)}):", *(f"  {name}" for name in names)]
    return "\n".join([*lines, "", f"Not counted: {len(lower)} methods of portal.api and portal.provider, which the ones above call"])


def main():
    folder, pattern = SOURCES[OWN_PLATFORM]
    methods = all_methods([file.read_text() for file in folder.rglob(pattern)], OWN_PLATFORM)
    print(report(methods, called(Spec(), OWN_PLATFORM)))


if __name__ == "__main__":
    main()
