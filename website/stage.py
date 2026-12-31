#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# File: stage.py
# Abstract: Check the website against the repository and copy only the
#   public files into a new directory for local preview or GitHub Pages.

import argparse
from html.parser import HTMLParser
from pathlib import Path
import re
import shutil


ROOT = Path(__file__).resolve().parents[1]
REPOSITORY = "https://github.com/dulritun/spark-cardano"
MAIN = REPOSITORY + "/blob/main/"
FILES = (
    ROOT / "website/index.html",
    ROOT / "website/compiler.webp",
    ROOT / "website/site.css",
    ROOT / "website/site.js",
    ROOT / "docs/assets/spark-keycap-icon.svg",
)


class Page(HTMLParser):
    def __init__(self):
        super().__init__()
        self.ids = set()
        self.links = set()
        self.samples = []
        self.in_pre = False

    def handle_starttag(self, tag, attrs):
        for name, value in attrs:
            if name == "id":
                if not value or value in self.ids:
                    raise ValueError(f"Missing or repeated ID: {value}")
                self.ids.add(value)
            elif name in ("src", "href"):
                self.links.add(value or "")
        if tag == "pre":
            self.samples.append("")
            self.in_pre = True

    def handle_endtag(self, tag):
        if tag == "pre":
            self.in_pre = False

    def handle_data(self, data):
        if self.in_pre:
            self.samples[-1] += data


def check_repository_link(link):
    path, _, anchor = link[len(MAIN):].partition("#")
    target = (ROOT / path).resolve()
    if not target.is_relative_to(ROOT) or not target.is_file():
        raise ValueError(f"Missing repository file: {link}")
    if anchor:
        # The linked sections use simple, unique Markdown headings.
        headings = re.findall(r"^#+ (.+)$", target.read_text(encoding="utf-8"), re.M)
        slugs = {re.sub(r"[^\w -]", "", title.lower()).replace(" ", "-") for title in headings}
        if anchor not in slugs:
            raise ValueError(f"Missing repository heading: {link}")


def check_page():
    page = Page()
    page.feed((ROOT / "website/index.html").read_text(encoding="utf-8"))
    page.close()
    assets = {source.name for source in FILES if source.name != "index.html"}
    if not assets.issubset(page.links):
        raise ValueError(f"Unreferenced assets: {sorted(assets - page.links)}")
    for link in sorted(page.links):
        if link in assets or link in (REPOSITORY, REPOSITORY + "/issues"):
            continue
        if link.startswith(MAIN):
            check_repository_link(link)
        elif not link.startswith("#") or link[1:] not in page.ids:
            raise ValueError(f"Unexpected or missing link: {link}")

    ada, command = page.samples
    fixture = (ROOT / "tests/m2/fixtures/datum_matches.adb").read_text(encoding="utf-8")
    source = re.sub(r"^\s*--.*$", "", fixture, flags=re.M)
    if ada.split() != source.split():
        raise ValueError("The validator example differs from Datum_Matches")
    if not command.strip() or command not in (ROOT / "README.md").read_text(encoding="utf-8"):
        raise ValueError("The build command differs from the README")


def stage(destination):
    for source in FILES:
        if source.resolve() != source or not source.is_file() or not source.stat().st_size:
            raise ValueError(f"Expected a nonempty regular file: {source}")
    check_page()
    # Refuse an existing directory so stale files can never enter the upload.
    destination.mkdir()
    for source in FILES:
        shutil.copyfile(source, destination / source.name)
    print(f"Staged {len(FILES)} public files in {destination}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Check and stage the SPARK for Cardano website.")
    parser.add_argument("destination", type=Path, help="New output directory")
    try:
        stage(parser.parse_args().destination)
    except (ValueError, OSError) as error:
        parser.error(str(error))
