// SPDX-License-Identifier: Apache-2.0
// File: site.js
// Abstract: Enhance the static page with compact navigation, section tracking
// and clipboard controls when the browser supports them.

const menu = document.querySelector("#menu");
const compact = matchMedia("(max-width: 61rem)");
const navigation = document.querySelector("#navigation");
const links = [...navigation.querySelectorAll("a")];
const sections = links.map(link => document.querySelector(link.hash));

function setMenu(open) {
  menu.setAttribute("aria-expanded", String(open));
}

function resizeMenu() {
  menu.hidden = !compact.matches;
  setMenu(false);
}

resizeMenu();
compact.addEventListener("change", resizeMenu);
menu.addEventListener("click", () => setMenu(menu.getAttribute("aria-expanded") !== "true"));
document.addEventListener("click", event => {
  if (!menu.contains(event.target)) setMenu(false);
});
document.addEventListener("focusin", event => {
  if (!event.target.closest("header")) setMenu(false);
});
document.addEventListener("keydown", event => {
  if (event.key === "Escape" && menu.getAttribute("aria-expanded") === "true") {
    setMenu(false);
    menu.focus();
  }
});

function markCurrentSection() {
  let current = 0;
  const end = window.scrollY + window.innerHeight >= document.documentElement.scrollHeight - 2;
  sections.forEach((section, index) => {
    if (section.getBoundingClientRect().top <= 110 || end) current = index;
  });
  links.forEach((link, index) => {
    if (current === index) link.setAttribute("aria-current", "location");
    else link.removeAttribute("aria-current");
  });
}
markCurrentSection();
window.addEventListener("scroll", markCurrentSection, { passive: true });
window.addEventListener("resize", markCurrentSection);

if (navigator.clipboard?.writeText) {
  for (const button of document.querySelectorAll(".copy")) {
    const label = button.querySelector("span");
    const code = button.closest(".editor").querySelector("code");
    let reset;
    button.hidden = false;
    label.setAttribute("role", "status");
    button.addEventListener("click", async () => {
      clearTimeout(reset);
      try {
        await navigator.clipboard.writeText(code.textContent);
        label.textContent = "Copied";
      } catch {
        const selection = getSelection();
        selection.selectAllChildren(code);
        label.textContent = "Selected";
      }
      reset = setTimeout(() => { label.textContent = "Copy"; }, 2200);
    });
  }
}
