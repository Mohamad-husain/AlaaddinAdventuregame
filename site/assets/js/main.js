// Aladdin: Battle of Agrabah - website interactions (no dependencies).
(function () {
  "use strict";
  var root = document.documentElement;
  root.classList.remove("no-js");
  var reduceMotion = window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches;

  // ---- Header background once the page scrolls -------------------------------------------
  var header = document.querySelector(".site-header");
  function headerHeight() { return header ? header.offsetHeight : 72; }

  // ---- Mobile navigation ---------------------------------------------------------------------
  var toggle = document.querySelector(".nav__toggle");
  var links = document.getElementById("nav-links");
  function closeMenu() {
    links.classList.remove("is-open");
    toggle.setAttribute("aria-expanded", "false");
    toggle.setAttribute("aria-label", "Open menu");
  }
  toggle.addEventListener("click", function () {
    var open = links.classList.toggle("is-open");
    toggle.setAttribute("aria-expanded", open ? "true" : "false");
    toggle.setAttribute("aria-label", open ? "Close menu" : "Open menu");
  });
  links.addEventListener("click", function (e) { if (e.target.closest("a")) closeMenu(); });
  document.addEventListener("keydown", function (e) { if (e.key === "Escape") closeMenu(); });

  // ---- Active navigation link: the section under the header wins -----------------------------
  // Sections without their own nav entry point at the closest one (the AI demo belongs to "AI").
  var navAnchors = Array.prototype.slice.call(links.querySelectorAll('a[href^="#"]'));
  var spySections = [
    ["top", null], ["download", "#download"], ["features", "#features"], ["gameplay", "#gameplay"],
    ["ai", "#ai"], ["ai-demo", "#ai"], ["team", "#team"], ["challenges", "#challenges"]
  ].map(function (pair) { return { el: document.getElementById(pair[0]), href: pair[1] }; })
   .filter(function (s) { return s.el; });

  function updateActive() {
    var line = headerHeight() + window.innerHeight * 0.3;
    var current = null;
    spySections.forEach(function (s) { if (s.el.getBoundingClientRect().top <= line) current = s.href; });
    // At the very bottom the last section is the one being read.
    if (window.innerHeight + window.scrollY >= document.documentElement.scrollHeight - 4) {
      current = spySections[spySections.length - 1].href;
    }
    navAnchors.forEach(function (a) {
      var on = a.getAttribute("href") === current;
      a.classList.toggle("is-active", on);
      if (on) a.setAttribute("aria-current", "true"); else a.removeAttribute("aria-current");
    });
  }

  var ticking = false;
  function onScroll() {
    if (ticking) return;
    ticking = true;
    window.requestAnimationFrame(function () {
      ticking = false;
      header.classList.toggle("is-scrolled", window.scrollY > 24);
      updateActive();
    });
  }
  window.addEventListener("scroll", onScroll, { passive: true });
  window.addEventListener("resize", onScroll);
  onScroll();

  // ---- Scroll reveal that replays in both directions -----------------------------------------
  // An element animates in once a meaningful part of it is visible, and is reset only after it
  // has left the viewport completely, so it never flickers at the edge and replays on return.
  // Only opacity and transform change, so videos keep playing and keep their position.
  var reveals = Array.prototype.slice.call(document.querySelectorAll(".reveal"));
  document.querySelectorAll(".stagger").forEach(function (group) {
    Array.prototype.slice.call(group.children).forEach(function (child, i) {
      if (child.classList.contains("reveal")) child.style.setProperty("--i", String(i % 8));
    });
  });
  if (reduceMotion || !("IntersectionObserver" in window)) {
    reveals.forEach(function (el) { el.classList.add("is-visible"); });
  } else {
    root.classList.add("js-reveal");
    var observer = new IntersectionObserver(function (entries) {
      entries.forEach(function (entry) {
        var el = entry.target;
        if (!entry.isIntersecting || entry.intersectionRatio === 0) {
          el.classList.remove("is-visible");
          return;
        }
        var visiblePx = entry.intersectionRect.height;
        var enough = entry.intersectionRatio >= 0.15 || visiblePx >= window.innerHeight * 0.25;
        if (enough) el.classList.add("is-visible");
      });
    }, { threshold: [0, 0.15, 0.3, 0.6] });
    reveals.forEach(function (el) { observer.observe(el); });
  }

  // ---- Video chapters ------------------------------------------------------------------------
  document.querySelectorAll("[data-chapters]").forEach(function (list) {
    var video = document.getElementById(list.getAttribute("data-chapters"));
    if (!video) return;
    var buttons = Array.prototype.slice.call(list.querySelectorAll("button[data-t]"));
    buttons.forEach(function (btn) {
      btn.addEventListener("click", function () {
        video.currentTime = parseFloat(btn.getAttribute("data-t"));
        var p = video.play();
        if (p && p.catch) p.catch(function () {});
      });
    });
    video.addEventListener("timeupdate", function () {
      var current = null;
      buttons.forEach(function (b) { if (video.currentTime >= parseFloat(b.getAttribute("data-t")) - 0.2) current = b; });
      buttons.forEach(function (b) {
        b.classList.toggle("is-active", b === current);
        if (b === current) b.setAttribute("aria-current", "true"); else b.removeAttribute("aria-current");
      });
    });
  });

  // ---- Expandable download details -----------------------------------------------------------
  function openDetails(id) {
    var d = document.getElementById(id);
    if (d && d.tagName === "DETAILS") d.open = true;
    return d;
  }
  document.querySelectorAll("[data-open]").forEach(function (a) {
    a.addEventListener("click", function () { openDetails(a.getAttribute("data-open")); });
  });
  if (window.location.hash) openDetails(window.location.hash.slice(1));
  window.addEventListener("hashchange", function () { openDetails(window.location.hash.slice(1)); });

  // ---- Copy checksum buttons -----------------------------------------------------------------
  document.querySelectorAll(".copy-btn[data-copy]").forEach(function (btn) {
    btn.addEventListener("click", function () {
      var text = btn.getAttribute("data-copy");
      var done = function () {
        btn.textContent = "Copied";
        btn.classList.add("is-done");
        setTimeout(function () { btn.textContent = "Copy"; btn.classList.remove("is-done"); }, 1600);
      };
      if (navigator.clipboard && navigator.clipboard.writeText) {
        navigator.clipboard.writeText(text).then(done, function () {});
      }
    });
  });

  // ---- Screenshot lightbox -------------------------------------------------------------------
  var box = document.getElementById("lightbox");
  if (box && typeof box.showModal === "function") {
    var img = box.querySelector("img");
    var cap = box.querySelector("p");
    document.querySelectorAll(".gallery button").forEach(function (btn) {
      btn.addEventListener("click", function () {
        var thumb = btn.querySelector("img");
        img.src = btn.getAttribute("data-full");
        img.alt = thumb.alt;
        cap.textContent = thumb.alt;
        box.showModal();
      });
    });
    box.querySelector(".lightbox__close").addEventListener("click", function () { box.close(); });
    box.addEventListener("click", function (e) { if (e.target === box) box.close(); });
  }

  // ---- Local preview only: serve the builds from dist/ ---------------------------------------
  // Preview_Website.bat runs a server on 127.0.0.1 that publishes local-release.json. The public
  // site has no such file, so its GitHub Releases links are never changed.
  var host = window.location.hostname;
  if (host === "127.0.0.1" || host === "localhost") {
    fetch("local-release.json", { cache: "no-store" }).then(function (r) {
      return r.ok ? r.json() : null;
    }).then(function (manifest) {
      if (!manifest || !manifest.assets) return;
      var changed = 0;
      document.querySelectorAll("a[data-asset]").forEach(function (a) {
        var asset = manifest.assets[a.getAttribute("data-asset")];
        if (!asset) return;
        a.setAttribute("href", asset.url);
        a.setAttribute("download", a.getAttribute("data-asset"));
        changed++;
      });
      var bar = document.getElementById("preview-bar");
      if (bar && changed) {
        bar.hidden = false;
        bar.querySelector("button").addEventListener("click", function () { bar.hidden = true; });
      }
    }).catch(function () {});
  }
})();
