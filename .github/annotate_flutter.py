"""Turn flutter output into annotations, which are readable without logging in.

usage: annotate_flutter.py analyze|test FILE
"""

import json
import re
import sys
from pathlib import Path


def analyze(lines: list[str]) -> list[str]:
    return [line.strip() for line in lines if re.search(r" • .+:\d+:\d+ • ", line)]


def test(lines: list[str]) -> list[str]:
    names, printed, errors, failed = {}, {}, {}, []
    for line in lines:
        try:
            event = json.loads(line)
        except ValueError:
            continue
        if not isinstance(event, dict):
            continue
        kind, test_id = event.get("type"), event.get("testID")
        if kind == "testStart":
            names[event["test"]["id"]] = event["test"]["name"]
        elif kind == "print":
            printed.setdefault(test_id, []).append(event["message"])
        elif kind == "error":
            errors.setdefault(test_id, []).append(event["error"])
        elif kind == "testDone" and event["result"] != "success":
            failed.append(test_id)
    return [
        "\n".join([names[i], *printed.get(i, []), *errors.get(i, [])])[:2500] for i in failed
    ]


lines = Path(sys.argv[2]).read_text(encoding="utf-8").splitlines()
problems = {"analyze": analyze, "test": test}[sys.argv[1]](lines)
for problem in problems[:9]:
    print("::error::" + problem.replace("%", "%25").replace("\n", "%0A"))
print(f"{len(problems)} problems")
