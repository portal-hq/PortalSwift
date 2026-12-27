# Created by Ahmed Ragab
"""Decides how each case of a suite ended, and writes the report."""

import json
from dataclasses import dataclass, field

# What needs attention comes first.
ORDER = ["crashed", "failed", "blocked", "stopped", "notRun", "passed"]
TITLES = {
    "crashed": "Crashed", "failed": "Failed", "blocked": "Blocked", "stopped": "Stopped", "notRun": "Not run", "passed": "Passed",
}


@dataclass
class Case:
    id: str
    part: str
    outcome: str
    reason: str = ""
    duration: float = 0
    user: str = ""
    # The app's own record of the run.
    record: dict = field(default=None, repr=False)


def judge(id, part, record, error):
    """One case. The app knows how a run ended and why, and the test knows if the screen said so.
    It passes only if both agree.

    `record` is what the app saved, or `None`. `error` is what the test reported, or `None`."""
    if record is None:
        return Case(id, part, "failed", error or "The app didn't record this run")
    case = Case(id, part, record["outcome"], record.get("reason") or "", record["duration"], record=record)
    if case.outcome == "passed" and error:
        case.outcome, case.reason = "failed", f"The run passed, but the test didn't: {error}"
    return case


def judge_alone(ids, part, records, errors):
    """Cases with a flow of their own. `errors` has an entry for each flow that ran."""
    return [judge(id, part, first(records, id), errors.get(id, "The test didn't run")) for id in ids]


def judge_journey(ids, part, records, error):
    """The cases of one flow. Its error belongs to the case that ended it."""
    records, cases, blocker = list(records), [], None
    for id in ids:
        if blocker:
            cases.append(Case(id, part, "notRun", blocker))
            continue
        record = first(records, id)
        if record:
            records.remove(record)
        is_last = len(cases) == len(ids) - 1
        cases.append(judge(id, part, record, error if record is None or is_last else None))
        if cases[-1].outcome != "passed":
            blocker = f"{id} didn't pass"
    return cases


def first(records, id):
    return next((record for record in records if record["useCaseID"] == id), None)


def summary(cases):
    """`6 passed, 1 failed`"""
    counts = [(outcome, sum(case.outcome == outcome for case in cases)) for outcome in reversed(ORDER)]
    return ", ".join(f"{count} {TITLES[outcome].lower()}" for outcome, count in counts if count) or "nothing ran"


def markdown(title, cases, facts):
    lines = [f"# {title}", "", f"**{summary(cases)}**", "", "| | |", "|---|---|"]
    lines += [f"| {label} | {value} |" for label, value in facts]
    for outcome in ORDER:
        group = [case for case in cases if case.outcome == outcome]
        if not group:
            continue
        lines += ["", f"## {TITLES[outcome]} ({len(group)})", "", "| Case | Part | Time | User | Reason |", "|---|---|---|---|---|"]
        for case in group:
            time = f"{case.duration:.1f} s" if case.duration else ""
            reason = case.reason.replace("|", "\\|").replace("\n", " ")
            lines.append(f"| {case.id} | {case.part} | {time} | {case.user} | {reason} |")
    return "\n".join(lines) + "\n"


def write(folder, title, cases, facts, log):
    """report.md is for people, report.json for programs. log.jsonl is the app's log."""
    folder.mkdir(parents=True, exist_ok=True)
    (folder / "report.md").write_text(markdown(title, cases, facts))
    report = {"title": title, "facts": dict(facts), "cases": [vars(case) for case in cases]}
    (folder / "report.json").write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n")
    (folder / "log.jsonl").write_text("".join(json.dumps(line, ensure_ascii=False) + "\n" for line in log))
