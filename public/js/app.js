// Small helpers for the server-rendered pages (no inline scripts because of the CSP).
(function () {
  "use strict";
  // htmx: show server error messages instead of failing silently
  document.body.addEventListener("htmx:responseError", function (ev) {
    var xhr = ev.detail.xhr;
    var msg = xhr.statusText || "Error";
    try {
      var j = JSON.parse(xhr.responseText);
      if (j && j.error) msg = j.error;
    } catch (e) {
      var m = /<p class="empty-title">([^<]*)</.exec(xhr.responseText || "");
      if (m) msg = m[1];
    }
    window.alert(msg);
  });
  // switches that submit their form (e.g. enabling a plugin)
  document.addEventListener("change", function (ev) {
    var el = ev.target;
    if (el.hasAttribute && el.hasAttribute("data-autosubmit") && el.form) el.form.submit();
  });
})();
