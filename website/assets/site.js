// The parts of the website that need a script: copying, and searching the list of companies.
// Everything runs in the browser. The search text goes after the # of an address, which browsers
// don't send to the server.

for (const button of document.querySelectorAll("[data-copy]")) {
  const label = button.textContent;
  let timer;
  button.hidden = false;
  button.addEventListener("click", async () => {
    const source = [...document.querySelectorAll(button.dataset.copy)].find((element) => element.checkVisibility());
    try {
      await navigator.clipboard.writeText(source.textContent.trim());
      button.textContent = "Copied";
    } catch {
      getSelection().selectAllChildren(source);
      button.textContent = "Press Copy now";
    }
    clearTimeout(timer);
    timer = setTimeout(() => { button.textContent = label; }, 2000);
  });
}

const lookup = document.getElementById("lookup");
lookup?.addEventListener("submit", (event) => {
  event.preventDefault();
  location.href = lookup.action + "#" + encodeURIComponent(lookup.elements.search.value.trim());
});

const list = document.getElementById("companies");
if (list) showCompanies();

function showCompanies() {
  const PAGE = 60;
  const fold = (text) => text.normalize("NFD").replace(/\p{M}/gu, "").toLowerCase();
  const rows = [...list.children].map((element) => {
    const [name, domain] = [...element.querySelectorAll(".company-name, .company-domain")].map((part) => fold(part.textContent));
    return {
      element, name, domain,
      text: [name, domain, fold(element.dataset.names ?? "")].join("\n"),
      kinds: element.dataset.kinds.split(" "),
      countries: element.dataset.countries.split(" "),
    };
  });
  const [search, kind, country] = ["search", "kind", "country"].map((id) => document.getElementById(id));
  const count = document.getElementById("count");
  const more = document.getElementById("more");
  const nothing = document.getElementById("nothing");
  let shown = PAGE;

  // The best place a company's name, website or brands match the text. Lower is better.
  function rank(row, query) {
    if (row.name === query || row.domain.startsWith(query + ".")) return 0;
    if (row.name.startsWith(query)) return 1;
    if (row.domain.startsWith(query)) return 2;
    return row.name.includes(query) ? 3 : 4;
  }

  function show() {
    const query = fold(search.value.trim());
    let found = rows.filter((row) => row.text.includes(query)
      && (!kind.value || row.kinds.includes(kind.value))
      && (!country.value || row.countries.includes(country.value) || row.countries.includes("all")));
    if (query) {
      found = found.map((row) => [rank(row, query), row]).sort((a, b) => a[0] - b[0]).map(([, row]) => row);
    }
    list.replaceChildren(...found.slice(0, shown).map((row) => row.element));
    count.textContent = found.length === 1 ? "1 company" : found.length.toLocaleString("en") + " companies";
    more.hidden = found.length <= shown;
    nothing.hidden = found.length > 0;
    list.hidden = found.length === 0;
  }

  function change() {
    shown = PAGE;
    history.replaceState(null, "", "#" + encodeURIComponent(search.value.trim()));
    show();
  }

  function readAddress() {
    try { search.value = decodeURIComponent(location.hash.slice(1)); } catch { search.value = ""; }
    shown = PAGE;
    show();
  }

  search.addEventListener("input", change);
  kind.addEventListener("change", change);
  country.addEventListener("change", change);
  more.addEventListener("click", () => {
    const next = shown;
    shown += PAGE;
    show();
    list.children[next]?.querySelector("a").focus();
  });
  document.getElementById("clear").addEventListener("click", () => {
    search.value = kind.value = country.value = "";
    change();
    search.focus();
  });
  addEventListener("hashchange", readAddress);
  document.getElementById("filters").hidden = false;
  readAddress();
}
