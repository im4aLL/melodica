/// Top-level navigation destinations in Melodica's 4-tab application shell.
enum MelodicaTab {
  /// Local audio library (Tracks, Albums, Artists).
  library('Library'),

  /// Smart and user-curated playlists.
  playlists('Playlists'),

  /// Local instant search across tracks, albums, and artists.
  search('Search'),

  /// Direct URL audio downloader and staged files.
  downloads('Downloads');

  /// Creates a [MelodicaTab] with its display [label].
  const MelodicaTab(this.label);

  /// Human-readable tab label displayed in the bottom navigation bar.
  final String label;
}
