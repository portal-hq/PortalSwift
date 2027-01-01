# Created by Ahmed Ragab
"""The person that an assisted case needs, for a passkey prompt or a sign-in with Google. The runner says
what will be asked of them and waits until they are at the device."""

import os
import select
import sys

# Nobody answered for this long, so nobody is there.
PATIENCE = 300
NOBODY = "Needs a person at the device"


def what_to_do(use_cases):
    """The instructions, each one once and in order."""
    return list(dict.fromkeys(use_case["person"]["does"] for use_case in use_cases if use_case.get("person")))


def is_ready(use_cases, patience=PATIENCE):
    """None once the person says so, or the reason why these use cases can't run."""
    instructions = what_to_do(use_cases)
    if not instructions:
        return None
    if not sys.stdin.isatty():
        return NOBODY
    print("\n  Waiting for you. At the device:")
    for instruction in instructions:
        print(f"    - {instruction}")
    print("  Press Return when you're ready, or type s and Return to skip: ", end="", flush=True)
    if not select.select([sys.stdin], [], [], patience)[0]:
        print()
        return NOBODY
    return "You skipped it" if sys.stdin.readline().strip().lower() == "s" else None


def typed_values(use_cases):
    """What only the person can give, like the email address of a magic link. SANITY_EMAIL has it already."""
    names = [use_case["person"]["types"] for use_case in use_cases if use_case.get("person", {}).get("types")]
    return {name.upper(): os.environ.get(f"SANITY_{name.upper()}") or input(f"  Your {name}: ").strip() for name in names}
