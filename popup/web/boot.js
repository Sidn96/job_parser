// Runs before Flutter loads. The same page is the 400×580 toolbar popup and
// the full-tab options page (#/settings); only the popup gets a fixed size,
// because Chrome sizes popups from the document and Flutter's canvas has no
// intrinsic size.
if (location.hash.startsWith('#/settings') && window.innerWidth > 500) {
  document.documentElement.classList.add('options-page');
}
