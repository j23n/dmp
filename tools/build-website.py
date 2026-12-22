#!/usr/bin/env python3
"""Builds the website: the landing page, a page for each company, and the authorities.

    python3 tools/build-website.py [--url https://example.org/] [output folder]

The texts are in website/pages, and the links that only the owner can fill in are in
website/settings.json. The companies and authorities are the ones the app ships
(Sources/Directory/Resources), and the letter is the app's (Sources/Letters). It writes to
.build/website unless you name a folder, and stops if a link inside the site leads nowhere.
"""
import argparse
import html
import json
import pathlib
import re
import shutil
import sys
import textwrap
import unicodedata
from urllib.parse import quote, urlsplit

ROOT = pathlib.Path(__file__).resolve().parent.parent
WEBSITE = ROOT / "website"
RESOURCES = ROOT / "Sources/Directory/Resources"
LETTERS = ROOT / "Sources/Letters"

COUNTRIES = {
    "at": "Austria", "be": "Belgium", "bg": "Bulgaria", "ch": "Switzerland", "cy": "Cyprus", "cz": "Czechia",
    "de": "Germany", "dk": "Denmark", "ee": "Estonia", "es": "Spain", "fi": "Finland", "fr": "France",
    "gb": "United Kingdom", "gr": "Greece", "hr": "Croatia", "hu": "Hungary", "ie": "Ireland", "is": "Iceland",
    "it": "Italy", "li": "Liechtenstein", "lt": "Lithuania", "lu": "Luxembourg", "lv": "Latvia", "mt": "Malta",
    "nl": "Netherlands", "no": "Norway", "pl": "Poland", "pt": "Portugal", "ro": "Romania", "se": "Sweden",
    "si": "Slovenia", "sk": "Slovakia",
}
KINDS = {
    "addresses": "Address trading", "ads": "Advertising", "church": "Churches", "collection agency": "Debt collection",
    "commerce": "Shopping", "credit agency": "Credit agencies", "entertainment": "Entertainment", "finance": "Finance",
    "health": "Health", "insurance": "Insurance", "nonprofit": "Nonprofits", "political party": "Political parties",
    "public body": "Public bodies", "school": "Schools", "social media": "Social media",
    "telecommunication": "Phone and internet", "travel": "Travel", "utility": "Energy and water",
}
LANGUAGES = {"de": "German", "el": "Greek", "en": "English", "fr": "French", "it": "Italian", "nl": "Dutch"}
QUALITY = {
    "tested": "Someone has sent a request to this contact and it worked.",
    "verified": "A person has checked this contact.",
    "imported": "This contact comes from another list. Compare it with the company’s privacy policy.",
    "scraped": "This contact was collected automatically. Compare it with the company’s privacy policy.",
}
# The kinds of company where erasure can do harm (DirectoryCompany.sensitiveCategories).
SENSITIVE = {"finance", "insurance", "health", "public body", "school", "utility", "telecommunication"}
# The screens in website/assets/screens come from the design until the app has it.
SCREENS_NOTE = "The design we’re building, with made-up companies"
# The companies the landing page shows.
EXAMPLES = ["spotify", "netflix", "zalando"]

e = html.escape


def fill(name, values):
    """A page from website/pages with its {{names}} filled in. The values are HTML."""
    text = (WEBSITE / "pages" / name).read_text()
    return re.sub(r"\{\{(\w+)\}\}", lambda match: str(values[match[1]]), text).strip()


def link(url, text, css=""):
    if urlsplit(url).scheme not in ("https", "http"):
        sys.exit(f"Not a web address: {url}")
    return f'<a{css and f" class={chr(34)}{css}{chr(34)}"} href="{e(url)}">{text}</a>'


def listed(words):
    return words[0] if len(words) == 1 else ", ".join(words[:-1]) + " and " + words[-1]


def plain(text):
    """Only the letters and digits, to compare a name with a domain."""
    return "".join(character for character in text.lower() if character.isalnum())


def sort_key(text):
    folded = unicodedata.normalize("NFD", text).encode("ascii", "ignore").decode().lower()
    # Names that start with a digit or in another script come last.
    return (not folded[:1].isalpha(), folded or text)


def display_name(company):
    """The name people know: `Spotify`, not `Spotify AB` (DirectoryCompany.displayName). It also looks in
    the brands, so `Facebook` stands for `Meta Platforms Ireland Limited`."""
    if not company["domains"]:
        return company["name"]
    domain = company["domains"][0]
    spellings = {plain(domain), plain(domain.split(".")[0])}
    for name in [company["name"], *company.get("runs", [])]:
        words = name.split(" ")
        for end in range(1, len(words) + 1):
            if plain("".join(words[:end])) in spellings:
                return " ".join(words[:end]).strip(".,;")
    return company["name"]


class Letter:
    """The app's erasure request, read from its Swift template, with places to fill in by hand."""

    def __init__(self, file, details, your_name, reference):
        source = (LETTERS / file).read_text()
        match = re.search(r'case \.erasure:\s+Letter\(subject: "(.*?)", body: """\n(.*?)\n\s*"""\)', source, re.DOTALL)
        if not match:
            sys.exit(f"{file}: the erasure request isn't where tools/build-website.py looks for it")
        self.subject = match[1].replace(r" [\(item.reference)]", "")
        closing = re.search(r'var closing: String \{ "(.*?)" \}', source)[1].replace(r"\n", "\n")
        self.body = textwrap.dedent(match[2])
        for old, new in {
            reference: "",
            r"\(closing)": closing,
            r"\(details)": details,
            r"\(item.requester.fullName)": your_name,
        }.items():
            if old not in self.body:
                sys.exit(f"{file}: the erasure request no longer says {old!r}")
            self.body = self.body.replace(old, new)

    def to(self, company):
        body = self.body.replace(r"\(item.company.domain)", (company["domains"] or [company["name"]])[0])
        if "\\(" in body or "\\(" in self.subject:
            sys.exit(f"The erasure request has a part tools/build-website.py doesn't know:\n{body}")
        return re.sub(r"\[.*?\]", lambda match: f"<mark>{match[0]}</mark>", e(body, quote=False))


class Site:
    def __init__(self, settings, output):
        self.settings = settings
        self.output = output
        self.repository = settings["repository"]
        self.testflight = settings["testflight"]
        self.waitlist = settings["waitlist"] if settings["waitlist"]["action"] else None
        self.imprint = settings["imprint"] if settings["imprint"]["name"] else None
        if self.testflight and not self.testflight.startswith("https://testflight.apple.com/join/"):
            sys.exit("website/settings.json: testflight should be a public link, https://testflight.apple.com/join/…")
        for name in ("waitlist", "imprint"):
            part = settings[name]
            if any(part.values()) and not all(part.values()):
                sys.exit(f"website/settings.json: {name} needs all of its values, or none")
        self.german = Letter(
            "German.swift", "Name: [dein Name]\nE-Mail: [deine Adresse]", "[dein Name]",
            r" und lassen Sie das Zeichen \(item.reference) im Betreff stehen")
        self.english = Letter(
            "English.swift", "Name: [your name]\nEmail: [your address]", "[your name]",
            r" and keep the reference \(item.reference) in the subject")

    def write(self, path, title, description, main, root=None):
        """Writes a page to a folder of the site. Links are relative, so the site works at any address."""
        file = self.output / path / "index.html" if not path.endswith(".html") else self.output / path
        file.parent.mkdir(parents=True, exist_ok=True)
        root = root or "../" * path.count("/") or "./"
        action = "'self'"
        if self.waitlist:
            address = urlsplit(self.waitlist["action"])
            action += f" {address.scheme}://{address.netloc}"
        file.write_text(fill("layout.html", {
            "title": e(title), "description": e(description), "main": main, "root": root, "form_action": action,
            "repository": e(self.repository),
            "imprint_link": f'<a href="{root}imprint/">Imprint</a>' if self.imprint else "",
        }) + "\n")

    def get(self):
        """The dark band at the end of a page: testing the app, and the waitlist."""
        parts = []
        if self.testflight:
            parts.append(
                '<div class="stack" id="test"><h2>Help test the app</h2><p>The test version is free. It needs iOS 26, iPadOS 26 or '
                "macOS 26, and you install it with TestFlight, Apple’s app for test versions.</p>"
                f'<div class="buttons">{link(self.testflight, "Test it with TestFlight", "button")}</div></div>')
        if self.waitlist:
            parts.append(
                '<div class="stack" id="waitlist"><h2>Get a mail when it’s ready</h2><p>For when you’d rather wait for the finished app.</p>'
                f'<form method="post" action="{e(self.waitlist["action"])}"><label class="label" for="email">Your email address</label>'
                f'<div class="buttons"><input id="email" type="email" name="{e(self.waitlist["field"])}" autocomplete="email" required>'
                '<button class="button">Join the waitlist</button></div>'
                '<p class="small">You get one mail to confirm and one when the app is out. Then we delete your address.</p></form></div>')
        if not parts:
            parts.append(
                '<div class="stack"><h2>The app isn’t out yet</h2><p>It’s for iPhone, iPad and Mac. You can follow the work on GitHub.</p>'
                f'<div class="buttons">{link(self.repository, "See it on GitHub", "button")}</div></div>')
        return f'<section class="dark"><div class="wrap section columns">{"".join(parts)}</div></section>'

    def landing(self, companies):
        buttons = []
        if self.testflight:
            buttons.append(link(self.testflight, "Test it with TestFlight", "button"))
        if self.waitlist:
            buttons.append(f'<a class="button{" light" if buttons else ""}" href="#waitlist">Tell me when it’s ready</a>')
        if len(buttons) < 2:
            buttons.append(f'<a class="button{" light" if buttons else ""}" href="companies/">Look up a company</a>')
        how = []
        if self.testflight:
            how.append("It’s in testing. Install Apple’s TestFlight app, then open "
                       f'{link(self.testflight, "our link")} on your iPhone, iPad or Mac.')
        else:
            how.append("You can’t yet. We’re still building it.")
        if self.waitlist:
            how.append('Join the <a href="#waitlist">waitlist</a> and you get a mail when it’s ready.')
        by_id = {company["id"]: company for company in companies}
        self.write("", "Deletemeplease: get companies to delete your data",
                   "An app for iPhone, iPad and Mac that sends erasure requests from your own mailbox and tracks the replies.",
                   fill("index.html", {
                       "status": "it’s in testing" if self.testflight else "it isn’t out yet",
                       "hero_buttons": "".join(buttons),
                       "screens_note": SCREENS_NOTE,
                       "how_to_get": " ".join(how),
                       "company_count": f"{len(companies):,}",
                       "examples": "\n".join(
                           f'<li><a href="companies/{id}/"><b>{e(by_id[id]["display"])}</b>'
                           f'<span class="small grey">{e(by_id[id]["email"])}</span></a></li>' for id in EXAMPLES),
                       "waitlist_row": "<div><dt>Your address on the waitlist</dt><dd>Only if you join. We delete it when we’ve told "
                                       "you that the app is out, or as soon as you leave the list.</dd></div>" if self.waitlist else "",
                       "repository": e(self.repository),
                       "get": self.get(),
                   }))

    def directory(self, companies):
        def options(names, used):
            return "".join(f'<option value="{e(value.replace(" ", "-"))}">{name}</option>'
                           for value, name in sorted(names.items(), key=lambda item: item[1]) if value in used)

        def row(company):
            names = " ".join([company["name"], company["id"].replace("-", " "), *company.get("runs", []), *company["domains"][1:]])
            return (f'<li data-kinds="{" ".join(kind.replace(" ", "-") for kind in company["categories"])}" '
                    f'data-countries="{" ".join(company["countries"])}" data-names="{e(names)}"><a href="{company["id"]}/">'
                    f'<span><span class="company-name">{e(company["display"])}</span>'
                    f'<span class="company-domain">{e((company["domains"] or [""])[0])}</span></span>'
                    f'<span>{kinds(company)}</span><span>{countries(company, 2)}</span></a></li>')

        order = sorted(companies, key=lambda company: (company.get("starter", len(companies)), sort_key(company["display"])))
        self.write("companies/", "Companies · Deletemeplease",
                   f"The privacy contacts of {len(companies):,} companies, and the letter to get your data erased.",
                   fill("companies.html", {
                       "company_count": f"{len(companies):,}",
                       "kind_options": options(KINDS, {kind for company in companies for kind in company["categories"]}),
                       "country_options": options(COUNTRIES, {code for company in companies for code in company["countries"]}),
                       "companies": "\n".join(map(row, order)),
                       "repository": e(self.repository),
                       "get": self.get(),
                   }))

    def company(self, company):
        name, email, form = company["display"], company.get("email"), company.get("webForm")
        contact = []
        if email:
            contact.append(f'<p class="address"><a id="address" href="mailto:{e(quote(email, safe="@"))}">{e(email).replace("@", "@<wbr>")}</a></p>'
                           '<div class="buttons"><button class="button" data-copy="#address" hidden>Copy address</button>'
                           f'<a class="button light" href="#letter">Go to the letter</a></div>')
            if form:
                contact.append(f'<p>They also have {link(form, "a web form")}.</p>')
        else:
            contact.append('<p class="address">Web form</p>'
                           f'<div class="buttons">{link(form, "Open the web form", "button")}'
                           '<a class="button light" href="#letter">Go to the letter</a></div>')
        facts = []
        if company["name"] != name:
            facts.append(("Company", e(company["name"])))
        if company["domains"]:
            facts.append(("Websites" if len(company["domains"]) > 1 else "Website", e(", ".join(company["domains"][:6]))))
        if company["categories"]:
            facts.append(("Kind", kinds(company)))
        facts.append(("Countries" if len(company["countries"]) > 1 else "Country", countries(company, 40)))
        if company.get("runs"):
            runs = company["runs"]
            more = f" and {len(runs) - 8} more" if len(runs) > 9 else ""
            facts.append(("Also covers", e(", ".join(runs[:8] if more else runs)) + more))
        language = company.get("language")
        if language:
            facts.append(("Language", f"They ask for requests in {LANGUAGES[language]}"))
        german = language == "de" or not language and set(company["countries"]) <= {"de", "at"}
        sensitive = company.get("sensitive", bool(SENSITIVE & set(company["categories"])))
        length = " class=\"longer\"" if len(name) > 48 else " class=\"long\"" if len(name) > 20 else ""
        self.write(f"companies/{company['id']}/", f"Delete your data at {name} · Deletemeplease",
                   f"The privacy contact of {name}, the steps and a letter to get your data erased under the GDPR.",
                   fill("company.html", {
                       "name": e(name), "name_class": length, "contact": "\n".join(contact),
                       "quality": QUALITY[company["quality"]],
                       "correction": e(f"{self.repository}/issues/new?title={quote('Company contact: ' + company['id'])}"),
                       "note": '<p class="note">Erasure can do harm here. Make sure that no contract, money or mail depends on this data.</p>'
                               if sensitive else "",
                       "facts": "\n".join(f"<div><dt>{term}</dt><dd>{text}</dd></div>" for term, text in facts),
                       "steps": "\n".join(f"<li><h3>{title}</h3><p>{text}</p></li>" for title, text in steps(company)),
                       "german_checked": " checked" if german else "", "english_checked": "" if german else " checked",
                       "german_subject": self.german.subject, "german_body": self.german.to(company),
                       "english_subject": self.english.subject, "english_body": self.english.to(company),
                       "get": self.get(),
                   }))

    def authorities(self, authorities):
        sections = []
        for code, country in sorted(COUNTRIES.items(), key=lambda item: item[1]):
            rows = []
            for authority in sorted(authorities, key=lambda authority: authority["name"]):
                if code not in authority["countries"]:
                    continue
                links = [link(authority[key], text) for key, text in (("web", "Website"), ("form", "Complaint form")) if authority.get(key)]
                if authority.get("email"):
                    links.append(f'<a href="mailto:{e(authority["email"])}">{e(authority["email"])}</a>')
                rows.append(f'<li><span><b>{e(authority["name"])}</b><span class="links">{"".join(links)}</span></span></li>')
            if rows:
                sections.append(f'<h2 id="{code}">{country}</h2>\n<ul class="rows">\n' + "\n".join(rows) + "\n</ul>")
        self.write("authorities/", "Data protection authorities · Deletemeplease",
                   "Where to complain when a company doesn’t answer your GDPR request.",
                   fill("authorities.html", {"countries": "\n".join(sections)}))

    def text_pages(self):
        waitlist = responsible = ""
        if self.waitlist:
            service = link(self.waitlist["privacy"], e(self.waitlist["service"]))
            waitlist = ("<h2>The waitlist</h2><p>If you join, we store your email address to tell you when the app is out. You agree to that "
                        f"when you confirm it (Article 6(1)(a) GDPR). {service} stores the address and sends the mails for us. Each mail has a "
                        "link to leave the list. We delete your address when you leave, or once we’ve told you that the app is out.</p>")
        if self.imprint:
            address = "<br>".join(e(line) for line in [self.imprint["name"], *self.imprint["address"]])
            email = e(self.imprint["email"])
            responsible = f'<p>{address}<br><a href="mailto:{email}">{email}</a></p>'
            self.write("imprint/", "Imprint · Deletemeplease", "Who runs this website.",
                       fill("imprint.html", {"address": address, "email": email}))
        else:
            responsible = f'<p>The owner of {link(self.repository, "this project on GitHub")}.</p>'
        self.write("privacy/", "Privacy · Deletemeplease", "What this website and the app do with your data.",
                   fill("privacy.html", {"waitlist": waitlist, "responsible": responsible}))
        # GitHub shows this page at any address, so its links can't be relative.
        root = urlsplit(self.settings["url"]).path.rstrip("/") + "/"
        self.write("404.html", "Page not found · Deletemeplease", "This page doesn’t exist.", fill("404.html", {"root": root}), root=root)

    def broken_links(self):
        """The links to pages or parts of pages of this site that aren't there."""
        base = urlsplit(self.settings["url"]).path.rstrip("/") + "/"
        pages = {file: file.read_text() for file in self.output.rglob("*.html")}
        ids = {file: set(re.findall(r'\bid="([^"]+)"', text)) for file, text in pages.items()}
        for file, text in pages.items():
            for target in set(re.findall(r'\b(?:href|src|action)="([^"]*)"', text)):
                address = urlsplit(html.unescape(target))
                if address.scheme:
                    continue
                if address.path.startswith("/"):
                    path = self.output / address.path.removeprefix(base)
                else:
                    path = (file.parent / address.path).resolve() if address.path else file
                if path.is_dir():
                    path /= "index.html"
                if not path.is_file() or address.fragment and address.fragment not in ids[path]:
                    yield f"{file.relative_to(self.output)}: {target}"


def kinds(company):
    return ", ".join(KINDS[kind] for kind in company["categories"])


def countries(company, limit):
    if "all" in company["countries"]:
        return "All countries"
    names = [COUNTRIES[code] for code in company["countries"]]
    return listed(names) if len(names) <= limit else f"{len(names)} countries"


def steps(company):
    if company.get("email"):
        yield "Write to the privacy contact", "Send the letter from the address the company knows, so that they can find you."
    else:
        yield ("Use their web form", "They don’t name an email address for this. Copy the letter into the form, "
               "and take a screenshot before you send it.")
    yield ("Wait up to one month", "That’s how long the law gives them. They can add two more months for a complex request "
           "if they give a reason.")
    if company.get("needsID"):
        yield "Expect a question about your ID", "They ask everyone for a copy. Ask why they need it, and black out what they don’t need, such as the photo."
    else:
        yield ("If they ask for your ID", "They can only ask if they have reasonable doubts about who you are. "
               "Ask them for the reason first.")
    yield "Check what they keep", "They can keep what the law tells them to keep. They have to say what that is and for how long."
    yield ("If they don’t answer", "Send a reminder. After that you can complain to your "
           '<a href="../../authorities/">data protection authority</a>, which is free.')


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n", 1)[0])
    parser.add_argument("output", nargs="?", type=pathlib.Path, default=ROOT / ".build/website")
    parser.add_argument("--url", help="where the site will be, if not at the address in website/settings.json")
    arguments = parser.parse_args()
    settings = json.loads((WEBSITE / "settings.json").read_text())
    settings["url"] = arguments.url or settings["url"]
    output = arguments.output.resolve()
    if output.exists():
        if any(output.iterdir()) and not (output / "assets/site.js").is_file():
            sys.exit(f"{output} holds something else, so it isn't replaced")
        shutil.rmtree(output)
    shutil.copytree(WEBSITE / "assets", output / "assets")

    companies = json.loads((RESOURCES / "companies.json").read_text())
    for company in companies:
        company["display"] = display_name(company)
    site = Site(settings, output)
    site.landing(companies)
    site.directory(companies)
    for company in companies:
        site.company(company)
    site.authorities(json.loads((RESOURCES / "authorities.json").read_text()))
    site.text_pages()

    broken = sorted(site.broken_links())
    if broken:
        sys.exit("Links that lead nowhere:\n" + "\n".join(broken[:20]))
    print(f"{output}: {len(companies)} companies")
    missing = [name for name, value in (("the TestFlight link", site.testflight), ("the waitlist", site.waitlist), ("the imprint", site.imprint)) if not value]
    if missing:
        print(f"Not in website/settings.json yet, so the site leaves it out: {', '.join(missing)}")


if __name__ == "__main__":
    main()
