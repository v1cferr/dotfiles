"""The entry point of outdated; the report grows here in the next tasks."""

import sys


def main() -> int:
    print("outdated: the report is not wired yet", file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main())
