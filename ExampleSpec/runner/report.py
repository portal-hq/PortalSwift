# Created by Ahmed Ragab
"""Decides how each case of a suite ended, and writes the report."""

import json
import re
from dataclasses import dataclass, field
from xml.etree import ElementTree

# What needs attention comes first.
ORDER = ["crashed", "failed", "blocked", "flaky", "stopped", "notRun", "passed"]
TITLES = {
    "crashed": "Crashed", "failed": "Failed", "blocked": "Blocked", "flaky": "Flaky", "stopped": "Stopped", "notRun": "Not run",
    "passed": "Passed",
}
# What JUnit calls them. Only Passed counts as passed, so each of the others is something.
JUNIT = {"crashed": "failure", "failed": "failure", "flaky": "failure", "blocked": "error", "stopped": "error", "notRun": "skipped"}
LOG_LINES = 15
TRACE_ID = re.compile(r'trace_?id\W{1,6}([0-9a-f]{16,})', re.IGNORECASE)


@dataclass
class Case:
    id: str
    part: str
    outcome: str
    reason: str = ""
    duration: float = 0
    user: str = ""
    # 2 when a read didn't pass at first and ran once more.
    attempts: int = 1
    # The app's own record of the run.
    record: dict = field(default=None, repr=False)

    @property
    def key(self):
        """Tells the same use case in two journeys apart."""
        return self.part, self.id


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


def judge_again(case, second):
    """A case that got another try. Passing only then isn't a pass: something was wrong once."""
    second.attempts = 2
    if second.outcome == "passed":
        second.outcome, second.reason = "flaky", f"Passed on the second try. First: {case.reason}"
    return second


def first(records, id):
    return next((record for record in records if record["useCaseID"] == id), None)


def summary(cases):
    """`6 passed, 1 failed`"""
    counts = [(outcome, sum(case.outcome == outcome for case in cases)) for outcome in reversed(ORDER)]
    return ", ".join(f"{count} {TITLES[outcome].lower()}" for outcome, count in counts if count) or "nothing ran"


def sections(cases, before):
    """The cases by how they ended. `before` says how the cases of the last release ended, so what is
    newly broken comes before what was broken then too. It is None if there is nothing to compare with."""
    for outcome in ORDER:
        group = [case for case in cases if case.outcome == outcome]
        if outcome != "failed" or before is None:
            yield TITLES[outcome], group
            continue
        old = [case for case in group if before.get(case.key) in ("failed", "crashed")]
        yield "Failed, new since the last release", [case for case in group if case not in old]
        yield "Failed last time too", old


def markdown(title, cases, facts, before=None):
    lines = [f"# {title}", "", f"**{summary(cases)}**", "", "| | |", "|---|---|"]
    lines += [f"| {label} | {value} |" for label, value in facts]
    for heading, group in sections(cases, before):
        if not group:
            continue
        lines += ["", f"## {heading} ({len(group)})", "", "| Case | Part | Time | User | Reason |", "|---|---|---|---|---|"]
        for case in group:
            time = f"{case.duration:.1f} s" if case.duration else ""
            reason = case.reason.replace("|", "\\|").replace("\n", " ")
            lines.append(f"| {case.id} | {case.part} | {time} | {case.user} | {reason} |")
    return "\n".join(lines) + "\n"


def details(cases, log, folder):
    """What the app knows about each case that didn't pass, so nobody has to run it again to
    understand it."""
    lines = []
    for case in cases:
        if case.outcome in ("passed", "notRun"):
            continue
        lines += ["", f"### {case.id} ({case.part})", "", case.reason, ""]
        record = case.record or {}
        own = [line for line in log if (line.get("run") or {}).get("id") == record.get("id")] if record else []
        facts = [
            ("Step", next((step["name"] for step in record.get("steps", []) if step.get("outcome") not in ("passed", None)), None)),
            ("Error", (record.get("error") or {}).get("type")),
            ("Checks", ". ".join(f"{check['name']}: {check['detail']}" for check in record.get("checks", []) if not check["passed"])),
            ("Trace ID", next((found[1] for line in own if (found := TRACE_ID.search(line["message"]))), None)),
            ("Started", record.get("startedAt")),
        ]
        lines += [f"- {label}: {value}" for label, value in facts if value]
        lines += [f"\n![{case.id}](<{picture.relative_to(folder)}>)" for picture in pictures_of(case, folder)]
        if own:
            lines += ["", "```"] + [f"{line['date'][11:23]} {line['level']:5} {line['source']}: {line['message'][:500]}" for line in own[-LOG_LINES:]] + ["```"]
    return "\n".join(["", "# Details", *lines]) + "\n" if lines else ""


def folder_of(part):
    """The folder of a part's pictures."""
    return part.replace(" ", "-").replace(",", "").lower()


def pictures_of(case, folder):
    """The picture of its end: `<id>.png`, or `03-<id>.png` in a journey. A pair has a folder for each user.
    A journey can run a use case twice. It ends at the first that doesn't pass, so that is the last picture."""
    found = (folder / "screenshots" / folder_of(case.part)).rglob("*.png")
    return sorted(picture for picture in found if re.fullmatch(rf"(\d+-)?{re.escape(case.id)}", picture.stem))[-1:]


def junit(title, cases):
    """The format that CI systems read."""
    suite = ElementTree.Element("testsuite", name=title, tests=str(len(cases)))
    for case in cases:
        test = ElementTree.SubElement(suite, "testcase", classname=case.part, name=case.id, time=f"{case.duration:.1f}")
        if case.outcome != "passed":
            ElementTree.SubElement(test, JUNIT[case.outcome], message=f"{TITLES[case.outcome]}: {printable(case.reason)}")
    for kind, name in (("failure", "failures"), ("error", "errors"), ("skipped", "skipped")):
        suite.set(name, str(len(suite.findall(f"testcase/{kind}"))))
    ElementTree.indent(suite)
    return ElementTree.tostring(suite, encoding="unicode", xml_declaration=True) + "\n"


def printable(text):
    """XML has no way to write most control characters."""
    return "".join(character for character in text if character >= " " or character in "\n\t")


def write(folder, title, cases, facts, log, config=None, before=None):
    """report.md is for people, report.json for programs and junit.xml for CI. config.json has what the
    run was started with, and log.jsonl is the app's log."""
    folder.mkdir(parents=True, exist_ok=True)
    (folder / "report.md").write_text(markdown(title, cases, facts, before) + details(cases, log, folder))
    report = {"title": title, "facts": dict(facts), "cases": [vars(case) for case in cases]}
    write_json(folder / "report.json", report)
    write_json(folder / "config.json", config or {})
    (folder / "junit.xml").write_text(junit(title, cases))
    (folder / "log.jsonl").write_text("".join(json.dumps(line, ensure_ascii=False) + "\n" for line in log))


def write_json(file, value):
    file.write_text(json.dumps(value, indent=2, ensure_ascii=False) + "\n")
