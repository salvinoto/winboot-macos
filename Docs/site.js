const theme = document.querySelector(".theme");
const appearance = window.matchMedia("(prefers-color-scheme: dark)");
const screenshots = Array.from(document.querySelectorAll(".screenshot"));

function setAppearance(dark) {
  document.documentElement.style.colorScheme = dark ? "dark" : "light";
  theme.setAttribute("aria-pressed", String(dark));
  for (const link of screenshots) {
    const source = link.querySelector("source");
    source.media = dark ? "all" : "not all";
    link.href = dark ? source.srcset : link.querySelector("img").src;
  }
}

setAppearance(appearance.matches);
appearance.addEventListener("change", event => setAppearance(event.matches));
theme.addEventListener("click", () => setAppearance(theme.getAttribute("aria-pressed") !== "true"));
theme.hidden = false;

// Keep the full guide readable when scripting is unavailable.
const previews = document.querySelectorAll(".preview .screenshot");
const steps = Array.from(document.querySelectorAll(".instructions h3"), (heading, index) => {
  const button = document.createElement("button");
  button.type = "button";
  button.textContent = heading.textContent;
  button.setAttribute("aria-pressed", String(index === 0));
  button.addEventListener("click", () => {
    steps.forEach((step, i) => {
      step.setAttribute("aria-pressed", String(i === index));
      previews[i].hidden = i !== index;
    });
  });
  heading.replaceChildren(button);
  return button;
});

const viewer = document.querySelector("dialog");
const openGallery = document.querySelector("nav button");
const enlarged = viewer.querySelector("img");
const caption = viewer.querySelector(".controls span");
const [previous, next] = viewer.querySelectorAll(".controls button");
let current = 0;

function showScreenshot(index) {
  current = (index + screenshots.length) % screenshots.length;
  const link = screenshots[current];
  enlarged.src = link.href;
  enlarged.alt = link.querySelector("img").alt;
  caption.textContent = `${link.dataset.caption} · ${current + 1} of ${screenshots.length}`;
}

function openViewer(index) {
  showScreenshot(index);
  viewer.showModal();
}

openGallery.hidden = false;
openGallery.addEventListener("click", () => openViewer(0));
for (const link of screenshots) {
  link.setAttribute("aria-haspopup", "dialog");
  link.addEventListener("click", event => {
    if (event.metaKey || event.ctrlKey || event.altKey || event.shiftKey) return;
    event.preventDefault();
    openViewer(screenshots.indexOf(link));
  });
}

previous.addEventListener("click", () => showScreenshot(current - 1));
next.addEventListener("click", () => showScreenshot(current + 1));
viewer.addEventListener("keydown", event => {
  if (event.key === "ArrowLeft") showScreenshot(current - 1);
  if (event.key === "ArrowRight") showScreenshot(current + 1);
});
viewer.querySelector(".close").addEventListener("click", () => viewer.close());
viewer.addEventListener("click", event => {
  if (event.target === viewer || event.target === enlarged) viewer.close();
});
