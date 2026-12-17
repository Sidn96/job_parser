{{flutter_js}}
{{flutter_build_config}}

// No Flutter service worker (an extension page can't register one), and no
// remote fallback fonts: glyphs missing from the bundled Roboto resolve
// against a local path instead of Google's font CDN.
_flutter.loader.load({
  config: {
    fontFallbackBaseUrl: 'assets/fallback-fonts/',
  },
});
