// Removes the "utm_source=chatgpt.com" tag that chat assistants append to shared links, without
// reloading. The path (including the GitHub Pages /AlaaddinAdventuregame/ prefix), the #anchor
// and every other query parameter are kept as they are.
(function () {
  "use strict";
  if (!window.URL || !window.history || !history.replaceState) return;
  var url;
  try { url = new URL(window.location.href); } catch (e) { return; }
  var source = url.searchParams.get("utm_source");
  if (!source || source.toLowerCase() !== "chatgpt.com") return;
  url.searchParams.delete("utm_source");
  var query = url.searchParams.toString();
  history.replaceState(history.state, "", url.pathname + (query ? "?" + query : "") + url.hash);
})();
