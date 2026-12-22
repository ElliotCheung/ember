/// What the pages remember while the window is open, so that going to
/// another page and back finds things as they were left: the light that
/// was picked, the report that was read. It is not saved to disk; the next
/// start of Ember begins fresh.
class PageMemory {
  /// Lights: the light that is picked, by its firmware type, and which of
  /// its looks is shown.
  int? light;
  String lightGroup = '';

  /// Hardware report: the last one made.
  String? report;
}
