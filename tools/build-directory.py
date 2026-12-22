#!/usr/bin/env python3
"""Builds the company directory the app ships from the datarequests.org data (CC0).

    git clone --depth 1 https://github.com/datenanfragen/data /tmp/data
    python3 tools/build-directory.py /tmp/data

Writes Sources/Directory/Resources/companies.json and authorities.json. It keeps what the app uses:
names, domains, the privacy contact and a few facts about the record. Postal addresses, phone numbers
and the record's sources stay in the original.
"""
import collections
import json
import pathlib
import re
import sys
from urllib.parse import urlparse

RESOURCES = pathlib.Path(__file__).resolve().parent.parent / "Sources/Directory/Resources"
SUFFIXES = set((RESOURCES / "two-level-suffixes.txt").read_text().split())
FREE_MAIL = set((RESOURCES / "mail-providers.txt").read_text().split())

# Services many people have an account with, offered as a list to tick. In the order shown.
STARTER = """
spotify netflix discord pinterest reddit snapchat dropbox adobe airbnb booking-com expedia ryanair
flixbus deutsche-bahn etsy asos-shop aliexpress shein aboutyou-shop zalando otto-handel hm-mode ikea
lidl mediamarkt tchibo hellofresh payback soundcloud deezer twitch duolingo strava canva zoom
xing facebook instagram linkedin tiktok twitter whatsapp uber tripadvisor
""".split()

# The app takes care with companies where erasure can do harm, which it tells by their categories
# (DirectoryCompany.isSensitive). These are the exceptions: accounts that mail, photos or purchases hang
# on, and services whose category sounds graver than they are.
SENSITIVE = {
    "google": True, "apple": True, "microsoft": True, "amazon-de": True, "paypal": True,
    "etsy": False, "payback": False, "strava": False, "zoom": False,
}

# Churches, broadcasters and Bavaria's public bodies have their own authorities in Germany. They don't
# take complaints about companies.
OTHER_AUTHORITIES = {"debayldb", "deekdbfd", "derf", "derfdw"}


def registrable(host):
    labels = [label for label in host.lower().strip(".").split(".") if label]
    if len(labels) <= 2:
        return ".".join(labels)
    return ".".join(labels[-3:] if ".".join(labels[-2:]) in SUFFIXES else labels[-2:])


def email_domain(record):
    email = record.get("email", "")
    return registrable(email.rsplit("@", 1)[1]) if "@" in email else None


def write(name, value):
    path = RESOURCES / name
    path.write_text(json.dumps(value, ensure_ascii=False, separators=(",", ":"), sort_keys=True) + "\n")
    print(f"{path.name}: {len(value)} records, {path.stat().st_size // 1024} KB")


def main(data):
    records = [json.loads(path.read_text()) for path in sorted((data / "companies").glob("*.json"))]
    # A domain that many records share belongs to an outside data protection officer or an association.
    shared = collections.Counter(email_domain(record) for record in records)
    companies = []
    for record in records:
        if not record.get("email") and not record.get("webform"):
            continue
        domains = []
        if record.get("web"):
            domains.append(registrable(urlparse(record["web"]).hostname or ""))
        for name in record.get("runs", []):
            if re.fullmatch(r"(https?://)?([a-z0-9-]+\.)+[a-z]{2,}/?", name.lower()):
                domains.append(registrable(re.sub(r"^https?://|/$", "", name.lower())))
        by_email = email_domain(record)
        if by_email and shared[by_email] <= 2:
            domains.append(by_email)
        company = {
            "id": record["slug"],
            "name": record["name"],
            "domains": [d for d in dict.fromkeys(domains) if d and d not in FREE_MAIL],
            "countries": record.get("relevant-countries", []),
            "categories": record.get("categories", []),
            "email": record.get("email"),
            "webForm": record.get("webform"),
            "runs": record.get("runs"),
            "language": record.get("request-language"),
            "needsID": record.get("needs-id-document") or None,
            "sensitive": SENSITIVE.get(record["slug"]),
            "quality": record.get("quality", "verified"),
            "starter": STARTER.index(record["slug"]) if record["slug"] in STARTER else None,
        }
        companies.append({key: value for key, value in company.items() if value is not None})
    missing = set(STARTER) - {company["id"] for company in companies}
    if missing:
        print("starter services without a contact:", ", ".join(sorted(missing)))
    write("companies.json", companies)

    authorities = []
    for path in sorted((data / "supervisory-authorities").glob("*.json")):
        record = json.loads(path.read_text())
        if record["slug"] in OTHER_AUTHORITIES or record["slug"].startswith("dekath"):
            continue
        authorities.append({key: value for key, value in {
            "id": record["slug"],
            "name": record["name"],
            "countries": record.get("relevant-countries", []),
            "web": record.get("web"),
            "form": record.get("webform"),
            "email": record.get("email"),
        }.items() if value is not None})
    write("authorities.json", authorities)


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(pathlib.Path(sys.argv[1]))
